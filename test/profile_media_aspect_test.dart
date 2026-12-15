import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/core/widgets/image_helper.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/connections/data/repositories/interaction_repository.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
import 'package:aroundu/features/discovery/presentation/widgets/profile_panels.dart';
import 'package:aroundu/features/discovery/presentation/widgets/profile_reel_page.dart';
import 'package:aroundu/features/discovery/presentation/widgets/user_profile_view.dart';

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

const _transparentPngDataUrl =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=';

User _testUser(String id) => User(
  id: id,
  appMetadata: const {'provider': 'email'},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-01-01T00:00:00Z',
);

UserModel _deckUser() => UserModel(
  uid: 'u-target',
  name: 'Maya',
  age: 23,
  bio: 'Coffee nearby and always up for a walk',
  aboutMe: 'UX designer by day, film photography by weekend.',
  interests: const ['Coffee', 'Music', 'Walks'],
  profilePictures: const [
    'https://cdn.example.com/pfp.jpg',
    'https://cdn.example.com/post1.jpg',
  ],
  profilePicture: 'https://cdn.example.com/pfp.jpg',
  isGhostMode: false,
  lastActive: DateTime(2026, 1, 1),
  isProfileCompleted: true,
);

Future<void> _pumpReel(WidgetTester tester, UserModel user) async {
  final client = SupabaseClient(
    'https://example.supabase.co',
    'test-anon-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(
          _FakeAuthRepository(_testUser('u-self'), client: client),
        ),
        interactionRepositoryProvider.overrideWithValue(
          _FakeInteractionRepository(client: client),
        ),
        sentLikesStreamProvider(
          currentUserId: 'u-self',
        ).overrideWith((ref) => Stream.value(const [])),
        matchesStreamProvider(
          currentUserId: 'u-self',
        ).overrideWith((ref) => Stream.value(const [])),
        connectionRequestsStreamProvider(
          currentUserId: 'u-self',
        ).overrideWith((ref) => Stream.value(const [])),
      ],
      child: MaterialApp(
        home: ProfileReelPage(
          nearbyUser: NearbyUser(user: user, distanceInMeters: 42),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets(
    'All deck panels share one fixed aspect-ratio frame and the bottom '
    'buttons do not move while horizontally scrolling',
    (tester) async {
      await _pumpReel(tester, _deckUser());
      await tester.pumpAndSettle();

      final photoSize = tester.getSize(find.byType(ProfilePhotoPanel).first);
      expect(photoSize.width / photoSize.height, closeTo(kProfileMediaAspectRatio, 0.01));
      // The panel is horizontally centred and fills most of the width.
      expect(
        tester.getCenter(find.byType(ProfilePhotoPanel).first).dx,
        closeTo(390 / 2, 1),
      );
      expect(photoSize.width, greaterThan(360));
      final likeButtonCenterBefore = tester.getCenter(find.text('Like'));

      // Navigate deterministically via the header panel segments.
      Future<void> goToPanel(int index) async {
        final segments = find.descendant(
          of: find.byType(ProfileDeckHeader),
          matching: find.byType(AnimatedContainer),
        );
        await tester.tapAt(tester.getCenter(segments.at(index)));
        await tester.pumpAndSettle();
      }

      // Photo -> About
      await goToPanel(1);
      final aboutSize = tester.getSize(find.byType(ProfileAboutPanel).first);
      expect(aboutSize, photoSize);
      expect(tester.getCenter(find.text('Like')), likeButtonCenterBefore);

      // About -> Interests
      await goToPanel(2);
      final interestsSize = tester.getSize(
        find.byType(ProfileInterestsPanel).first,
      );
      expect(interestsSize, photoSize);
      expect(tester.getCenter(find.text('Like')), likeButtonCenterBefore);

      // Interests -> post photo
      await goToPanel(3);
      final postSize = tester.getSize(find.byType(ProfilePhotoPanel).first);
      expect(postSize, photoSize);
      expect(tester.getCenter(find.text('Like')), likeButtonCenterBefore);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Deck header shows no panel label text (About Maya, Post 1, …) below the segments',
    (tester) async {
      await _pumpReel(tester, _deckUser());
      await tester.pumpAndSettle();

      final segments = find.descendant(
        of: find.byType(ProfileDeckHeader),
        matching: find.byType(AnimatedContainer),
      );
      // Segments still exist and stay tappable.
      expect(segments, findsWidgets);

      await tester.tapAt(tester.getCenter(segments.at(1)));
      await tester.pumpAndSettle();
      // Navigation worked (About panel heading), but its header label is gone.
      expect(find.text('About me'), findsOneWidget);
      expect(find.text('About Maya'), findsNothing);

      await tester.tapAt(tester.getCenter(segments.at(3)));
      await tester.pumpAndSettle();
      expect(find.text('Post 1'), findsNothing);
      expect(find.text('Post 2'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Tapping the centre of a reel photo opens the full-screen viewer',
    (tester) async {
      await _pumpReel(tester, _deckUser());
      await tester.pumpAndSettle();

      await tester.tapAt(
        tester.getCenter(find.byType(ProfilePhotoPanel).first),
      );
      // Let the tap-vs-double-tap arena resolve, then the page animates in.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.byType(FullScreenPhotoViewer), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'UserProfileView hero and posts all use the fixed profile aspect ratio',
    (tester) async {
      final user = _deckUser();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => AppTheme.ensureForuiTheme(
              context,
              Scaffold(
                body: SingleChildScrollView(
                  child: UserProfileView(user: user, likesCount: 3),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final ratios = tester
          .widgetList<AspectRatio>(find.byType(AspectRatio))
          .map((w) => w.aspectRatio)
          .toList();
      expect(ratios, isNotEmpty);
      for (final ratio in ratios) {
        expect(ratio, closeTo(kProfileMediaAspectRatio, 0.001));
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'UserProfileView shows profile details with text headings and no decorative icons',
    (tester) async {
      final user = _deckUser().copyWith(
        occupation: 'Designer',
        currently: 'Training for a 10k',
        lookingFor: 'New friends',
        favoriteSong: 'Lo-fi beats',
        favoriteMovie: 'Spirited Away',
        favoriteFood: 'Ramen',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => AppTheme.ensureForuiTheme(
              context,
              Scaffold(
                body: SingleChildScrollView(
                  child: UserProfileView(user: user, likesCount: 3),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Each value still renders.
      for (final value in [
        'Designer',
        'Training for a 10k',
        'New friends',
        'Lo-fi beats',
        'Spirited Away',
        'Ramen',
      ]) {
        expect(find.text(value), findsOneWidget, reason: value);
      }

      // Each element carries its text heading.
      for (final label in [
        'WORK / STUDY',
        'CURRENTLY',
        'HERE FOR',
        'FAVOURITE SONG',
        'FAVOURITE MOVIE OR SHOW',
        'GO-TO FOOD',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }

      // No decorative lucide icons next to the details.
      for (final icon in [
        FLucideIcons.briefcase,
        FLucideIcons.zap,
        FLucideIcons.compass,
        FLucideIcons.music,
        FLucideIcons.clapperboard,
        FLucideIcons.pizza,
      ]) {
        expect(find.byIcon(icon), findsNothing);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'FullScreenPhotoViewer displays images in their original ratio',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: FullScreenPhotoViewer(images: [_transparentPngDataUrl]),
        ),
      );
      await tester.pump();

      final image = tester.widget<Image>(find.byType(Image).first);
      expect(image.fit, BoxFit.contain);
      expect(tester.takeException(), isNull);
    },
  );

  test('deck panels arrange details on About and favourites on Interests', () {
    // Only single-line details: they belong to the About panel now.
    final detailsOnly = _deckUser().copyWith(
      bio: '',
      aboutMe: '',
      interests: const [],
      occupation: 'Designer',
      currently: 'Training for a 10k',
    );
    expect(
      buildProfilePanels(detailsOnly).map((p) => p.kind),
      [
        ProfilePanelKind.photo,
        ProfilePanelKind.about,
        ProfilePanelKind.post,
      ],
    );

    // Only a favourite: it belongs to the Interests panel.
    final favouriteOnly = _deckUser().copyWith(
      bio: '',
      aboutMe: '',
      interests: const [],
      favoriteSong: 'Lo-fi beats',
    );
    expect(
      buildProfilePanels(favouriteOnly).map((p) => p.kind),
      [
        ProfilePanelKind.photo,
        ProfilePanelKind.interests,
        ProfilePanelKind.post,
      ],
    );

    // Icebreaker prompts are capped at three.
    final prompted = _deckUser().copyWith(
      promptQuestion: 'My perfect Sunday looks like…',
      promptAnswer: 'Slow mornings and coffee',
    );
    expect(prompted.icebreakerPrompts.length, lessThanOrEqualTo(3));
    expect(prompted.icebreakerPrompts.single.answer, 'Slow mornings and coffee');
  });

  testWidgets(
    'About panel presents elements with text headings and the icebreaker prompt card',
    (tester) async {
      final user = _deckUser().copyWith(
        promptQuestion: 'My perfect Sunday looks like…',
        promptAnswer: 'Slow mornings and coffee',
        occupation: 'Designer',
        currently: 'Training for a 10k',
        lookingFor: 'New friends',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => AppTheme.ensureForuiTheme(
              context,
              Scaffold(body: ProfileAboutPanel(user: user, isActive: true)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ProfilePromptCard), findsOneWidget);
      expect(find.text('MY PERFECT SUNDAY LOOKS LIKE…'), findsOneWidget);
      expect(find.text('Slow mornings and coffee'), findsOneWidget);

      // Text headings label each element on the panel.
      expect(find.text('BIO'), findsOneWidget);
      expect(find.text('ABOUT ME'), findsOneWidget);
      expect(find.text('WORK / STUDY'), findsOneWidget);
      expect(find.text('Designer'), findsOneWidget);
      expect(find.text('CURRENTLY'), findsOneWidget);
      expect(find.text('Training for a 10k'), findsOneWidget);
      expect(find.text('HERE FOR'), findsOneWidget);
      expect(find.text('New friends'), findsOneWidget);

      expect(find.byIcon(FLucideIcons.sparkles), findsNothing);
      expect(find.byIcon(FLucideIcons.lightbulb), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Interests panel shows favourites as prompt cards without duplicated pills',
    (tester) async {
      final user = _deckUser().copyWith(
        favoriteSong: 'Lo-fi beats',
        favoriteMovie: 'Spirited Away',
        favoriteFood: 'Ramen',
        currently: 'Training for a 10k',
        lookingFor: 'New friends',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => AppTheme.ensureForuiTheme(
              context,
              Scaffold(
                body: ProfileInterestsPanel(user: user, isActive: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // At most three favourite prompt cards.
      expect(find.byType(ProfilePromptCard), findsNWidgets(3));
      expect(find.text('SONG ON REPEAT'), findsOneWidget);
      expect(find.text('Lo-fi beats'), findsOneWidget);
      expect(find.text('FAVOURITE MOVIE OR SHOW'), findsOneWidget);
      expect(find.text('Spirited Away'), findsOneWidget);
      expect(find.text('GO-TO FOOD'), findsOneWidget);
      expect(find.text('Ramen'), findsOneWidget);

      // currently/looking-for live on the About panel — not repeated here.
      expect(find.textContaining('Currently:'), findsNothing);
      expect(find.textContaining('Here for:'), findsNothing);

      // Interest chips still render.
      expect(find.text('Coffee'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
