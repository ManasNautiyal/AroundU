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

/// Global provider for tracking user location in Firestore dynamically.
/// Only writes to Firestore when the user has moved more than 50 meters.
final locationTrackerProvider = Provider<void>((ref) {
  Position? lastWrittenPosition;

  ref.listen<AsyncValue<Position>>(userPositionProvider, (
    previous,
    next,
  ) async {
    final position = next.valueOrNull;
    final currentUserId = ref.read(authRepositoryProvider).currentUser?.uid;
    final isGhostMode = ref.read(ghostModeControllerProvider);

    if (position != null && currentUserId != null && !isGhostMode) {
      // Only write if moved more than 50 meters from last written position
      if (lastWrittenPosition != null) {
        final distance = Geolocator.distanceBetween(
          lastWrittenPosition!.latitude,
          lastWrittenPosition!.longitude,
          position.latitude,
          position.longitude,
        );
        if (distance < 50) return; // Skip write — not enough movement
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
      } catch (_) {
        // Fail silently in background
      }
    }
  });
});

/// Global provider for observing incoming interactions and triggering local notifications.
final interactionObserverProvider = Provider.family<void, String>((ref, uid) {
  final startTime = DateTime.now();

  // 1. Listen to incoming Likes
  ref.listen<AsyncValue<List<InteractionModel>>>(
    receivedLikesStreamProvider(currentUserId: uid),
    (previous, next) {
      final likes = next.valueOrNull ?? [];
      for (final like in likes) {
        if (like.timestamp.isAfter(startTime)) {
          NotificationService.showNotification(
            id: like.id.hashCode,
            title: 'New Like! ❤️',
            body: 'Someone liked your profile.',
          );
        }
      }
    },
  );

  // 3. Listen to incoming Connection Requests
  ref.listen<
    AsyncValue<List<MessageRequestModel>>
  >(connectionRequestsStreamProvider(currentUserId: uid), (previous, next) {
    final requests = next.valueOrNull ?? [];
    for (final request in requests) {
      if (request.timestamp.isAfter(startTime)) {
        NotificationService.showNotification(
          id: request.id.hashCode,
          title: 'Connection Request! 📩',
          body:
              'You received a new connection request: "${request.introMessage}"',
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

  // Create a listener that updates last active when the app resumes
  final listener = AppLifecycleListener(
    onResume: () {
      repository.updateLastActive(uid);
    },
  );

  ref.onDispose(() {
    listener.dispose();
  });
});
