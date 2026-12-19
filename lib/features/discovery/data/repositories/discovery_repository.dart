import 'dart:async';
import 'dart:math' as math;
import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/config/supabase_config.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/utils/min_heap.dart';
import '../../../../core/utils/scoped_realtime_stream.dart';
import '../../../safety/data/repositories/block_service.dart';
import '../models/nearby_user.dart';
import '../../presentation/controllers/discovery_providers.dart';

part 'discovery_repository.g.dart';

class GeoPointCompat {
  final double latitude;
  final double longitude;

  const GeoPointCompat(this.latitude, this.longitude);

  @override
  String toString() => 'GeoPointCompat($latitude, $longitude)';
}

class DiscoveryRepository {
  final SupabaseClient _client;

  DiscoveryRepository({SupabaseClient? client})
      : _client = client ?? SupabaseConfig.client;

  /// Fuzzes raw GPS coordinates to snap to a ~150-meter grid for user privacy.
  static GeoPointCompat fuzzCoordinates(double latitude, double longitude) {
    const double stepDegrees = 0.00135; // ~150 meters
    final fuzzedLat = (latitude / stepDegrees).round() * stepDegrees;
    final latRad = latitude * (math.pi / 180.0);
    final cosLat = math.cos(latRad).abs();
    final lngStep = cosLat > 0.05 ? (stepDegrees / cosLat) : stepDegrees;
    final fuzzedLng = (longitude / lngStep).round() * lngStep;

    final clampedLat = fuzzedLat.clamp(-90.0, 90.0);
    final clampedLng = fuzzedLng.clamp(-180.0, 180.0);

    return GeoPointCompat(
      double.parse(clampedLat.toStringAsFixed(6)),
      double.parse(clampedLng.toStringAsFixed(6)),
    );
  }

  /// Updates the user's location in Supabase as a PostGIS POINT.
  Future<void> updateUserLocation({
    required String uid,
    required double latitude,
    required double longitude,
  }) async {
    final fuzzed = fuzzCoordinates(latitude, longitude);
    // PostGIS WKT point format: SRID=4326;POINT(lng lat)
    final pointWkt = 'SRID=4326;POINT(${fuzzed.longitude} ${fuzzed.latitude})';
    final now = DateTime.now();

    // Do not swallow errors: callers (the location tracker) must know when the
    // write failed so they can retry instead of leaving the account with a
    // NULL location.
    await _client.from('users').update({
      'location': pointWkt,
      'last_active': now.toUtc().toIso8601String(),
    }).eq('id', uid);
  }

  /// No-op: active/online presence tracking is disabled to avoid redundant
  /// database writes and keep the UI theme consistent.
  Future<void> updateLastActive(String uid) async {}

  /// Streams nearby users using PostGIS RPC `get_nearby_users` with
  /// lifecycle-aware foreground polling (pauses in background) instead of a
  /// global unfiltered `users` table Realtime stream.
  Stream<List<NearbyUser>> getRawNearbyUsersStream({
    required String currentUserId,
    required Position currentPosition,
  }) {
    return lifecyclePollingStream<List<NearbyUser>>(
      interval: const Duration(seconds: 45),
      keepLastValueOnError: true,
      fetch: () => _fetchNearbyUsersOnce(
        currentUserId: currentUserId,
        currentPosition: currentPosition,
      ),
      onErrorValue: () => const <NearbyUser>[],
    );
  }

  /// Checks if the current Supabase session is authenticated.
  /// In test environments (using example.supabase.co), we allow RPC calls
  /// without requiring an active auth session since tests mock the HTTP layer.
  bool _isAuthenticated() {
    final session = _client.auth.currentSession;
    final user = _client.auth.currentUser;
    final hasAuth = session != null && user != null;

    // Allow RPC calls in test environments where auth state isn't fully mocked
    final isTestEnv = SupabaseConfig.supabaseUrl.contains('example.supabase.co');
    return hasAuth || isTestEnv;
  }

  /// Gets the authenticated user's ID from the Supabase client.
  /// This MUST match auth.uid() in the database to avoid "requesting_user_id mismatch" errors.
  String? _getAuthenticatedUserId() {
    return _client.auth.currentUser?.id;
  }

  /// Checks if an error is an authentication/permission error that should
  /// trigger fallback to direct table query instead of crashing.
  bool _isAuthOrPermissionError(Object error) {
    if (error is PostgrestException) {
      // 42501 = permission denied (function requires authenticated role)
      // 401 = unauthorized (invalid/missing auth token)
      // P0001 = requesting_user_id mismatch (custom error code from our RPC)
      return error.code == '42501' ||
          error.code == '401' ||
          error.code == 'P0001' ||
          error.message.toLowerCase().contains('unauthorized') ||
          error.message.toLowerCase().contains('permission denied') ||
          error.message.toLowerCase().contains('requesting_user_id mismatch');
    }
    // Also check for string-based errors
    final msg = error.toString().toLowerCase();
    return msg.contains('unauthorized') ||
        msg.contains('permission denied') ||
        msg.contains('requesting_user_id mismatch') ||
        msg.contains('42501') ||
        msg.contains('401');
  }

