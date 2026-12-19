import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/repositories/user_repository.dart';
import '../../data/repositories/discovery_repository.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../../core/services/location_service.dart';

part 'discovery_providers.g.dart';

@riverpod
class GhostModeController extends _$GhostModeController {
  @override
  bool build() {
    final userModel = ref.watch(currentUserModelProvider).valueOrNull;
    return userModel?.isGhostMode ?? false;
  }

  Future<void> setGhostMode(bool enabled) async {
    if (state == enabled) return;
    final previous = state;
    state = enabled;
    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    if (uid != null) {
      try {
        await ref.read(userRepositoryProvider).updateGhostMode(uid, enabled);
        if (!enabled) {
          // When disabling ghost mode, restore user location immediately
          try {
            final pos = await ref
                .read(locationServiceProvider)
                .getCurrentPosition()
                .timeout(const Duration(seconds: 4));
            await ref.read(discoveryRepositoryProvider).updateUserLocation(
              uid: uid,
              latitude: pos.latitude,
              longitude: pos.longitude,
            );
            ref.invalidate(currentUserModelProvider);
          } catch (_) {}
        }
      } catch (e) {
        state = previous;
        rethrow;
      }
    }
  }

  Future<void> toggle() async {
    await setGhostMode(!state);
  }
}

/// Holds the user's chosen discovery range in meters (fixed at 5 km, matching
/// the default `users.discovery_radius` and the server-side RPC limit).
@riverpod
class DiscoveryRangeFilter extends _$DiscoveryRangeFilter {
  static const double maxRangeMeters = 5000.0;

  @override
  double build() => maxRangeMeters;

  void setRange(double meters) {
    state = meters.clamp(50.0, maxRangeMeters);
  }
}


