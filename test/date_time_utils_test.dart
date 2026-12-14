import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/core/utils/date_time_utils.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/chat/data/models/message_model.dart';
import 'package:aroundu/features/chat/data/models/proximity_room_model.dart';
import 'package:aroundu/features/chat/data/repositories/chat_repository.dart';
import 'package:aroundu/features/chat/presentation/screens/chat_screen.dart';
import 'package:aroundu/features/connections/data/models/interaction_model.dart';
import 'package:aroundu/features/connections/data/models/message_request_model.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
import 'package:aroundu/features/discovery/presentation/controllers/user_providers.dart';
import 'package:aroundu/features/safety/data/models/block_model.dart';

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository(this._user, {required super.client});

  final User _user;

  @override
  User? get currentUser => _user;
}

class _FakeChatRepository extends ChatRepository {
  _FakeChatRepository({required super.client});

  @override
  Future<void> markMessagesAsRead({
    required String matchId,
    required String currentUserId,
  }) async {}

  @override
  Future<void> setTypingStatus({
    required String matchId,
    required String userId,
    required bool isTyping,
  }) async {}
}

SupabaseClient _createStubClient() => SupabaseClient(
      'https://example.supabase.co',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

void main() {
  group('date_time_utils timezone conversion', () {
    test('parseLocalDateTime converts UTC server ISO strings to local time', () {
      const utcIsoPlus = '2026-11-27T19:18:15+00:00';
      const utcIsoZulu = '2026-11-27T19:18:15Z';
      final expectedLocal = DateTime.utc(2026, 11, 27, 19, 18, 15).toLocal();

      final parsedPlus = parseLocalDateTime(utcIsoPlus);
      final parsedZulu = parseLocalDateTime(utcIsoZulu);
      final parsedEpoch = parseLocalDateTime(
        DateTime.utc(2026, 11, 27, 19, 18, 15).millisecondsSinceEpoch,
      );

      expect(parsedPlus.isUtc, isFalse);
      expect(parsedPlus, equals(expectedLocal));
      expect(parsedZulu.isUtc, isFalse);
      expect(parsedZulu, equals(expectedLocal));
      expect(parsedEpoch.isUtc, isFalse);
      expect(parsedEpoch, equals(expectedLocal));
      expect(nowUtcIsoString(), endsWith('Z'));
    });

    test('formatLocalTime and formatLocalDateLabel format UTC inputs in local timezone', () {
      // 19:18 UTC on Nov 27 == 12:48 AM IST on Nov 28.
      final utcInstant = DateTime.utc(2026, 11, 27, 19, 18);
      final expectedLocal = utcInstant.toLocal();
      final expectedTimeLabel = DateFormat('h:mm a').format(expectedLocal);

      expect(formatLocalTime(utcInstant), equals(expectedTimeLabel));
      expect(formatLocalDateLabel(utcInstant, now: utcInstant), equals('Today'));

      final prevLocalDayUtc = DateTime(
        expectedLocal.year,
        expectedLocal.month,
        expectedLocal.day - 1,
        12,
      ).toUtc();
      expect(
        formatLocalDateLabel(prevLocalDayUtc, now: utcInstant),
        equals('Yesterday'),
      );
      expect(isDifferentLocalDay(prevLocalDayUtc, utcInstant), isTrue);
      expect(isDifferentLocalDay(utcInstant, expectedLocal), isFalse);
    });
  });

  group('Model UTC->local timestamp parsing & UTC ISO serialization', () {
    test('all timestamped models parse UTC strings as local DateTime and serialize UTC ISO', () {
      const utcIso = '2026-11-27T19:18:15.000Z';
      final expectedLocal = DateTime.utc(2026, 11, 27, 19, 18, 15).toLocal();

      final message = MessageModel.fromMap({
        'sender_id': 'u1',
        'text': 'hello',
        'created_at': utcIso,
      }, 'm1');
      expect(message.timestamp.isUtc, isFalse);
      expect(message.timestamp, equals(expectedLocal));
      expect(message.toMap()['created_at'], equals(utcIso));

      final preview = LastMessagePreview.fromMap({
        'text': 'hello',
        'sender_id': 'u1',
        'created_at': utcIso,
        'is_read': false,
      });
      expect(preview.timestamp.isUtc, isFalse);
      expect(preview.timestamp, equals(expectedLocal));
      expect(preview.toMap()['created_at'], equals(utcIso));

      final match = MatchModel.fromMap({
        'user1_id': 'u1',
        'user2_id': 'u2',
        'created_at': utcIso,
      }, 'match-1');
      expect(match.timestamp.isUtc, isFalse);
      expect(match.timestamp, equals(expectedLocal));
      expect(match.toMap()['created_at'], equals(utcIso));

      final interaction = InteractionModel.fromMap({
        'sender_id': 'u1',
        'receiver_id': 'u2',
        'created_at': utcIso,
      }, 'like-1');
      expect(interaction.timestamp.isUtc, isFalse);
      expect(interaction.timestamp, equals(expectedLocal));
      expect(interaction.toMap()['created_at'], equals(utcIso));

      final req = MessageRequestModel.fromMap({
        'sender_id': 'u1',
        'receiver_id': 'u2',
        'intro_message': 'hello',
        'created_at': utcIso,
      }, 'req-1');
      expect(req.timestamp.isUtc, isFalse);
      expect(req.timestamp, equals(expectedLocal));
      expect(req.toMap()['created_at'], equals(utcIso));

      final room = ProximityRoomModel.fromMap({
        'title': 'Zone',
        'creator_id': 'u1',
        'created_at': utcIso,
      }, 'room-1');
      expect(room.createdAt.isUtc, isFalse);
      expect(room.createdAt, equals(expectedLocal));
      expect(room.toMap()['created_at'], equals(utcIso));

      final user = UserModel.fromMap({
        'name': 'Riya',
        'last_active': utcIso,
      }, 'u1');
      expect(user.lastActive.isUtc, isFalse);
      expect(user.lastActive, equals(expectedLocal));
      expect(user.toMap()['last_active'], equals(utcIso));

      final block = BlockModel.fromMap({
        'blocker_id': 'u1',
        'blocked_id': 'u2',
        'created_at': utcIso,
      }, 'block-1');
      expect(block.timestamp.isUtc, isFalse);
      expect(block.timestamp, equals(expectedLocal));
      expect(block.toMap()['created_at'], equals(utcIso));
    });
  });

  group('ChatScreen message timestamp rendering', () {
    testWidgets('displays message timestamp converted to local timezone', (tester) async {
      final stubClient = _createStubClient();
      final authRepo = _FakeAuthRepository(
        User(
          id: 'u-self',
          appMetadata: const {'provider': 'email'},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        ),
        client: stubClient,
      );
      final chatRepo = _FakeChatRepository(client: stubClient);
      final targetUser = UserModel(
        uid: 'u-peer',
        name: 'Aarav',
        age: 24,
        bio: 'Nearby',
        gender: 'Male',
        interests: const ['Coffee'],
        profilePictures: const [],
        profilePicture: '',
        isGhostMode: true,
        lastActive: DateTime(2026, 11, 28),
        isProfileCompleted: true,
      );

      // Simulate UTC server timestamp (19:18 UTC -> 12:48 AM IST).
      final utcMsgTime = DateTime.utc(2026, 11, 27, 19, 18);
      final expectedTimeText = DateFormat('h:mm a').format(utcMsgTime.toLocal());
      final message = MessageModel(
        id: 'msg-1',
        senderId: 'u-self',
        text: 'hello',
        timestamp: utcMsgTime,
        isRead: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(authRepo),
            chatRepositoryProvider.overrideWithValue(chatRepo),
            userProfileProvider('u-peer').overrideWith((_) async => targetUser),
            messagesStreamProvider(matchId: 'match-1')
                .overrideWith((_) => Stream.value([message])),
            typingStatusStreamProvider(matchId: 'match-1')
                .overrideWith((_) => Stream.value(const <String, bool>{})),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: ChatScreen(
              matchId: 'match-1',
              targetUser: targetUser,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('hello'), findsOneWidget);
      expect(find.text(expectedTimeText), findsOneWidget);
      if (utcMsgTime.toLocal().timeZoneOffset != Duration.zero) {
        expect(find.text('7:18 PM'), findsNothing);
      }
    });
  });
}
