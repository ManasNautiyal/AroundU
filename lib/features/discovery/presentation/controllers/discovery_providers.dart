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
    state = enabled;
    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    if (uid != null) {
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
    }
  }

  Future<void> toggle() async {
    await setGhostMode(!state);
  }
}

/// Holds the user's chosen discovery range in meters (50 – 300 m).
/// Defaults to 300 m so all nearby users are visible initially.
@riverpod
class DiscoveryRangeFilter extends _$DiscoveryRangeFilter {
  @override
  double build() => 300.0;

  void setRange(double meters) {
    state = meters.clamp(50.0, 300.0);
  }
}
