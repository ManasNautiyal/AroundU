import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:geoflutterfire_plus/geoflutterfire_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/location_service.dart';
import '../../../safety/data/repositories/block_service.dart';
import '../models/nearby_user.dart';
import '../../presentation/controllers/discovery_providers.dart';

part 'discovery_repository.g.dart';

class DiscoveryRepository {
  final FirebaseFirestore _firestore;

  DiscoveryRepository(this._firestore);

  bool get _isFirebaseInitialized {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Fuzzes raw GPS coordinates to snap to a ~150-meter grid.
  /// This prevents exact real-time tracking, trilateration, or home/office pinpointing
  /// by malicious actors querying raw Firestore documents (SEC-01).
  static GeoPoint fuzzCoordinates(double latitude, double longitude) {
    const double stepDegrees = 0.00135; // ~150 meters
    final fuzzedLat = (latitude / stepDegrees).round() * stepDegrees;
    final latRad = latitude * (math.pi / 180.0);
    final cosLat = math.cos(latRad).abs();
    final lngStep = cosLat > 0.05 ? (stepDegrees / cosLat) : stepDegrees;
    final fuzzedLng = (longitude / lngStep).round() * lngStep;

    // SEC-M05: Clamp coordinates to valid geographical bounds (-90..90, -180..180)
    // to prevent boundary overflow ArgumentError when rounding near poles/meridian
    final clampedLat = fuzzedLat.clamp(-90.0, 90.0);
    final clampedLng = fuzzedLng.clamp(-180.0, 180.0);

    return GeoPoint(
      double.parse(clampedLat.toStringAsFixed(6)),
      double.parse(clampedLng.toStringAsFixed(6)),
    );
  }

  /// Updates the user's location in Firestore as a privacy-fuzzed GeoPoint with GeoHash.
  Future<void> updateUserLocation({
    required String uid,
    required double latitude,
    required double longitude,
  }) async {
    if (!_isFirebaseInitialized) return;
    try {
      final fuzzedPoint = fuzzCoordinates(latitude, longitude);
      final geoFirePoint = GeoFirePoint(fuzzedPoint);
      await _firestore.collection('users').doc(uid).set({
        'location': geoFirePoint.data,
      }, SetOptions(merge: true));

      // Location updated successfully
    } catch (e) {
      debugPrint('Could not update user location: $e');
    }
  }

  /// Updates the user's lastActive timestamp.
  Future<void> updateLastActive(String uid) async {
    if (!_isFirebaseInitialized) return;
    try {
      await _firestore.collection('users').doc(uid).set({
        'lastActive': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Could not update active status: $e');
    }
  }

  /// Streams all users within 1 km of [currentPosition] with their distances.
  /// This is a stable stream — only the position affects the Firestore query.
  /// Further filtering (range, ghost mode, blocked) is done client-side in
  /// a separate provider to avoid tearing down this stream on every filter change.
  Stream<List<NearbyUser>> getRawNearbyUsersStream({
    required String currentUserId,
    required Position currentPosition,
  }) {
    if (!_isFirebaseInitialized) {
      return Stream.value([]);
    }

    try {
      final collectionRef = _firestore.collection('users');
      final geoRef = GeoCollectionReference(collectionRef);

      final center = GeoFirePoint(
        GeoPoint(currentPosition.latitude, currentPosition.longitude),
      );

      // Subscribe to users within 1 km; finer filtering is done client-side
      // in the nearbyUsersProvider to avoid re-subscribing on every filter change.
      return geoRef
          .subscribeWithin(
            center: center,
            radiusInKm: 1.0,
            field: 'location',
            geopointFrom: (data) {
              final rawLoc = data['location'];
              if (rawLoc is Map) {
                final gp = rawLoc['geopoint'];
                if (gp is GeoPoint) return gp;
              } else if (rawLoc is GeoPoint) {
                return rawLoc;
              }
              return const GeoPoint(0, 0);
            },
            strictMode: true,
          )
          .map((snapshots) {
            final List<NearbyUser> nearbyList = [];
            for (final doc in snapshots) {
              // Exclude current user
              if (doc.id == currentUserId) continue;

              final data = doc.data();
              if (data == null) continue;

              // Skip deleted/scrubbed accounts, empty names, or deleted users
              if (data['name'] == null ||
                  data['name'].toString().trim().isEmpty ||
                  data['name'] == '[Deleted Account]' ||
                  data['name'] == 'Deleted User' ||
                  data['isDeleted'] == true ||
                  data['isGhostMode'] == true) {
                continue;
              }

              final user = UserModel.fromMap(data, doc.id);

              final locationMap = data['location'];
              GeoPoint? geopoint;
              if (locationMap is Map) {
                final gp = locationMap['geopoint'];
                if (gp is GeoPoint) geopoint = gp;
              } else if (locationMap is GeoPoint) {
                geopoint = locationMap;
              }
              if (geopoint == null) continue;

              // Calculate distance in meters for client-side filtering
              final distance = Geolocator.distanceBetween(
                currentPosition.latitude,
                currentPosition.longitude,
                geopoint.latitude,
                geopoint.longitude,
              );

              nearbyList.add(
                NearbyUser(user: user, distanceInMeters: distance),
              );
            }

            // Sort by distance (closest first)
            nearbyList.sort(
              (a, b) => a.distanceInMeters.compareTo(b.distanceInMeters),
            );
            return nearbyList;
          });
    } catch (e) {
      debugPrint('Could not search for nearby people: $e');
      return Stream.value([]);
    }
  }
}

@riverpod
DiscoveryRepository discoveryRepository(DiscoveryRepositoryRef ref) {
  return DiscoveryRepository(FirebaseFirestore.instance);
}

/// Stable raw geo-stream that only depends on the user's position.
/// This avoids tearing down and re-subscribing the Firestore listener
/// every time a client-side filter (range, ghost mode, blocked) changes.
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

/// Filtered provider that applies range, ghost mode, and blocked user filters
/// on top of the stable raw geo-stream. Changing these filters does NOT
/// re-subscribe to Firestore — only the client-side list is re-filtered.
@riverpod
AsyncValue<List<NearbyUser>> nearbyUsers(
  NearbyUsersRef ref, {
  required String currentUserId,
}) {
  // Location updates are handled by locationTrackerProvider in app_observers.dart

  final currentPositionAsync = ref.watch(userPositionProvider);

  // 1. Forward location acquisition errors to UI so RadarScreen can show
  // LocationPermission/LocationServices dialogs instead of false "No One is AroundU"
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

  // 2. While waiting for location or query center, stay in loading state
  // to avoid flashing a false empty state.
  if (queryCenter == null || currentPositionAsync.isLoading) {
    if (rawAsync.hasValue && (rawAsync.valueOrNull?.isNotEmpty ?? false)) {
      // Preserve old data while refreshing
    } else {
      return const AsyncLoading();
    }
  }

  if (rawAsync.isLoading || blockedUsersAsync.isLoading) {
    // Preserve old data while refreshing if available
    if (rawAsync.hasValue && (rawAsync.valueOrNull?.isNotEmpty ?? false)) {
      // will just fall through to the filter below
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
  final currentPos = currentPositionAsync.valueOrNull;

  final filteredList =
      rawList
          .map((nearby) {
            // Recalculate distance using precise current position
            double preciseDistance = nearby.distanceInMeters;
            if (currentPos != null) {
              final loc = nearby.user.location;
              if (loc != null) {
                final gp = loc['geopoint'];
                if (gp is GeoPoint) {
                  preciseDistance = Geolocator.distanceBetween(
                    currentPos.latitude,
                    currentPos.longitude,
                    gp.latitude,
                    gp.longitude,
                  );
                }
              }
            }
            return NearbyUser(
              user: nearby.user,
              distanceInMeters: preciseDistance,
            );
          })
          .where((nearby) {
            // Exclude users in Ghost Mode or deleted accounts
            if (nearby.user.isGhostMode ||
                nearby.user.isAccountDeleted ||
                nearby.user.name.trim().isEmpty) {
              return false;
            }
            // Exclude blocked users
            if (blockedUserIds.contains(nearby.user.uid)) return false;
            // Enforce discovery range with tolerance buffer for privacy grid fuzzing (~150m)
            const fuzzTolerance = 150.0;
            if (nearby.distanceInMeters > (rangeInMeters + fuzzTolerance)) {
              return false;
            }
            return true;
          })
          .toList()
        ..sort((a, b) => a.distanceInMeters.compareTo(b.distanceInMeters));

  return AsyncData(filteredList);
}
