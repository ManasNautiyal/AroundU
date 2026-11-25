import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../../data/models/nearby_user.dart';
import '../../data/repositories/user_repository.dart';

part 'user_providers.g.dart';

@riverpod
Future<UserModel?> userProfile(UserProfileRef ref, String uid) async {
  if (uid == 'me') {
    return ref.watch(currentUserModelProvider.future);
  }

  // Keep the provider alive for 5 minutes after the last watcher drops,
  // so profile cards scrolled off-screen don't re-fetch from Firestore.
  final link = ref.keepAlive();
  Timer? timer;
  ref.onDispose(() => timer?.cancel());
  ref.onCancel(() {
    // Start a 5-minute countdown when the last listener goes away.
    timer = Timer(const Duration(minutes: 5), () => link.close());
  });
  ref.onResume(() {
    // A new listener appeared before the timer fired — cancel disposal.
    timer?.cancel();
  });

  return ref
      .watch(userRepositoryProvider)
      .getUserProfile(uid, forceServer: false, throwOnError: true);
}
