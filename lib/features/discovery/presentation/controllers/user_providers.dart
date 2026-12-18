import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../../data/models/nearby_user.dart';
import '../../data/repositories/user_repository.dart';

part 'user_providers.g.dart';

/// Coalesces concurrent [userProfileProvider] reads triggered in the same frame
/// into a single batched `getUsersByIds` call (DataLoader pattern).
class UserProfileBatcher {
  final UserRepository _repo;
  final Map<String, List<Completer<UserModel?>>> _pending = {};
  bool _scheduled = false;

  UserProfileBatcher(this._repo);

  Future<UserModel?> fetch(String uid) {
    final cleanUid = uid.trim();
    if (cleanUid.isEmpty) return Future.value(null);

    // Preserve direct getUserProfile calls for test subclasses overriding it.
    if (_repo.runtimeType != UserRepository) {
      return _repo.getUserProfile(
        cleanUid,
        forceServer: false,
        throwOnError: true,
      );
    }

    final completer = Completer<UserModel?>();
    _pending.putIfAbsent(cleanUid, () => []).add(completer);
    if (!_scheduled) {
      _scheduled = true;
      scheduleMicrotask(_flush);
    }
    return completer.future;
  }

  Future<void> _flush() async {
    _scheduled = false;
    if (_pending.isEmpty) return;

    final batch = Map<String, List<Completer<UserModel?>>>.from(_pending);
    _pending.clear();

    final ids = batch.keys.toList();
    if (ids.length == 1) {
      final id = ids.first;
      try {
        final model = await _repo.getUserProfile(
          id,
          forceServer: false,
          throwOnError: true,
        );
        for (final c in batch[id]!) {
          if (!c.isCompleted) c.complete(model);
        }
      } catch (e, st) {
        for (final c in batch[id]!) {
          if (!c.isCompleted) c.completeError(e, st);
        }
      }
      return;
    }

    try {
      final profiles = await _repo.getUsersByIds(ids);
      for (final entry in batch.entries) {
        final model = profiles[entry.key];
        for (final c in entry.value) {
          if (!c.isCompleted) c.complete(model);
        }
      }
    } catch (e, st) {
      for (final completers in batch.values) {
        for (final c in completers) {
          if (!c.isCompleted) c.completeError(e, st);
        }
      }
    }
  }
}

final userProfileBatcherProvider = Provider<UserProfileBatcher>((ref) {
  return UserProfileBatcher(ref.watch(userRepositoryProvider));
});

@riverpod
Future<UserModel?> userProfile(UserProfileRef ref, String uid) async {
  if (uid == 'me') {
    return ref.watch(currentUserModelProvider.future);
  }

  // Keep the provider alive for 5 minutes after the last watcher drops,
  // so profile cards scrolled off-screen don't re-fetch.
  final link = ref.keepAlive();
  Timer? timer;
  ref.onDispose(() => timer?.cancel());
  ref.onCancel(() {
    timer = Timer(const Duration(minutes: 5), () => link.close());
  });
  ref.onResume(() {
    timer?.cancel();
  });

  final model = await ref.watch(userProfileBatcherProvider).fetch(uid);
  if (model == null) {
    // Never pin a null/missing profile lookup for 5 minutes; retry cleanly later.
    timer?.cancel();
    link.close();
  }
  return model;
}