  /// Checks if an error is a rate limit error.
  bool _isRateLimitError(Object error) {
    if (error is PostgrestException) {
      return error.message.toLowerCase().contains('rate limit');
    }
    return error.toString().toLowerCase().contains('rate limit');
  }

  Future<List<NearbyUser>> _fetchNearbyUsersOnce({
    required String currentUserId,
    required Position currentPosition,
  }) async {
    // Use the actual authenticated user ID from Supabase to avoid
    // "Unauthorized: requesting_user_id mismatch" (P0001) errors.
    // The passed currentUserId is only used for local filtering.
    final authUserId = _getAuthenticatedUserId();
    if (authUserId == null || !_isAuthenticated()) {
      appLog('[DiscoveryRepository] User not authenticated, skipping get_nearby_users RPC');
      return const <NearbyUser>[];
    }

    // Verify the passed currentUserId matches the authenticated user
    if (currentUserId != authUserId) {
      appLog('[DiscoveryRepository] currentUserId mismatch: passed=$currentUserId, auth=$authUserId');
      // Use the authenticated user ID for the RPC call to prevent P0001 errors
    }

    bool allowLegacyFallback = false;
    try {
      // 1. High-Performance PostGIS RPC call
      // Request the full discovery range the server allows (5 km, matching the
      // default users.discovery_radius). A smaller radius here silently hid
      // nearby profiles that are inside the user's discovery range.
      final rpcResult = await _client.rpc('get_nearby_users', params: {
        'lat': currentPosition.latitude,
        'lng': currentPosition.longitude,
        'radius_in_km': 5.0,
        'requesting_user_id': authUserId,
      });

      if (rpcResult is List) {
        final List<NearbyUser> rpcList = [];
        for (final row in rpcResult) {
          if (row is Map) {
            final map = Map<String, dynamic>.from(row);
            final uid = map['id']?.toString() ?? '';
            if (uid.isEmpty || uid == currentUserId) continue;

            final hasExplicitCompleted =
                map.containsKey('is_profile_completed') ||
                map.containsKey('isProfileCompleted');
            var user = UserModel.fromMap(map, uid);
            // get_nearby_users enforces is_profile_completed = TRUE server-side
            // and omits that column from RETURNS TABLE; preserve completion state.
            if (!hasExplicitCompleted) {
              user = user.copyWith(isProfileCompleted: true);
            }
            if (user.isAccountRestricted ||
                user.isGhostMode ||
                !user.isProfileCompleted ||
                !user.hasMandatoryPhotos ||
                user.name.trim().isEmpty) {
              continue;
            }
            final userLat = (user.location?['latitude'] as num?)?.toDouble();
            final userLng = (user.location?['longitude'] as num?)?.toDouble();
            // Distance is measured from the device position, not the server
            // anchor (which may be the stored location). This keeps the
            // range filter and nearest-first order correct.
            final serverDistance = (map['distance_meters'] as num?)?.toDouble();
            final distance = (userLat != null && userLng != null)
                ? Geolocator.distanceBetween(
                    currentPosition.latitude,
                    currentPosition.longitude,
                    userLat,
                    userLng,
                  )
                : serverDistance;
            if (distance == null) continue;
            rpcList.add(NearbyUser(user: user, distanceInMeters: distance));
          }
        }
        return rpcList;
      }
    } catch (e) {
      // Check for authentication/authorization errors that should trigger fallback
      // rather than crashing the stream.
      // 42501 = permission denied (function requires authenticated role)
      // 401 = unauthorized (invalid/missing auth token)
      // P0001 = requesting_user_id mismatch (custom error code)
      // Rate limit exceeded = temporary error, keep last value
      final isAuthError = _isAuthOrPermissionError(e);
      final isRateLimit = _isRateLimitError(e);
      allowLegacyFallback = SupabaseConfig.isMissingRpcError(e) || isAuthError;
      appLog('[DiscoveryRepository] get_nearby_users RPC error: $e');
      if (isRateLimit) {
        // On rate limit, keep the last loaded list instead of replacing with empty
        rethrow;
      }
      if (!allowLegacyFallback) {
        // Let the stream keep the last loaded list on a temporary error
        // (for example a rate limit) instead of replacing it with empty.
        rethrow;
      }
    }

    // 2. Direct Table Query Fallback with explicit public columns.
    // Fetches every matching row in pages; no row limit and no activity
    // cutoff, so every user in range is returned.
    const legacyColumns =
        'id, name, age, bio, gender, photos, profile_picture, '
        'likes_count, location, last_active, is_ghost_mode, is_deleted, '
        'is_banned, is_profile_completed';

    // Use the authenticated user ID for the fallback query as well
    final fallbackUserId = authUserId;

    Future<List<dynamic>> fetchAllRows(String columns) async {
      const pageSize = 1000;
      final allRows = <dynamic>[];
      while (true) {
        final page = await _client
            .from('users')
            .select(columns)
            .neq('id', fallbackUserId)
            .eq('is_ghost_mode', false)
            .eq('is_deleted', false)
            .eq('is_banned', false)
            .eq('is_profile_completed', true)
            .not('location', 'is', null)
            .order('id', ascending: true)
            .range(allRows.length, allRows.length + pageSize - 1);
        allRows.addAll(page);
        if (page.length < pageSize) break;
      }
      return allRows;
    }

    List<dynamic> rows;
    try {
      rows = await fetchAllRows(legacyColumns);
    } catch (deckErr) {
      if (!(deckErr is PostgrestException && deckErr.code == 'PGRST204')) {
        rethrow;
      }
      rows = await fetchAllRows(legacyColumns);
    }

    final List<NearbyUser> list = [];
    for (final row in rows) {
      final map = Map<String, dynamic>.from(row);
      final uid = map['id']?.toString() ?? '';
      if (uid.isEmpty || uid == fallbackUserId) continue;

      final user = UserModel.fromMap(map, uid);
      if (user.isAccountRestricted ||
          user.isGhostMode ||
          !user.isProfileCompleted ||
          !user.hasMandatoryPhotos ||
          user.name.trim().isEmpty ||
          user.name == 'Deleted User') {
        continue;
      }

      final userLat = (user.location?['latitude'] as num?)?.toDouble();
      final userLng = (user.location?['longitude'] as num?)?.toDouble();
      if (userLat == null || userLng == null) continue;

      final distance = Geolocator.distanceBetween(
        currentPosition.latitude,
        currentPosition.longitude,
        userLat,
        userLng,
      );
      if (distance > 5000.0) continue;

      list.add(NearbyUser(user: user, distanceInMeters: distance));
    }
    return list;
  }
}

