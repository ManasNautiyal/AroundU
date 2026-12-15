import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/core/widgets/aroundu_ui.dart';
import 'package:aroundu/core/widgets/image_helper.dart';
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
  }) async => false;
}

void _useLayout(
  WidgetTester tester, {
  required TargetPlatform platform,
  required Size logicalSize,
}) {
  tester.view.physicalSize = logicalSize;
  tester.view.devicePixelRatio = 1.0;
  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    debugDefaultTargetPlatformOverride = null;
  });
}

Future<bool> _isDesktopLayoutAt(
  WidgetTester tester, {
  required TargetPlatform platform,
  required Size logicalSize,
}) async {
  _useLayout(tester, platform: platform, logicalSize: logicalSize);
  bool? result;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          result = AppTheme.isDesktopLayout(context);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  await tester.pump();
  return result!;
}

void main() {
  testWidgets('isDesktopLayout: mobile screens/platforms never qualify', (
    tester,
  ) async {
    // Mobile screen (narrow) on a mobile platform.
    expect(
      await _isDesktopLayoutAt(
        tester,
        platform: TargetPlatform.android,
        logicalSize: const Size(390, 844),
      ),
      isFalse,
    );
    // Mobile app at a wide/tablet width — still the mobile version.
    expect(
      await _isDesktopLayoutAt(
        tester,
        platform: TargetPlatform.android,
        logicalSize: const Size(1280, 800),
      ),
      isFalse,
    );
    expect(
      await _isDesktopLayoutAt(
        tester,
        platform: TargetPlatform.iOS,
        logicalSize: const Size(1280, 800),
      ),
      isFalse,
    );
    // Desktop OS squeezed into a mobile-sized window behaves as mobile.
    expect(
      await _isDesktopLayoutAt(
        tester,
        platform: TargetPlatform.windows,
        logicalSize: const Size(500, 800),
      ),
      isFalse,
    );
  });

  testWidgets('isDesktopLayout: desktop platforms at desktop width qualify', (
    tester,
  ) async {
    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    ]) {
      expect(
        await _isDesktopLayoutAt(
          tester,
          platform: platform,
          logicalSize: const Size(1280, 800),
        ),
        isTrue,
        reason: '$platform at desktop width',
      );
    }
  });

  testWidgets(
    'horizontal scroll button is absent on a mobile screen and a minimal '
    '30px button that fires on desktop',
    (tester) async {
      var taps = 0;
      Widget harness() => MaterialApp(
        home: Align(
          alignment: Alignment.centerLeft,
          child: AroundUHorizontalScrollButton(
            isPrevious: false,
            tooltip: 'Next Photo',
            onPress: () => taps++,
          ),
        ),
      );
      final buttonContainer = find.descendant(
        of: find.byType(AroundUHorizontalScrollButton),
        matching: find.byType(Container),
      );

      // Mobile screen: no visible button at all.
      _useLayout(
        tester,
        platform: TargetPlatform.android,
        logicalSize: const Size(390, 844),
      );
      await tester.pumpWidget(harness());
      await tester.pump();
      expect(buttonContainer, findsNothing);
      expect(find.byIcon(FLucideIcons.chevronRight), findsNothing);
      expect(find.byTooltip('Next Photo'), findsNothing);

      // Desktop: one minimal small button, and tapping it works.
      _useLayout(
        tester,
        platform: TargetPlatform.windows,
        logicalSize: const Size(1280, 800),
      );
      await tester.pumpWidget(harness());
      await tester.pump();
      expect(buttonContainer, findsOneWidget);
      expect(tester.getSize(buttonContainer), const Size(30, 30));
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: find.byType(AroundUHorizontalScrollButton),
                matching: find.byType(Icon),
              ),
            )
            .size,
        15,
      );
      await tester.tap(find.byType(AroundUHorizontalScrollButton));
      expect(taps, 1);
    },
  );

  testWidgets(
    'full-screen photo viewer: no scroll buttons on mobile screen, minimal '
    'next/previous buttons on desktop',
    (tester) async {
      Widget viewer() => const MaterialApp(
        home: FullScreenPhotoViewer(images: ['', ''], initialIndex: 0),
      );

      _useLayout(
        tester,
        platform: TargetPlatform.android,
        logicalSize: const Size(390, 844),
      );
      await tester.pumpWidget(viewer());
      await tester.pump();
      expect(find.byType(AroundUHorizontalScrollButton), findsNothing);
      expect(find.byTooltip('Next Photo'), findsNothing);

      _useLayout(
        tester,
        platform: TargetPlatform.windows,
        logicalSize: const Size(1280, 800),
      );
      await tester.pumpWidget(viewer());
      await tester.pump();
      // First photo: only the next button.
      expect(find.byType(AroundUHorizontalScrollButton), findsOneWidget);
      expect(find.byTooltip('Next Photo'), findsOneWidget);
      expect(find.byTooltip('Previous Photo'), findsNothing);

      await tester.tap(find.byType(AroundUHorizontalScrollButton));
      // Let the 250ms page animation run to completion over several frames.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      // Last photo: only the previous button.
      expect(find.byType(AroundUHorizontalScrollButton), findsOneWidget);
      expect(find.byTooltip('Previous Photo'), findsOneWidget);
      expect(find.byTooltip('Next Photo'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('profile reel: no horizontal scroll buttons on a mobile screen, '
      'minimal next button on desktop', (tester) async {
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
    // Two slides: profile picture + one post.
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

    Widget reel() => ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(
          _FakeAuthRepository(currentUser, client: client),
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
      child: MaterialApp(home: ProfileReelPage(nearbyUser: target)),
    );

    _useLayout(
      tester,
      platform: TargetPlatform.android,
      logicalSize: const Size(390, 844),
    );
    await tester.pumpWidget(reel());
    await tester.pump();
    expect(find.byType(AroundUHorizontalScrollButton), findsNothing);
    expect(find.byTooltip('Next Photo'), findsNothing);

    _useLayout(
      tester,
      platform: TargetPlatform.windows,
      logicalSize: const Size(1280, 800),
    );
    await tester.pumpWidget(reel());
    await tester.pump();
    expect(find.byType(AroundUHorizontalScrollButton), findsOneWidget);
    expect(find.byTooltip('Next Photo'), findsOneWidget);
    expect(find.byTooltip('Previous Photo'), findsNothing);
  });
}
