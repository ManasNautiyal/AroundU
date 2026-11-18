import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import '../../features/auth/data/repositories/auth_repository.dart';
import '../../features/connections/data/repositories/interaction_repository.dart';
import '../../features/discovery/data/repositories/discovery_repository.dart';
import '../../features/discovery/presentation/controllers/discovery_providers.dart';
import 'location_service.dart';
import 'notification_service.dart';
import '../../features/connections/data/models/interaction_model.dart';
import '../../features/connections/data/models/message_request_model.dart';

import '../../features/discovery/data/repositories/user_repository.dart';
import '../../features/discovery/data/models/nearby_user.dart';

/// Global provider for tracking user location in Firestore dynamically.
/// Ensures location is always present in Firestore, healing missing locations
/// and updating dynamically as the user moves.
final locationTrackerProvider = Provider<void>((ref) {
  Position? lastWrittenPosition;
  DateTime? lastWriteTime;

  Future<void> writeLocation(Position position, {bool force = false}) async {
    final currentUserId = ref.read(authRepositoryProvider).currentUser?.uid;
    final isGhostMode = ref.read(ghostModeControllerProvider);
    final userModel = ref.read(currentUserModelProvider).valueOrNull;

    if (currentUserId == null) {
      debugPrint('LOCATION_TRACKER: No authenticated user, skipping write');
      return;
    }
    if (isGhostMode) {
      debugPrint('LOCATION_TRACKER: Ghost mode is ON, skipping write');
      return;
    }

    final isLocationMissing = userModel?.location == null;

    if (!force && !isLocationMissing && lastWrittenPosition != null) {
      final distance = Geolocator.distanceBetween(
        lastWrittenPosition!.latitude,
        lastWrittenPosition!.longitude,
        position.latitude,
        position.longitude,
      );
      final now = DateTime.now();
      final secondsSinceLastWrite =
          lastWriteTime == null ? 999 : now.difference(lastWriteTime!).inSeconds;

      // Cost & Battery Optimization:
      // High-efficiency location throttling to prevent unnecessary Firestore writes (Cost Reduction Tier).
      // Since coordinates are fuzzed to a ~150m grid anyway (SEC-01), micro-movements (< 100m)
      // do not change the discovery geohash cell.
      // - Skip write if user moved < 100m, unless 10 minutes (600s) have passed for heartbeat.
      // - Debounce moving updates to at most once every 3 minutes (180s) unless moved > 300m.
      final isSubstantialMove = distance >= 100;
      final isSignificantTransit = distance >= 300;
      final isHeartbeatDue = secondsSinceLastWrite >= 600;

      if (!isHeartbeatDue) {
        if (!isSubstantialMove) {
          // Micro-movement within current fuzzed grid cell — skip write
          return;
        }
        if (secondsSinceLastWrite < 180 && !isSignificantTransit) {
          // Debounce transit: wait at least 3 minutes between writes unless moved > 300m
          return;
        }
      }
      debugPrint(
        'LOCATION_TRACKER: Moved ${distance.toStringAsFixed(1)}m (${secondsSinceLastWrite}s), writing throttled location to Firestore',
      );
    } else {
      debugPrint(
        'LOCATION_TRACKER: Writing position to Firestore (force=$force, missing=$isLocationMissing)',
      );
    }

    try {
      await ref
          .read(discoveryRepositoryProvider)
          .updateUserLocation(
            uid: currentUserId,
            latitude: position.latitude,
            longitude: position.longitude,
          );
      lastWrittenPosition = position;
      lastWriteTime = DateTime.now();
      if (isLocationMissing) {
        ref.invalidate(currentUserModelProvider);
      }
      debugPrint('LOCATION_TRACKER: Successfully wrote location to Firestore');
    } catch (e) {
      debugPrint('LOCATION_TRACKER: FAILED to write location: $e');
    }
  }

  // 1. Listen to position stream updates
  ref.listen<AsyncValue<Position>>(userPositionProvider, (previous, next) {
    final position = next.valueOrNull;
    if (position != null) {
      writeLocation(position);
    }
  });

  // 2. Listen to Ghost Mode toggle: when turned off, write location immediately
  ref.listen<bool>(ghostModeControllerProvider, (previous, isGhost) async {
    if (!isGhost) {
      lastWrittenPosition = null;
      final pos = ref.read(userPositionProvider).valueOrNull;
      if (pos != null) {
        writeLocation(pos, force: true);
      } else {
        try {
          final freshPos =
              await ref.read(locationServiceProvider).getCurrentPosition();
          writeLocation(freshPos, force: true);
        } catch (_) {}
      }
    }
  });

  // 3. Listen to currentUserModelProvider: if profile has no location, heal it!
  ref.listen<AsyncValue<UserModel?>>(currentUserModelProvider, (
    previous,
    next,
  ) async {
    final user = next.valueOrNull;
    if (user != null && user.location == null && !user.isGhostMode) {
      final pos = ref.read(userPositionProvider).valueOrNull;
      if (pos != null) {
        writeLocation(pos, force: true);
      } else {
        try {
          final freshPos =
              await ref.read(locationServiceProvider).getCurrentPosition();
          writeLocation(freshPos, force: true);
        } catch (_) {}
      }
    }
  });

  // 4. Initial check on provider creation
  final initialPos = ref.read(userPositionProvider).valueOrNull;
  if (initialPos != null) {
    writeLocation(initialPos);
  } else {
    // Proactively request initial position if location permission is ready
    ref.read(locationServiceProvider).checkPermission().then((perm) {
      if (perm == LocationPermission.always ||
          perm == LocationPermission.whileInUse) {
        ref.read(locationServiceProvider).getCurrentPosition().then((pos) {
          writeLocation(pos, force: true);
        }).catchError((_) {});
      }
    }).catchError((_) {});
  }
});

