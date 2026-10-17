import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/repositories/user_repository.dart';
import '../../../auth/data/repositories/auth_repository.dart';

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
