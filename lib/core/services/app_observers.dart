import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import '../../features/auth/data/repositories/auth_repository.dart';
import '../../features/chat/presentation/controllers/proximity_rooms_controller.dart';
import '../../features/connections/data/repositories/interaction_repository.dart';
import '../../features/discovery/data/repositories/discovery_repository.dart';
import '../../features/discovery/presentation/controllers/discovery_providers.dart';
import '../../features/safety/data/repositories/block_service.dart';
import 'location_service.dart';
import 'notification_service.dart';
import '../utils/input_sanitizer.dart';
import '../../features/connections/data/models/interaction_model.dart';
import '../../features/connections/data/models/message_request_model.dart';

import '../../features/discovery/data/repositories/user_repository.dart';
import '../../features/discovery/data/models/nearby_user.dart';

/// Global provider for tracking user location dynamically.
/// Ensures location is present and updated dynamically while respecting Ghost Mode.
/// Must be manually started via [LocationTrackerController.start()] after user grants permission.
class LocationTrackerController {
  LocationTrackerController(this._ref);

  final Ref _ref;
  Position? _lastWrittenPosition;
  String? _lastWrittenUid;
  DateTime? _lastWriteTime;
  Timer? _retryTimer;
  var _isDisposed = false;
  var _isStarted = false;
  var _positionListenerAdded = false;

  /// Retries a failed location write so an account is never left with a NULL
  /// location just because one write failed (network blip, stale session).
  void _scheduleRetry(Position position) {
    if (_isDisposed || !_isStarted) return;
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 15), () {
      if (_isDisposed || !_isStarted) return;
      final latest = _ref.read(userPositionProvider).valueOrNull ?? position;
      writeLocation(latest, force: true);
    });
  }

  Future<void> writeLocation(Position position, {bool force = false}) async {
    final currentUserId = _ref.read(authRepositoryProvider).currentUser?.uid;
    final userModelAsync = _ref.read(currentUserModelProvider);

    if (currentUserId == null) {
      appLog('LOCATION_TRACKER: No authenticated user, skipping write');
      return;
    }

    // Wait for profile load before writing so Ghost Mode / ban status is known
    if (userModelAsync.isLoading && !userModelAsync.hasValue) {
      appLog('LOCATION_TRACKER: Profile still loading, deferring location write');
      _scheduleRetry(position);
      return;
    }

    final userModel = userModelAsync.valueOrNull;
    final isGhostMode =
        (userModel?.isGhostMode ?? false) || _ref.read(ghostModeControllerProvider);
    if (isGhostMode) {
      appLog('LOCATION_TRACKER: Ghost mode is ON, skipping write');
      return;
    }
    if (userModel != null && userModel.isAccountRestricted) {
      appLog('LOCATION_TRACKER: Account restricted/deleted, skipping write');
      return;
    }

    final isLocationMissing =
        (_lastWrittenUid != currentUserId) ||
            ((userModel == null || userModel.location == null) &&
                _lastWrittenPosition == null);

    if (!force && !isLocationMissing && _lastWrittenPosition != null) {
      final distance = Geolocator.distanceBetween(
        _lastWrittenPosition!.latitude,
        _lastWrittenPosition!.longitude,
        position.latitude,
        position.longitude,
      );
      final now = DateTime.now();
      final secondsSinceLastWrite =
          _lastWriteTime == null ? 999 : now.difference(_lastWriteTime!).inSeconds;

      // Cost & Battery Optimization:
      // High-efficiency location throttling to prevent unnecessary Supabase writes.
      // Since coordinates are fuzzed to a ~150m grid anyway, micro-movements (< 100m)
      // do not change the discovery geohash cell.
      // - Skip write if user moved < 100m (no periodic active-status heartbeats).
      // - Debounce moving updates to at most once every 3 minutes (180s) unless moved > 300m.
      final isSubstantialMove = distance >= 100;
      final isSignificantTransit = distance >= 300;

      if (!isSubstantialMove) {
        // Micromovement within current fuzzed grid cell skip write
        return;
      }
      if (secondsSinceLastWrite < 180 && !isSignificantTransit) {
        // Debounce transit: wait at least 3 minutes between writes unless moved > 300m
        return;
      }
      appLog(
        'LOCATION_TRACKER: Moved ${distance.toStringAsFixed(1)}m (${secondsSinceLastWrite}s), writing throttled location to Supabase',
      );
    } else {
      appLog(
        'LOCATION_TRACKER: Writing position to Supabase (force=$force, missing=$isLocationMissing)',
      );
    }

    try {
      await _ref
          .read(discoveryRepositoryProvider)
          .updateUserLocation(
            uid: currentUserId,
            latitude: position.latitude,
            longitude: position.longitude,
          );
      _lastWrittenPosition = position;
      _lastWrittenUid = currentUserId;
      _lastWriteTime = DateTime.now();
      _retryTimer?.cancel();
      _retryTimer = null;
      appLog('LOCATION_TRACKER: Successfully wrote location to Supabase');
      if (!_isDisposed) {
        _ref.invalidate(proximityRoomsProvider);
      }
    } catch (e) {
      appLog('LOCATION_TRACKER: FAILED to write location: $e');
      _scheduleRetry(position);
    }
  }

  void start() {
    if (_isStarted || _isDisposed) return;
    _isStarted = true;
    appLog('LOCATION_TRACKER: Started');

    // 1. Listen to position stream updates
    if (!_positionListenerAdded) {
      _positionListenerAdded = true;
      _ref.listen<AsyncValue<Position>>(userPositionProvider, (previous, next) {
        final position = next.valueOrNull;
        if (position != null) {
          writeLocation(position);
        }
      });
    }

    // 2. Listen to Ghost Mode toggle: when turned off, write location immediately
    _ref.listen<bool>(ghostModeControllerProvider, (previous, isGhost) async {
      if (!isGhost) {
        _lastWrittenPosition = null;
        final pos = _ref.read(userPositionProvider).valueOrNull;
        if (pos != null) {
          writeLocation(pos, force: true);
        } else {
          try {
            final freshPos =
                await _ref.read(locationServiceProvider).getCurrentPosition();
            writeLocation(freshPos, force: true);
          } catch (_) {}
        }
      }
    });

    // 3. Listen to currentUserModelProvider: heal missing location (or write initial once loaded)
    _ref.listen<AsyncValue<UserModel?>>(currentUserModelProvider, (
      previous,
      next,
    ) async {
      final user = next.valueOrNull;
      if (user != null &&
          !user.isGhostMode &&
          !user.isAccountRestricted &&
          (user.location == null || _lastWrittenPosition == null)) {
        final pos = _ref.read(userPositionProvider).valueOrNull;
        if (pos != null) {
          writeLocation(pos, force: user.location == null);
        } else {
          try {
            final freshPos =
                await _ref.read(locationServiceProvider).getCurrentPosition();
            writeLocation(freshPos, force: user.location == null);
          } catch (_) {}
        }
      }
    });

    // 4. Initial check on provider start
    final initialPos = _ref.read(userPositionProvider).valueOrNull;
    if (initialPos != null) {
      writeLocation(initialPos);
    } else {
      // Proactively request initial position if location permission is ready
      _ref.read(locationServiceProvider).checkPermission().then((perm) {
        if (perm == LocationPermission.always ||
            perm == LocationPermission.whileInUse) {
          _ref.read(locationServiceProvider).getCurrentPosition().then((pos) {
            writeLocation(pos, force: true);
          }).catchError((_) {});
        }
      }).catchError((_) {});
    }
  }

  void dispose() {
    _isDisposed = true;
    _retryTimer?.cancel();
    _retryTimer = null;
  }
}

