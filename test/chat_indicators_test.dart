import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/chat/data/models/proximity_room_model.dart';
import 'package:aroundu/features/chat/presentation/controllers/proximity_rooms_controller.dart';
import 'package:aroundu/features/chat/presentation/screens/chat_rooms_screen.dart';
import 'package:aroundu/features/connections/data/models/interaction_model.dart';
import 'package:aroundu/features/connections/data/models/message_request_model.dart';
import 'package:aroundu/features/connections/data/repositories/interaction_repository.dart';
import 'package:aroundu/features/connections/presentation/controllers/chat_indicators_provider.dart';
import 'package:aroundu/features/connections/presentation/controllers/main_nav_controller.dart';
import 'package:aroundu/features/connections/presentation/screens/inbox_screen.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
import 'package:aroundu/features/discovery/presentation/controllers/user_providers.dart';
import 'package:aroundu/features/safety/data/repositories/block_service.dart';

class _FakeAuthRepository implements AuthRepository {
  final User _user;
  _FakeAuthRepository(this._user);

  @override
  User? get currentUser => _user;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  final selfUser = User(
    id: 'u-self',
    appMetadata: const {'provider': 'email'},
    userMetadata: const {'profile_completed': true},
    aud: 'authenticated',
    createdAt: '2026-01-01T00:00:00Z',
  );

  final peerUser = UserModel(
    uid: 'u-peer',
    name: 'Meera',
    bio: 'Nearby',
    profilePictures: const [],
    isGhostMode: false,
    lastActive: DateTime(2026, 1, 1),
    isProfileCompleted: true,
  );

  test('chat indicator helpers count unread primary, incoming requests, and unseen non-self rooms', () {
    final matches = [
      MatchModel(
        id: 'm-unread',
        user1Id: 'u-peer',
        user2Id: 'u-self',
        userIds: const ['u-peer', 'u-self'],
        timestamp: DateTime(2026, 1, 1),
        lastMessage: LastMessagePreview(
          text: 'Hey!',
          senderId: 'u-peer',
          timestamp: DateTime(2026, 1, 1, 10),
          isRead: false,
        ),
      ),
      MatchModel(
        id: 'm-read',
        user1Id: 'u-peer',
        user2Id: 'u-self',
        userIds: const ['u-peer', 'u-self'],
        timestamp: DateTime(2026, 1, 1),
        lastMessage: LastMessagePreview(
          text: 'Seen',
          senderId: 'u-peer',
          timestamp: DateTime(2026, 1, 1, 11),
          isRead: true,
        ),
      ),
    ];

    final requests = [
      MessageRequestModel(
        id: 'req-in',
        senderId: 'u-peer',
        receiverId: 'u-self',
        introMessage: 'Hi there',
        timestamp: DateTime(2026, 1, 1),
      ),
      MessageRequestModel(
        id: 'req-out',
        senderId: 'u-self',
        receiverId: 'u-other',
        introMessage: 'Sent by me',
        timestamp: DateTime(2026, 1, 1),
      ),
    ];

    final rooms = [
      ProximityRoomModel(
        id: 'room-self',
        name: 'My Room',
        creatorId: 'u-self',
        location: const {'latitude': 12.97, 'longitude': 77.59},
        radiusInMeters: 100,
        createdAt: DateTime(2026, 1, 1),
      ),
      ProximityRoomModel(
        id: 'room-seen',
        name: 'Old Room',
        creatorId: 'u-peer',
        location: const {'latitude': 12.97, 'longitude': 77.59},
        radiusInMeters: 100,
        createdAt: DateTime(2026, 1, 1),
      ),
      ProximityRoomModel(
        id: 'room-new',
        name: 'Coffee Club',
        creatorId: 'u-peer',
        location: const {'latitude': 12.97, 'longitude': 77.59},
        radiusInMeters: 100,
        createdAt: DateTime(2026, 1, 1),
      ),
    ];

    expect(countUnreadPrimaryChats(matches, 'u-self'), 1);
    expect(countIncomingRequests(requests, 'u-self'), 1);
    expect(
      countUnseenRooms(
        rooms,
        currentUserId: 'u-self',
        seenRoomIds: const {'room-seen'},
      ),
      1,
    );
  });