/// Global provider for observing incoming interactions and triggering local notifications.
final interactionObserverProvider = Provider.family<void, String>((ref, uid) {
  final startTime = DateTime.now();
  final Set<String> notifiedLikeIds = {};
  final Set<String> notifiedRequestIds = {};

  // 1. Listen to incoming Likes
  ref.listen<AsyncValue<List<InteractionModel>>>(
    receivedLikesStreamProvider(currentUserId: uid),
    (previous, next) {
      final likes = next.valueOrNull ?? [];
      for (final like in likes) {
        if (like.timestamp.isAfter(startTime) && notifiedLikeIds.add(like.id)) {
          NotificationService.showNotification(
            id: like.id.hashCode,
            title: 'New Like!',
            body: 'Someone liked your profile.',
          );
        }
      }
    },
  );

  // 2. Listen to incoming Connection Requests
  ref.listen<
    AsyncValue<List<MessageRequestModel>>
  >(connectionRequestsStreamProvider(currentUserId: uid), (previous, next) {
    final requests = next.valueOrNull ?? [];
    for (final request in requests) {
      if (request.timestamp.isAfter(startTime) && notifiedRequestIds.add(request.id)) {
        // B-11: Truncate intro message to avoid notification overflow
        final preview = request.introMessage.length > 80
            ? '${request.introMessage.substring(0, 80)}…'
            : request.introMessage;
        NotificationService.showNotification(
          id: request.id.hashCode,
          title: 'Connection Request!',
          body: 'You received a new connection request: "$preview"',
        );
      }
    }
  });
});

/// Global provider for tracking app lifecycle state to update lastActive
final lifecycleObserverProvider = Provider.family<void, String>((ref, uid) {
  final repository = ref.read(discoveryRepositoryProvider);

  // Update immediately when first starting tracking
  repository.updateLastActive(uid);

  // OPT-C: Throttle resume invalidations to avoid redundant Firestore re-queries
  // when the app is quickly backgrounded/foregrounded (e.g., switching apps briefly).
  DateTime? lastResumeTime;

  // Create a listener that updates last active and refreshes location status when the app resumes
  final listener = AppLifecycleListener(
    onResume: () {
      final now = DateTime.now();
      // Skip if we already handled a resume in the last 30 seconds
      if (lastResumeTime != null && now.difference(lastResumeTime!).inSeconds < 30) {
        return;
      }
      lastResumeTime = now;

      repository.updateLastActive(uid);
      ref.invalidate(locationPermissionAndServiceStatusProvider);
      // Only invalidate position — geoQueryCenter has its own 200m threshold
      // that handles movement detection without needing a full reset.
      ref.invalidate(userPositionProvider);
    },
  );

  ref.onDispose(() {
    listener.dispose();
  });
});
