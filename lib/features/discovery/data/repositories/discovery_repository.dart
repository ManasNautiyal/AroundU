import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/config/supabase_config.dart';
import '../../../../core/services/location_service.dart';
import '../../../safety/data/repositories/block_service.dart';
import '../models/nearby_user.dart';
import '../../presentation/controllers/discovery_providers.dart';

part 'discovery_repository.g.dart';

/// Coordinate representation for location fuzzing and radar distance calculation.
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
    try {
      final fuzzed = fuzzCoordinates(latitude, longitude);
      // PostGIS WKT point format: SRID=4326;POINT(lng lat)
      final pointWkt = 'SRID=4326;POINT(${fuzzed.longitude} ${fuzzed.latitude})';

      await _client.from('users').update({
        'location': pointWkt,
        'last_active': DateTime.now().toIso8601String(),
      }).eq('id', uid);
    } catch (e) {
      debugPrint('[DiscoveryRepository] Could not update location: $e');
    }
  }

  /// Updates the user's lastActive timestamp.
  Future<void> updateLastActive(String uid) async {
    try {
      await _client.from('users').update({
        'last_active': DateTime.now().toIso8601String(),
      }).eq('id', uid);
    } catch (e) {
      debugPrint('[DiscoveryRepository] Could not update last_active: $e');
    }
  }

  /// Streams nearby users reactively. Leverages PostGIS server-side RPC
  /// `get_nearby_users` with automatic fallback to distance-filtered table queries.
  Stream<List<NearbyUser>> getRawNearbyUsersStream({
    required String currentUserId,
    required Position currentPosition,
  }) {
    final controller = StreamController<List<NearbyUser>>();
    StreamSubscription<List<Map<String, dynamic>>>? tableSub;
    Timer? debounceTimer;
    Timer? periodicTimer;
    bool isDisposed = false;
    bool isFetching = false;
    bool needsRefetch = false;

    Future<void> fetchAndEmit() async {
      if (isDisposed) return;
      if (isFetching) {
        needsRefetch = true;
        return;
      }
      isFetching = true;
      try {
        final users = await _fetchNearbyUsersOnce(
          currentUserId: currentUserId,
          currentPosition: currentPosition,
        );
        if (!isDisposed && !controller.isClosed) {
          controller.add(users);
        }
      } catch (e) {
        debugPrint('[DiscoveryRepository] Nearby search error: $e');
        if (!isDisposed && !controller.isClosed) {
          controller.add([]);
        }
      } finally {
        isFetching = false;
        if (needsRefetch && !isDisposed) {
          needsRefetch = false;
          unawaited(fetchAndEmit());
        }
      }
    }

    void scheduleRefresh() {
      if (isDisposed) return;
      debounceTimer?.cancel();
      debounceTimer = Timer(const Duration(milliseconds: 400), fetchAndEmit);
    }

    controller.onListen = () {
      fetchAndEmit();

      try {
        tableSub = _client
            .from('users')
            .stream(primaryKey: ['id'])
            .eq('is_profile_completed', true)
            .listen(
              (_) => scheduleRefresh(),
              onError: (e) {
                debugPrint('[DiscoveryRepository] Users realtime error: $e');
              },
            );
      } catch (e) {
        debugPrint('[DiscoveryRepository] Users stream subscribe skipped: $e');
      }

      periodicTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => fetchAndEmit(),
      );
    };

    controller.onCancel = () {
      isDisposed = true;
      debounceTimer?.cancel();
      periodicTimer?.cancel();
      tableSub?.cancel();
      if (!controller.isClosed) {
        controller.close();
      }
    };

    return controller.stream;
  }

  Future<List<NearbyUser>> _fetchNearbyUsersOnce({
    required String currentUserId,
    required Position currentPosition,
  }) async {
    try {
      // 1. High-Performance PostGIS RPC call
      final rpcResult = await _client.rpc('get_nearby_users', params: {
        'lat': currentPosition.latitude,
        'lng': currentPosition.longitude,
        'radius_in_km': 1.0,
        'requesting_user_id': currentUserId,
      }).catchError((e) {
        debugPrint('[DiscoveryRepository] get_nearby_users RPC fallback: $e');
        return null;
      });

      if (rpcResult != null && rpcResult is List) {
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
                user.name.trim().isEmpty) {
              continue;
            }
            final userLat = (user.location?['latitude'] as num?)?.toDouble();
            final userLng = (user.location?['longitude'] as num?)?.toDouble();
            final distance = (map['distance_meters'] as num?)?.toDouble() ??
                (userLat != null && userLng != null
                    ? Geolocator.distanceBetween(
                        currentPosition.latitude,
                        currentPosition.longitude,
                        userLat,
                        userLng,
                      )
                    : null);
            if (distance == null) continue;
            rpcList.add(NearbyUser(user: user, distanceInMeters: distance));
          }
        }
        return rpcList;
      }
    } catch (e) {
      debugPrint('[DiscoveryRepository] RPC parse error, using fallback query: $e');
    }

    // 2. Direct Table Query Fallback with true client-side distance calculation
    final rows = await _client
        .from('users')
        .select()
        .neq('id', currentUserId)
        .eq('is_ghost_mode', false)
        .eq('is_deleted', false)
        .eq('is_banned', false)
        .eq('is_profile_completed', true)
        .order('last_active', ascending: false)
        .limit(200);

    final List<NearbyUser> list = [];
    for (final row in rows) {
      final map = Map<String, dynamic>.from(row);
      final uid = map['id']?.toString() ?? '';
      if (uid.isEmpty || uid == currentUserId) continue;

      final user = UserModel.fromMap(map, uid);
      if (user.isAccountRestricted ||
          user.isGhostMode ||
          !user.isProfileCompleted ||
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
      if (distance > 1000.0) continue;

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
    if (rawAsync.hasValue && (rawAsync.valueOrNull?.isNotEmpty ?? false)) {
      // Fall through to filter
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
  }).toList()
    ..sort((a, b) => a.distanceInMeters.compareTo(b.distanceInMeters));

  return AsyncData(filteredList);
}