final locationTrackerProvider = Provider<LocationTrackerController>((ref) {
  final controller = LocationTrackerController(ref);
  ref.onDispose(() => controller.dispose());
  return controller;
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
      final blocked =
          ref.read(blockedUsersStreamProvider(currentUserId: uid)).valueOrNull ??
              const [];
      for (final like in likes) {
        if (blocked.contains(like.senderId)) continue;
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
    final blocked =
        ref.read(blockedUsersStreamProvider(currentUserId: uid)).valueOrNull ??
            const [];
    for (final request in requests) {
      if (request.receiverId != uid || blocked.contains(request.senderId)) {
        continue;
      }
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

/// Global provider for observing app resume transitions and location permissions.
final lifecycleObserverProvider = Provider.family<void, String>((ref, uid) {
  // Throttle resume permission checks to avoid redundant OS queries
  // when the app is quickly backgrounded/foregrounded.
  DateTime? lastResumeTime;

  final listener = AppLifecycleListener(
    onResume: () async {
      final now = DateTime.now();
      if (lastResumeTime != null && now.difference(lastResumeTime!).inSeconds < 30) {
        return;
      }
      lastResumeTime = now;

      try {
        final locService = ref.read(locationServiceProvider);
        final serviceEnabled = await locService
            .isLocationServiceEnabled()
            .timeout(const Duration(seconds: 4), onTimeout: () => false);
        final perm = serviceEnabled
            ? await locService
                .checkPermission()
                .timeout(const Duration(seconds: 4), onTimeout: () => LocationPermission.denied)
            : LocationPermission.denied;
        final isOkNow = serviceEnabled &&
            (perm == LocationPermission.always ||
                perm == LocationPermission.whileInUse);
        final prevStatus =
            ref.read(locationPermissionAndServiceStatusProvider);
        final wasOk = prevStatus.valueOrNull;

        if (prevStatus.hasError || (wasOk != null && wasOk != isOkNow)) {
          ref.invalidate(locationPermissionAndServiceStatusProvider);
          ref.invalidate(userPositionProvider);
        } else if (isOkNow && ref.read(userPositionProvider).hasError) {
          ref.invalidate(userPositionProvider);
        }
      } catch (_) {}
    },
  );

  ref.onDispose(() {
    listener.dispose();
  });
});


