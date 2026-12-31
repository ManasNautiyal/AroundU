import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart' show FLucideIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/connections/data/repositories/interaction_repository.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
import 'package:aroundu/features/discovery/presentation/widgets/profile_reel_page.dart';

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository(this._user, {required SupabaseClient client})
      : super(client: client);

  final User _user;

  @override
  User? get currentUser => _user;
}

class _FakeInteractionRepository extends InteractionRepository {
  _FakeInteractionRepository({required SupabaseClient client})
      : super(client: client);

  @override
  Future<bool> sendLike({
    required String currentUserId,
    required String targetUserId,
  }) async =>
      false;
}

void main() {
  testWidgets(
    'ProfileReelPage heart burst animation remains visible past 1.6s and cleans up cleanly',
    (tester) async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );

      final currentUser = User(
        id: 'u-self',
        appMetadata: const {'provider': 'email'},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      final target = NearbyUser(
        user: UserModel(
          uid: 'u-target',
          name: 'Maya',
          age: 23,
          bio: 'Coffee nearby',
          gender: 'Female',
          profilePictures: const [],
          profilePicture: '',
          isGhostMode: false,
          lastActive: DateTime(2026, 1, 1),
          isProfileCompleted: true,
        ),
        distanceInMeters: 42,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepository(currentUser, client: client),
            ),
            interactionRepositoryProvider.overrideWithValue(
              _FakeInteractionRepository(client: client),
            ),
            sentLikesStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value(const [])),
            matchesStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value(const [])),
            connectionRequestsStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value(const [])),
          ],
          child: MaterialApp(
            home: ProfileReelPage(nearbyUser: target),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Like'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      Finder heartBurstFinder() => find.byWidgetPredicate(
            (w) =>
                w is Icon &&
                w.icon == FLucideIcons.heart &&
                w.size == 108,
          );

      expect(heartBurstFinder(), findsOneWidget);

      // At 2250ms total elapsed, the heart burst must still be on screen at full opacity.
      await tester.pump(const Duration(milliseconds: 2000));
      expect(heartBurstFinder(), findsOneWidget);
      final opacityWidget = tester.widget<Opacity>(
        find.ancestor(of: heartBurstFinder(), matching: find.byType(Opacity)).first,
      );
      expect(opacityWidget.opacity, closeTo(1.0, 0.01));

      // After completing the 3200ms animation and feedback banner, overlay disappears cleanly.
      await tester.pump(const Duration(milliseconds: 1100));
      expect(heartBurstFinder(), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ProfileReelPage shows no default avatar on slide 0 when PFP is missing and user has posts',
    (tester) async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );

      final currentUser = User(
        id: 'u-self',
        appMetadata: const {'provider': 'email'},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      final target = NearbyUser(
        user: UserModel.fromMap({
          'name': 'Maya',
          'age': 23,
          'bio': 'Coffee nearby',
          'profile_picture': '',
          'photos': ['', 'https://cdn.example.com/post1.jpg'],
          'is_profile_completed': true,
        }, 'u-target'),
        distanceInMeters: 42,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepository(currentUser, client: client),
            ),
            interactionRepositoryProvider.overrideWithValue(
              _FakeInteractionRepository(client: client),
            ),
            sentLikesStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value(const [])),
            matchesStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value(const [])),
            connectionRequestsStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value(const [])),
          ],
          child: MaterialApp(
            home: ProfileReelPage(nearbyUser: target),
          ),
        ),
      );
      await tester.pump();

      final defaultAvatarImages = find.byWidgetPredicate(
        (w) =>
            w is Image &&
            w.image is AssetImage &&
            (w.image as AssetImage).assetName == 'assets/logo/app_logo.png',
      );
      // There is no default profile picture anywhere in the app: with no
      // PFP the hero renders nothing instead of a fallback avatar/logo.
      expect(defaultAvatarImages, findsNothing);
      expect(target.user.posts, equals(['https://cdn.example.com/post1.jpg']));
    },
  );
}
