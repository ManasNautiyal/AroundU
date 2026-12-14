import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/chat/data/models/proximity_room_model.dart';
import 'package:aroundu/features/chat/presentation/controllers/proximity_rooms_controller.dart';
import 'package:aroundu/features/connections/data/models/interaction_model.dart';
import 'package:aroundu/features/connections/data/models/message_request_model.dart';
import 'package:aroundu/features/connections/data/repositories/interaction_repository.dart';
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
  final selfUser = User(
    id: 'u-self',
    appMetadata: const {'provider': 'email'},
    userMetadata: const {'profile_completed': true},
    aud: 'authenticated',
    createdAt: '2026-01-01T00:00:00Z',
  );

  final peerA = UserModel(
    uid: 'u-peer-a',
    name: 'Aarav',
    bio: 'Mutual like only',
    profilePictures: const [],
    isGhostMode: false,
    lastActive: DateTime(2026, 1, 1),
    isProfileCompleted: true,
  );

  final peerB = UserModel(
    uid: 'u-peer-b',
    name: 'Meera',
    bio: 'Sent a message',
    profilePictures: const [],
    isGhostMode: false,
    lastActive: DateTime(2026, 1, 1),
    isProfileCompleted: true,
  );

  Widget buildInboxApp({
    required Stream<List<MatchModel>> matchesStream,
    int? selectedTabOverride = 0,
    bool legacyHasStarted = false,
  }) {
    return ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(_FakeAuthRepository(selfUser)),
        matchesStreamProvider(currentUserId: 'u-self')
            .overrideWith((ref) => matchesStream),
        connectionRequestsStreamProvider(currentUserId: 'u-self')
            .overrideWith((ref) => Stream.value(const <MessageRequestModel>[])),
        blockedUsersStreamProvider(currentUserId: 'u-self')
            .overrideWith((ref) => Stream.value(const <String>[])),
        proximityRoomsProvider
            .overrideWith((ref) => Stream.value(const <ProximityRoomModel>[])),
        userProfileProvider('u-peer-a')
            .overrideWith((ref) async => peerA),
        userProfileProvider('u-peer-b')
            .overrideWith((ref) async => peerB),
        chatHasStartedStreamProvider('m-mutual-only')
            .overrideWith((ref) => Stream.value(legacyHasStarted)),
      ],
      child: MaterialApp(
        home: InboxScreen(selectedTabOverride: selectedTabOverride),
      ),
    );
  }

  testWidgets(
    'Mutual like without any messages is hidden from Chats inbox (no Start chatting tile)',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final mutualOnlyMatch = MatchModel(
        id: 'm-mutual-only',
        user1Id: 'u-peer-a',
        user2Id: 'u-self',
        userIds: const ['u-peer-a', 'u-self'],
        timestamp: DateTime(2026, 1, 1),
        lastMessage: null,
      );

      await tester.pumpWidget(
        buildInboxApp(matchesStream: Stream.value([mutualOnlyMatch])),
      );
      await tester.pumpAndSettle();

      expect(find.text('Primary (0)'), findsOneWidget);
      expect(find.text('No Primary Chats'), findsOneWidget);
      expect(find.text('Aarav'), findsNothing);
      expect(find.text('Start chatting...'), findsNothing);
      expect(find.byType(MatchTile), findsNothing);
    },
  );

  testWidgets(
    'Conversation appears in Chats inbox only after a message is sent',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = StreamController<List<MatchModel>>();
      addTearDown(controller.close);

      final unmessagedMatch = MatchModel(
        id: 'm-mutual-only',
        user1Id: 'u-peer-a',
        user2Id: 'u-self',
        userIds: const ['u-peer-a', 'u-self'],
        timestamp: DateTime(2026, 1, 1),
        lastMessage: null,
      );
      final messagedMatch = MatchModel(
        id: 'm-started',
        user1Id: 'u-peer-b',
        user2Id: 'u-self',
        userIds: const ['u-peer-b', 'u-self'],
        timestamp: DateTime(2026, 1, 1),
        lastMessage: LastMessagePreview(
          text: 'Hey there!',
          senderId: 'u-peer-b',
          timestamp: DateTime(2026, 1, 1, 12, 30),
          isRead: false,
        ),
      );

      await tester.pumpWidget(
        buildInboxApp(matchesStream: controller.stream),
      );

      // Initially: mutual-like match has no messages, only Meera's started chat appears.
      controller.add([unmessagedMatch, messagedMatch]);
      await tester.pumpAndSettle();

      expect(find.text('Primary (1)'), findsOneWidget);
      expect(find.text('Meera'), findsOneWidget);
      expect(find.text('Hey there!'), findsOneWidget);
      expect(find.text('Aarav'), findsNothing);
      expect(find.text('Start chatting...'), findsNothing);

      // Once a message is sent in Aarav's match, Aarav appears in the inbox.
      final startedAaravMatch = MatchModel(
        id: 'm-mutual-only',
        user1Id: 'u-peer-a',
        user2Id: 'u-self',
        userIds: const ['u-peer-a', 'u-self'],
        timestamp: DateTime(2026, 1, 1),
        lastMessage: LastMessagePreview(
          text: 'Hi Aarav!',
          senderId: 'u-self',
          timestamp: DateTime(2026, 1, 1, 12, 35),
          isRead: false,
        ),
      );
      controller.add([startedAaravMatch, messagedMatch]);
      await tester.pumpAndSettle();

      expect(find.text('Primary (2)'), findsOneWidget);
      expect(find.text('Aarav'), findsOneWidget);
      expect(find.text('You: Hi Aarav!'), findsOneWidget);
      expect(find.text('Meera'), findsOneWidget);
    },
  );

  testWidgets(
    'Default Messages TabBar view also hides unmessaged mutual matches',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final unmessagedMatch = MatchModel(
        id: 'm-mutual-only',
        user1Id: 'u-peer-a',
        user2Id: 'u-self',
        userIds: const ['u-peer-a', 'u-self'],
        timestamp: DateTime(2026, 1, 1),
        lastMessage: null,
      );

      await tester.pumpWidget(
        buildInboxApp(
          matchesStream: Stream.value([unmessagedMatch]),
          selectedTabOverride: null,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Messages (0)'), findsOneWidget);
      expect(find.text('No Chats Yet'), findsOneWidget);
      expect(find.text('Aarav'), findsNothing);
      expect(find.text('Start chatting...'), findsNothing);
    },
  );
}
