import 'dart:async';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/chat/data/models/proximity_room_model.dart';
import 'package:aroundu/features/chat/presentation/controllers/proximity_rooms_controller.dart';
import 'package:aroundu/features/connections/data/repositories/interaction_repository.dart';
import 'package:aroundu/features/connections/presentation/screens/main_layout.dart';
import 'package:aroundu/features/connections/presentation/widgets/connection_intro_sheet.dart';
import 'package:aroundu/features/connections/presentation/widgets/match_overlay.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
import 'package:aroundu/features/discovery/data/repositories/discovery_repository.dart';
import 'package:aroundu/features/discovery/presentation/controllers/discovery_providers.dart';
import 'package:aroundu/features/discovery/presentation/screens/radar_screen.dart';
import 'package:aroundu/features/discovery/presentation/widgets/profile_detail_sheet.dart';
import 'package:aroundu/features/discovery/presentation/widgets/profile_reel_page.dart';
import 'package:aroundu/features/safety/presentation/widgets/user_moderation_dialogs.dart';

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

  String? lastIntroMessage;
  bool shouldFail = false;

  @override
  Future<void> sendConnectionRequest({
    required String currentUserId,
    required String targetUserId,
    required String introMessage,
  }) async {
    if (shouldFail) {
      throw Exception('You already have a pending request with this user.');
    }
    lastIntroMessage = introMessage;
  }
}

class _AlwaysGhostController extends GhostModeController {
  @override
  bool build() => true;

  @override
  Future<void> setGhostMode(bool enabled) async {
    state = enabled;
  }
}

SupabaseClient _createStubClient() => SupabaseClient(
  'https://example.supabase.co',
  'test-anon-key',
  authOptions: const AuthClientOptions(autoRefreshToken: false),
);

User _createTestUser([String uid = 'u-self']) => User(
  id: uid,
  appMetadata: const {'provider': 'email'},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-01-01T00:00:00Z',
);

UserModel _createUserModel({
  String uid = 'u-target',
  String name = 'Maya',
  List<String> interests = const ['Coffee'],
}) => UserModel(
  uid: uid,
  name: name,
  age: 24,
  bio: 'Checking out local cafes',
  gender: 'Female',
  interests: interests,
  profilePictures: const [],
  profilePicture: '',
  isGhostMode: false,
  lastActive: DateTime(2026, 1, 1),
  isProfileCompleted: true,
);