  test('SeenRoomsNotifier persists seen room IDs across SharedPreferences reloads', () async {
    final c1 = ProviderContainer();
    addTearDown(c1.dispose);

    await c1.read(seenRoomsProvider('u-self').notifier).markRoomsSeen(['r-1', 'r-2']);
    expect(c1.read(seenRoomsProvider('u-self')), containsAll(['r-1', 'r-2']));

    final c2 = ProviderContainer();
    addTearDown(c2.dispose);
    c2.read(seenRoomsProvider('u-self'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(c2.read(seenRoomsProvider('u-self')), containsAll(['r-1', 'r-2']));
  });

  testWidgets(
    'InboxScreen shows red indicators over Primary and Requests only (rooms moved to Group Chats)',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final unreadMatch = MatchModel(
        id: 'm-1',
        user1Id: 'u-peer',
        user2Id: 'u-self',
        userIds: const ['u-peer', 'u-self'],
        timestamp: DateTime(2026, 1, 1),
        lastMessage: LastMessagePreview(
          text: 'Hey!',
          senderId: 'u-peer',
          timestamp: DateTime(2026, 1, 1, 12),
          isRead: false,
        ),
      );
      final incomingReq = MessageRequestModel(
        id: 'req-1',
        senderId: 'u-peer',
        receiverId: 'u-self',
        introMessage: 'Nice to meet you!',
        timestamp: DateTime(2026, 1, 1),
      );
      final newRoom = ProximityRoomModel(
        id: 'room-new',
        name: 'Roastery Lounge',
        creatorId: 'u-peer',
        location: const {'latitude': 12.97, 'longitude': 77.59},
        radiusInMeters: 150,
        createdAt: DateTime(2026, 1, 1),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepository(selfUser)),
            matchesStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value([unreadMatch])),
            connectionRequestsStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value([incomingReq])),
            blockedUsersStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value(const <String>[])),
            proximityRoomsProvider
                .overrideWith((ref) => Stream.value([newRoom])),
            userProfileProvider('u-peer').overrideWith((ref) async => peerUser),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const InboxScreen(selectedTabOverride: 0),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Chats section has only Primary and Requests segments.
      expect(find.byKey(const ValueKey('chats_indicator_primary')), findsOneWidget);
      expect(find.byKey(const ValueKey('chats_indicator_requests')), findsOneWidget);
      expect(find.byKey(const ValueKey('chats_indicator_rooms')), findsNothing);
      expect(find.textContaining('Rooms ('), findsNothing);

      // Switching to Requests reveals Received red dot too.
      await tester.tap(find.text('Requests (1)'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('requests_indicator_received')), findsOneWidget);
    },
  );

  testWidgets(
    'Group Chats screen lists nearby rooms, flags unseen ones, and marks them seen',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final newRoom = ProximityRoomModel(
        id: 'room-new',
        name: 'Roastery Lounge',
        creatorId: 'u-peer',
        location: const {'latitude': 12.97, 'longitude': 77.59},
        radiusInMeters: 150,
        createdAt: DateTime(2026, 1, 1),
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepository(selfUser)),
            blockedUsersStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value(const <String>[])),
            proximityRoomsProvider
                .overrideWith((ref) => Stream.value([newRoom])),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context, listen: false);
              return MaterialApp(
                theme: AppTheme.darkTheme,
                home: const ChatRoomsScreen(),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Group Chats'), findsWidgets);
      expect(find.text('Roastery Lounge'), findsOneWidget);
      expect(find.text('NEW'), findsOneWidget);
      expect(find.byTooltip('Create Chat Room'), findsOneWidget);

      // Opening the Group Chats tab clears the unseen badge by marking rooms seen.
      container.read(mainNavTabProvider.notifier).setTab(2);
      await tester.pumpAndSettle();
      expect(
        container.read(seenRoomsProvider('u-self')),
        contains('room-new'),
      );
      expect(find.text('NEW'), findsOneWidget);
    },
  );

  testWidgets(
    'InboxScreen omits red indicators when messages are read, rooms belong to self, and requests are only outgoing',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final readMatch = MatchModel(
        id: 'm-1',
        user1Id: 'u-peer',
        user2Id: 'u-self',
        userIds: const ['u-peer', 'u-self'],
        timestamp: DateTime(2026, 1, 1),
        lastMessage: LastMessagePreview(
          text: 'All caught up',
          senderId: 'u-peer',
          timestamp: DateTime(2026, 1, 1, 12),
          isRead: true,
        ),
      );
      final outgoingReq = MessageRequestModel(
        id: 'req-out',
        senderId: 'u-self',
        receiverId: 'u-peer',
        introMessage: 'Sent by me',
        timestamp: DateTime(2026, 1, 1),
      );
      final ownRoom = ProximityRoomModel(
        id: 'room-own',
        name: 'My Study Table',
        creatorId: 'u-self',
        location: const {'latitude': 12.97, 'longitude': 77.59},
        radiusInMeters: 100,
        createdAt: DateTime(2026, 1, 1),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepository(selfUser)),
            matchesStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value([readMatch])),
            connectionRequestsStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value([outgoingReq])),
            blockedUsersStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value(const <String>[])),
            proximityRoomsProvider
                .overrideWith((ref) => Stream.value([ownRoom])),
            userProfileProvider('u-peer').overrideWith((ref) async => peerUser),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const InboxScreen(selectedTabOverride: 0),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('chats_indicator_primary')), findsNothing);
      expect(find.byKey(const ValueKey('chats_indicator_requests')), findsNothing);
    },
  );
}