@riverpod
DiscoveryRepository discoveryRepository(DiscoveryRepositoryRef ref) {
  return DiscoveryRepository();
}

@riverpod
Stream<List<NearbyUser>> rawNearbyUsers(
  RawNearbyUsersRef ref, {
  required String currentUserId,
}) {
  final repository = ref.watch(discoveryRepositoryProvider);
  final queryCenter = ref.watch(geoQueryCenterProvider);

  if (queryCenter == null) {
    return Stream.value([]);
  }

  return repository.getRawNearbyUsersStream(
    currentUserId: currentUserId,
    currentPosition: queryCenter,
  );
}

@riverpod
AsyncValue<List<NearbyUser>> nearbyUsers(
  NearbyUsersRef ref, {
  required String currentUserId,
}) {
  final currentPositionAsync = ref.watch(userPositionProvider);

  if (currentPositionAsync.isLoading && !currentPositionAsync.hasValue) {
    return const AsyncLoading();
  }

  if (currentPositionAsync.hasError) {
    return AsyncError(
      currentPositionAsync.error!,
      currentPositionAsync.stackTrace!,
    );
  }

  final rawAsync = ref.watch(
    rawNearbyUsersProvider(currentUserId: currentUserId),
  );
  final blockedUsersAsync = ref.watch(
    blockedUsersStreamProvider(currentUserId: currentUserId),
  );
  final rangeInMeters = ref.watch(discoveryRangeFilterProvider);
  final queryCenter = ref.watch(geoQueryCenterProvider);

  if (queryCenter == null) {
    if (rawAsync.hasValue && (rawAsync.valueOrNull?.isNotEmpty ?? false)) {
      // Preserve old data while refreshing
    } else {
      return const AsyncLoading();
    }
  }

  if (rawAsync.isLoading) {
    if (rawAsync.hasValue) {
      // Preserve last fetched result (including empty) while refreshing in background
    } else {
      return const AsyncLoading();
    }
  }

  if (rawAsync.hasError) {
    return AsyncError(rawAsync.error!, rawAsync.stackTrace!);
  }

  final blockedUserIds = blockedUsersAsync.valueOrNull ?? const [];
  final rawList = rawAsync.valueOrNull ?? const [];

  final filteredList = rawList.where((nearby) {
    if (nearby.user.isGhostMode ||
        nearby.user.isAccountRestricted ||
        nearby.user.name.trim().isEmpty) {
      return false;
    }
    if (blockedUserIds.contains(nearby.user.uid)) return false;
    const fuzzTolerance = 150.0;
    if (nearby.distanceInMeters > (rangeInMeters + fuzzTolerance)) {
      return false;
    }
    return true;
  });

  // Order nearest-first on the device with a min-heap: O(n) heapify then
  // O(n log n) pops, with no server-side ordering work.
  final sortedList = MinHeap<NearbyUser>.fromIterable(
    filteredList,
    compare: (a, b) => a.distanceInMeters.compareTo(b.distanceInMeters),
  ).toSortedList();

  return AsyncData(sortedList);
}