void main() {
  testWidgets(
    'showConnectionIntroSheet validates inline, surfaces RPC errors inline, and sends intro cleanly',
    (tester) async {
      final client = _createStubClient();
      final interactionRepo = _FakeInteractionRepository(client: client)
        ..shouldFail = true;
      final target = _createUserModel(name: 'Maya');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            interactionRepositoryProvider.overrideWithValue(interactionRepo),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () {
                      unawaited(
                        showConnectionIntroSheet(
                          context,
                          ref,
                          currentUserId: 'u-self',
                          targetUser: target,
                        ),
                      );
                    },
                    child: const Text('Open Intro'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Intro'));
      await tester.pumpAndSettle();

      expect(find.text('Text Maya'), findsOneWidget);

      // Empty submit validates inline inside the sheet without dismissing it.
      await tester.tap(find.text('Send Request'));
      await tester.pump();
      expect(
        find.text('Please type a short intro message first.'),
        findsOneWidget,
      );
      expect(find.text('Text Maya'), findsOneWidget);

      // Server error is shown inline inside the sheet without losing the text.
      await tester.enterText(find.byType(TextField), 'Hey, grab a coffee?');
      await tester.tap(find.text('Send Request'));
      await tester.pumpAndSettle();
      expect(
        find.text('You already have a pending request with this user.'),
        findsOneWidget,
      );
      expect(find.text('Text Maya'), findsOneWidget);

      // Successful send dismisses the sheet and shows confirmation snackbar.
      interactionRepo.shouldFail = false;
      await tester.tap(find.text('Send Request'));
      await tester.pumpAndSettle();

      expect(interactionRepo.lastIntroMessage, 'Hey, grab a coffee?');
      expect(find.text('Text Maya'), findsNothing);
      expect(find.text('Chat request sent to Maya!'), findsOneWidget);

      // Advance past deferred controller disposal timer cleanly.
      await tester.pump(const Duration(milliseconds: 350));
    },
  );

  testWidgets(
    'showReportUserDialog requires a reason before enabling Submit Report',
    (tester) async {
      bool? dialogResult;
      final target = _createUserModel(name: 'Jordan');

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () async {
                      dialogResult = await showReportUserDialog(
                        context,
                        ref,
                        currentUserId: 'u-self',
                        targetUserId: target.uid,
                        targetName: target.name,
                        reportSource: 'widget_test',
                      );
                    },
                    child: const Text('Report'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Report'));
      await tester.pumpAndSettle();

      expect(find.text('Report Jordan'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);

      final submitBtn = tester.widget<FButton>(
        find.widgetWithText(FButton, 'Submit Report'),
      );
      expect(submitBtn.onPress, isNull);

      await tester.tap(find.text(kStandardReportReasons.first));
      await tester.pump();

      final enabledBtn = tester.widget<FButton>(
        find.widgetWithText(FButton, 'Submit Report'),
      );
      expect(enabledBtn.onPress, isNotNull);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 350));

      expect(dialogResult, isFalse);
    },
  );

  testWidgets('MatchOverlay close button pops dialog and calls onKeepLooking', (
    tester,
  ) async {
    var keepLookingCalls = 0;
    final matched = _createUserModel(name: 'Sam');

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () {
                    MatchOverlay.show(
                      context: context,
                      matchedUser: matched,
                      onSendMessage: () {},
                      onKeepLooking: () => keepLookingCalls++,
                    );
                  },
                  child: const Text('Show Match'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Show Match'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Dismiss'), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();

    expect(keepLookingCalls, 1);
    expect(find.byTooltip('Dismiss'), findsNothing);
  });

  testWidgets(
    'ProfileReelPage deck header name opens ProfileDetailSheet; interests live on a sideways panel',
    (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final client = _createStubClient();
      final target = NearbyUser(
        user: _createUserModel(
          name: 'Elena',
          interests: const [
            'Coffee',
            'Photography',
            'Design',
            'Hiking',
            'Vinyl',
            'Ramen',
          ],
        ),
        distanceInMeters: 145,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepository(_createTestUser(), client: client),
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
            theme: AppTheme.darkTheme,
            home: ProfileReelPage(nearbyUser: target),
          ),
        ),
      );
      await tester.pump();

      // Deck header shows the name; no distance/recency copy like the old reel.
      expect(find.textContaining('Elena'), findsWidgets);
      expect(find.textContaining('m away'), findsNothing);
      expect(find.textContaining('Active recently'), findsNothing);

      // Tapping the profile name opens the detail sheet.
      await tester.tap(find.textContaining('Elena').first);
      await tester.pumpAndSettle();

      expect(find.byType(ProfileDetailSheet), findsOneWidget);
      expect(find.byTooltip('Close'), findsOneWidget);

      // The sheet is the same vertical profile page as your own profile:
      // scroll down (no sideways panels) to reach the full interest list.
      await tester.scrollUntilVisible(
        find.text('Vinyl'),
        250,
        scrollable: find.byType(Scrollable).last,
        maxScrolls: 50,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Ramen'),
        250,
        scrollable: find.byType(Scrollable).last,
        maxScrolls: 50,
      );
      await tester.pumpAndSettle();

      expect(find.text('Vinyl'), findsOneWidget);
      expect(find.text('Ramen'), findsOneWidget);
    },
  );

  testWidgets(
    'RadarScreen surfaces minimal inline Undercover pill with Go Visible and switches tab via Browse Rooms on empty state',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final client = _createStubClient();
      final room = ProximityRoomModel(
        id: 'room-1',
        name: 'Cafe Lounge',
        creatorId: 'u-other',
        location: const {
          'type': 'Point',
          'coordinates': [77.59, 12.97],
        },
        radiusInMeters: 100,
        createdAt: DateTime(2026, 1, 1),
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepository(_createTestUser(), client: client),
            ),
            ghostModeControllerProvider.overrideWith(
              () => _AlwaysGhostController(),
            ),
            nearbyUsersProvider(
              currentUserId: 'u-self',
            ).overrideWithValue(const AsyncData<List<NearbyUser>>([])),
            proximityRoomsProvider.overrideWith((ref) => Stream.value([room])),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context, listen: false);
              return MaterialApp(
                theme: AppTheme.darkTheme,
                home: const RadarScreen(),
              );
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Undercover'), findsOneWidget);
      expect(find.text('Ghost Mode On · You\'re hidden'), findsNothing);
      expect(find.text('Go Visible'), findsOneWidget);
      expect(find.text('Browse Rooms (1)'), findsOneWidget);

      await tester.tap(find.text('Browse Rooms (1)'));
      await tester.pump();
      expect(container.read(mainNavTabProvider), 1);

      await tester.tap(find.text('Go Visible'));
      await tester.pump();
      expect(container.read(ghostModeControllerProvider), isFalse);
      expect(
        find.text('Undercover off. You are now visible nearby.'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'AppFeedback constrains floating SnackBar cleanly on wide viewports',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () =>
                      AppFeedback.showInfo(context, 'Centered desktop toast'),
                  child: const Text('Toast'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Toast'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Centered desktop toast'), findsOneWidget);
    },
  );
}
