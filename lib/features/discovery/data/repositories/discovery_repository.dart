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

  /// Streams nearby users. Leverages PostGIS server-side RPC `get_nearby_users`
  /// with automatic fallback to standard table queries.
  Stream<List<NearbyUser>> getRawNearbyUsersStream({
    required String currentUserId,
    required Position currentPosition,
  }) async* {
    try {
      // 1. High-Performance PostGIS RPC call
      final rpcResult = await _client.rpc('get_nearby_users', params: {
        'lat': currentPosition.latitude,
        'lng': currentPosition.longitude,
        'radius_in_km': 1.0,
        'requesting_user_id': currentUserId,
      }).catchError((_) => null);

      if (rpcResult != null && rpcResult is List) {
        final List<NearbyUser> rpcList = [];
        for (final row in rpcResult) {
          if (row is Map) {
            final map = Map<String, dynamic>.from(row);
            final uid = map['id']?.toString() ?? '';
            if (uid.isEmpty || uid == currentUserId) continue;

            final user = UserModel.fromMap(map, uid);
            final distance = (map['distance_meters'] as num?)?.toDouble() ??
                Geolocator.distanceBetween(
                  currentPosition.latitude,
                  currentPosition.longitude,
                  currentPosition.latitude,
                  currentPosition.longitude,
                );
            rpcList.add(NearbyUser(user: user, distanceInMeters: distance));
          }
        }
        yield rpcList;
        return;
      }
    } catch (_) {}

    // 2. Direct Table Query Fallback
    try {
      final rows = await _client
          .from('users')
          .select()
          .neq('id', currentUserId)
          .eq('is_ghost_mode', false)
          .limit(50);

      final List<NearbyUser> list = [];
      for (final row in rows) {
        final map = Map<String, dynamic>.from(row);
        final uid = map['id']?.toString() ?? '';
        if (uid.isEmpty || uid == currentUserId) continue;

        if (map['is_deleted'] == true ||
            map['name'] == null ||
            map['name'].toString().trim().isEmpty ||
            map['name'] == 'Deleted User') {
          continue;
        }

        final user = UserModel.fromMap(map, uid);
        list.add(NearbyUser(user: user, distanceInMeters: 50.0));
      }
      yield list;
    } catch (e) {
      debugPrint('[DiscoveryRepository] Nearby search error: $e');
      yield [];
    }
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

  if (queryCenter == null || currentPositionAsync.isLoading) {
    if (rawAsync.hasValue && (rawAsync.valueOrNull?.isNotEmpty ?? false)) {
      // Preserve old data while refreshing
    } else {
      return const AsyncLoading();
    }
  }

  if (rawAsync.isLoading || blockedUsersAsync.isLoading) {
    if (rawAsync.hasValue && (rawAsync.valueOrNull?.isNotEmpty ?? false)) {
      // Fall through to filter
    } else {
      return const AsyncLoading();
    }
  }

  if (rawAsync.hasError) {
    return AsyncError(rawAsync.error!, rawAsync.stackTrace!);
  }

  if (blockedUsersAsync.hasError) {
    return AsyncError(blockedUsersAsync.error!, blockedUsersAsync.stackTrace!);
  }

  final blockedUserIds = blockedUsersAsync.valueOrNull ?? const [];
  final rawList = rawAsync.valueOrNull ?? const [];

  final filteredList = rawList.where((nearby) {
    if (nearby.user.isGhostMode ||
        nearby.user.isAccountDeleted ||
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
