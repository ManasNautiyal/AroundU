import 'dart:async';
import 'dart:convert';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/services/storage_service.dart';
import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/features/admin/data/repositories/admin_repository.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/chat/data/models/message_model.dart';
import 'package:aroundu/features/chat/data/models/proximity_room_model.dart';
import 'package:aroundu/features/chat/data/repositories/chat_repository.dart';
import 'package:aroundu/features/chat/presentation/controllers/proximity_rooms_controller.dart';
import 'package:aroundu/features/chat/presentation/screens/chat_screen.dart';
import 'package:aroundu/features/chat/presentation/widgets/chat_common_widgets.dart';
import 'package:aroundu/features/chat/presentation/widgets/message_reaction_bar.dart';
import 'package:aroundu/features/connections/data/models/interaction_model.dart';
import 'package:aroundu/features/connections/data/models/message_request_model.dart';
import 'package:aroundu/features/connections/data/repositories/interaction_repository.dart';
import 'package:aroundu/features/connections/presentation/controllers/chat_indicators_provider.dart';
import 'package:aroundu/features/connections/presentation/screens/inbox_screen.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
import 'package:aroundu/features/discovery/presentation/controllers/user_providers.dart';
import 'package:aroundu/features/safety/data/repositories/block_service.dart';

class _MockHttpClient extends http.BaseClient {
  final Future<http.Response> Function(http.BaseRequest request, String body)
      _handler;

  _MockHttpClient(this._handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bodyBytes = await request.finalize().toBytes();
    final resp = await _handler(request, utf8.decode(bodyBytes));
    return http.StreamedResponse(
      Stream.value(resp.bodyBytes),
      resp.statusCode,
      headers: resp.headers,
      request: request,
    );
  }
}

SupabaseClient _createClient(_MockHttpClient httpClient) => SupabaseClient(
      'https://example.supabase.co',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: httpClient,
    );

http.Response _jsonResponse(Object? body, {int statusCode = 200}) =>
    http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json'},
    );

class _FakeAuthRepository implements AuthRepository {
  final User _user;
  _FakeAuthRepository(this._user);

  @override
  User? get currentUser => _user;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingStorageService extends StorageService {
  final List<String> deletedMatchMediaIds = [];
  final List<String> deletedOnlyMatchMediaIds = [];
  final bool throwOnMatchMediaDelete;

  _RecordingStorageService({
    required super.client,
    this.throwOnMatchMediaDelete = false,
  });

  @override
  Future<void> deleteMatchR2Media(String matchId) async {
    deletedMatchMediaIds.add(matchId);
    if (throwOnMatchMediaDelete) {
      throw Exception('R2 unreachable');
    }
  }

  @override
  Future<void> deleteDeletedMatchR2Media(String matchId) async {
    deletedOnlyMatchMediaIds.add(matchId);
    if (throwOnMatchMediaDelete) {
      throw Exception('R2 unreachable');
    }
  }
}

class _RecordingInteractionRepository extends InteractionRepository {
  final List<String> deletedMatchIds = [];

  _RecordingInteractionRepository({
    required super.client,
    required super.storageService,
  });

  @override
  Future<void> deleteChat({required String matchId}) async {
    deletedMatchIds.add(matchId);
  }
}

class _FakeControllableChatRepository extends ChatRepository {
  final bool failFirstSend;
  final List<String> sentTexts = [];
  int _sendAttempt = 0;

  _FakeControllableChatRepository({
    required super.client,
    required super.storageService,
    this.failFirstSend = false,
  });

  @override
  Future<void> sendMessage({
    required String matchId,
    required String senderId,
    required String text,
    MessageType type = MessageType.text,
    String? mediaUrl,
    int? durationSeconds,
    ReplyToModel? replyTo,
    DateTime? ensureAfter,
  }) async {
    _sendAttempt++;
    if (failFirstSend && _sendAttempt == 1) {
      throw Exception('Network error');
    }
    sentTexts.add(text);
  }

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

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('One-sided delete chat & ban flag regression tests', () {
    test('InteractionRepository.deleteChat uses delete_chat_for_me without deleting active peer matches or R2 media', () async {
      final deletedPaths = <String>[];
      final rpcCalls = <String>[];
      final client = _createClient(_MockHttpClient((req, body) async {
        if (req.url.path.endsWith('/rest/v1/rpc/delete_chat_for_me')) {
          rpcCalls.add(body);
          return _jsonResponse({
            'action': 'hidden_for_self',
            'deleted_at': '2026-11-28T15:00:00Z',
            'purge_r2': false,
            'hard_deleted': false,
          });
        }
        if (req.method == 'DELETE' && req.url.path.endsWith('/rest/v1/matches')) {
          deletedPaths.add('${req.url.path}?${req.url.query}');
          return _jsonResponse([]);
        }
        return _jsonResponse([]);
      }));
      final storage = _RecordingStorageService(client: client);
      final repo = InteractionRepository(client: client, storageService: storage);

      await repo.deleteChat(matchId: 'match-123');

      expect(rpcCalls, hasLength(1));
      expect(jsonDecode(rpcCalls.first)['p_match_id'], equals('match-123'));
      expect(storage.deletedMatchMediaIds, isEmpty);
      expect(storage.deletedOnlyMatchMediaIds, isEmpty);
      expect(deletedPaths, isEmpty);
      expect(repo.lastDeletedAtForMatch('match-123'), isNotNull);
    });

    test('InteractionRepository.deleteChat purges deleted R2 media and invokes purge_deleted_chat_data when purge_r2 is true', () async {
      bool calledPurgeRpc = false;
      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.url.path.endsWith('/rest/v1/rpc/delete_chat_for_me')) {
          return _jsonResponse({
            'action': 'deleted_for_self',
            'deleted_at': '2026-11-28T15:00:00Z',
            'purge_r2': true,
            'hard_deleted': false,
          });
        }
        if (req.url.path.endsWith('/rest/v1/rpc/purge_deleted_chat_data')) {
          calledPurgeRpc = true;
          return _jsonResponse(null);
        }
        return _jsonResponse([]);
      }));
      final storage = _RecordingStorageService(
        client: client,
        throwOnMatchMediaDelete: true,
      );
      final repo = InteractionRepository(client: client, storageService: storage);

      await repo.deleteChat(matchId: 'match-456');

      expect(storage.deletedOnlyMatchMediaIds, equals(['match-456']));
      expect(calledPurgeRpc, isTrue);
    });

    test('InteractionRepository.deleteChat fallback does not delete active peer matches row when RPC is missing', () async {
      bool deletedMatchRow = false;
      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.url.path.endsWith('/rest/v1/rpc/delete_chat_for_me')) {
          return _jsonResponse({'code': 'PGRST202'}, statusCode: 404);
        }
        if (req.method == 'DELETE' && req.url.path.endsWith('/rest/v1/matches')) {
          deletedMatchRow = true;
          return _jsonResponse([]);
        }
        return _jsonResponse([]);
      }));
      final storage = _RecordingStorageService(client: client);
      final repo = InteractionRepository(client: client, storageService: storage);

      await repo.deleteChat(matchId: 'match-active');

      expect(deletedMatchRow, isFalse);
      expect(storage.deletedMatchMediaIds, isEmpty);
      expect(repo.lastDeletedAtForMatch('match-active'), isNotNull);
    });

    test('MatchModel tracks per-user deleted_at and reveals chat only for messages strictly after deletion', () {
      final msgBeforeDelete = LastMessagePreview(
        text: 'Old msg',
        senderId: 'u-2',
        timestamp: DateTime.utc(2026, 11, 28, 10, 0),
        isRead: false,
      );
      final deletedByUser1Only = MatchModel(
        id: 'm-1',
        user1Id: 'u-1',
        user2Id: 'u-2',
        userIds: const ['u-1', 'u-2'],
        timestamp: DateTime.utc(2026, 11, 28, 9, 0),
        lastMessage: msgBeforeDelete,
        user1DeletedAt: DateTime.utc(2026, 11, 28, 10, 5),
        user2DeletedAt: null,
      );

      // Deleted on u-1's side, still visible and unread on u-2's side!
      expect(deletedByUser1Only.isDeletedForUser('u-1'), isTrue);
      expect(deletedByUser1Only.isDeletedForUser('u-2'), isFalse);
      expect(countUnreadPrimaryChats([deletedByUser1Only], 'u-1'), equals(0));

      // When u-2 sends a new message after u-1 deleted, chat becomes visible again to u-1.
      final newMessageArrived = MatchModel(
        id: 'm-1',
        user1Id: 'u-1',
        user2Id: 'u-2',
        userIds: const ['u-1', 'u-2'],
        timestamp: DateTime.utc(2026, 11, 28, 9, 0),
        lastMessage: LastMessagePreview(
          text: 'Hey again!',
          senderId: 'u-2',
          timestamp: DateTime.utc(2026, 11, 28, 10, 6),
          isRead: false,
        ),
        user1DeletedAt: DateTime.utc(2026, 11, 28, 10, 5),
        user2DeletedAt: null,
      );

      expect(newMessageArrived.isDeletedForUser('u-1'), isFalse);
      expect(countUnreadPrimaryChats([newMessageArrived], 'u-1'), equals(1));
    });

    test('AdminRepository.setBanStatus fallback does not set is_deleted', () async {
      Map<String, dynamic>? updatedPayload;
      final client = _createClient(_MockHttpClient((req, body) async {
        if (req.url.path.endsWith('/functions/v1/admin-moderation')) {
          return _jsonResponse({'error': 'Not found'}, statusCode: 404);
        }
        if (req.method == 'PATCH' && req.url.path.endsWith('/rest/v1/users')) {
          updatedPayload = jsonDecode(body) as Map<String, dynamic>;
          return _jsonResponse([]);
        }
        return _jsonResponse([]);
      }));
      final repo = AdminRepository(client: client);

      await repo.setBanStatus('u-target', true);

      expect(updatedPayload, isNotNull);
      expect(updatedPayload!['is_banned'], isTrue);
      expect(updatedPayload!['is_ghost_mode'], isTrue);
      expect(updatedPayload!.containsKey('is_deleted'), isFalse);
    });

    testWidgets('MatchTile overflow menu confirms and deletes a Deleted User chat cleanly', (tester) async {
      final client = _createClient(_MockHttpClient((_, _) async => _jsonResponse([])));
      final storage = _RecordingStorageService(client: client);
      final interactionRepo = _RecordingInteractionRepository(
        client: client,
        storageService: storage,
      );
      final deletedPeer = UserModel(
        uid: 'u-del',
        name: 'Deleted User',
        bio: '',
        profilePictures: const [],
        isGhostMode: true,
        lastActive: DateTime(2026, 11, 28),
        isDeleted: true,
      );
      final match = MatchModel(
        id: 'match-del-1',
        user1Id: 'u-self',
        user2Id: 'u-del',
        userIds: const ['u-self', 'u-del'],
        timestamp: DateTime(2026, 11, 28),
        lastMessage: LastMessagePreview(
          text: 'last note',
          senderId: 'u-del',
          timestamp: DateTime(2026, 11, 28, 12, 48),
          isRead: true,
        ),
      );
      bool onDeletedCalled = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            interactionRepositoryProvider.overrideWithValue(interactionRepo),
            userProfileProvider('u-del').overrideWith((_) async => deletedPeer),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: MatchTile(
                connection: match,
                currentUserId: 'u-self',
                theme: AppTheme.darkTheme,
                onDeleted: () => onDeletedCalled = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Deleted User'), findsOneWidget);

      await tester.tap(find.byTooltip('Chat options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Chat'));
      await tester.pumpAndSettle();

      // Cancelling must leave the chat untouched
      expect(find.text('Delete Chat?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(interactionRepo.deletedMatchIds, isEmpty);
      expect(onDeletedCalled, isFalse);

      // Confirming deletes the chat and triggers onDeleted
      await tester.tap(find.byTooltip('Chat options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Chat'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(interactionRepo.deletedMatchIds, equals(['match-del-1']));
      expect(onDeletedCalled, isTrue);
    });

    testWidgets('ChatScreen overflow menu deletes a Deleted User chat and closes', (tester) async {
      final client = _createClient(_MockHttpClient((_, _) async => _jsonResponse([])));
      final storage = _RecordingStorageService(client: client);
      final interactionRepo = _RecordingInteractionRepository(
        client: client,
        storageService: storage,
      );
      final chatRepo = ChatRepository(client: client, storageService: storage);
      final authRepo = AuthRepository(client: client);
      final deletedPeer = UserModel(
        uid: 'u-del-2',
        name: 'Deleted User',
        bio: '',
        profilePictures: const [],
        isGhostMode: true,
        lastActive: DateTime(2026, 11, 28),
        isDeleted: true,
      );
      bool onClosedCalled = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(authRepo),
            chatRepositoryProvider.overrideWithValue(chatRepo),
            interactionRepositoryProvider.overrideWithValue(interactionRepo),
            messagesStreamProvider(matchId: 'match-del-2')
                .overrideWith((_) => Stream.value(const <MessageModel>[])),
            typingStatusStreamProvider(matchId: 'match-del-2')
                .overrideWith((_) => Stream.value(const <String, bool>{})),
            userProfileProvider('u-del-2').overrideWith((_) async => deletedPeer),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: ChatScreen(
              matchId: 'match-del-2',
              targetUser: deletedPeer,
              isEmbedded: true,
              onClose: () => onClosedCalled = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Deleted User'), findsOneWidget);

      await tester.tap(find.byIcon(FLucideIcons.ellipsisVertical));
      await tester.pumpAndSettle();
      expect(find.text('Delete Chat'), findsOneWidget);

      await tester.tap(find.text('Delete Chat'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(interactionRepo.deletedMatchIds, equals(['match-del-2']));
      expect(onClosedCalled, isTrue);
    });
  });

  group('Seamless chat UX & one-sided history filtering tests', () {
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
      bio: 'Coffee lover',
      profilePictures: const [],
      isGhostMode: true,
      lastActive: DateTime(2026, 11, 28),
      isProfileCompleted: true,
    );

    testWidgets('InboxScreen hides matches deleted by self while showing active peer chats and supports mobile search', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final hiddenMatch = MatchModel(
        id: 'm-hidden',
        user1Id: 'u-self',
        user2Id: 'u-hidden-peer',
        userIds: const ['u-self', 'u-hidden-peer'],
        timestamp: DateTime.utc(2026, 11, 28, 9),
        lastMessage: LastMessagePreview(
          text: 'Old deleted message',
          senderId: 'u-hidden-peer',
          timestamp: DateTime.utc(2026, 11, 28, 10),
          isRead: false,
        ),
        user1DeletedAt: DateTime.utc(2026, 11, 28, 11),
      );
      final visibleMatch = MatchModel(
        id: 'm-visible',
        user1Id: 'u-peer',
        user2Id: 'u-self',
        userIds: const ['u-peer', 'u-self'],
        timestamp: DateTime.utc(2026, 11, 28, 9),
        lastMessage: LastMessagePreview(
          text: 'Want to grab coffee?',
          senderId: 'u-self',
          timestamp: DateTime.utc(2026, 11, 28, 12),
          isRead: true,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepository(selfUser)),
            matchesStreamProvider(currentUserId: 'u-self')
                .overrideWith((_) => Stream.value([hiddenMatch, visibleMatch])),
            connectionRequestsStreamProvider(currentUserId: 'u-self')
                .overrideWith((_) => Stream.value(const <MessageRequestModel>[])),
            blockedUsersStreamProvider(currentUserId: 'u-self')
                .overrideWith((_) => Stream.value(const <String>[])),
            proximityRoomsProvider
                .overrideWith((_) => Stream.value(const <ProximityRoomModel>[])),
            userProfileProvider('u-peer').overrideWith((_) async => peerUser),
            userProfileProvider('u-hidden-peer').overrideWith(
              (_) async => peerUser.copyWith(uid: 'u-hidden-peer', name: 'HiddenPeer'),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const InboxScreen(selectedTabOverride: 0),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Primary (1)'), findsOneWidget);
      expect(find.text('Meera'), findsOneWidget);
      expect(find.text('You: Want to grab coffee?'), findsOneWidget);
      expect(find.text('HiddenPeer'), findsNothing);
      expect(find.byKey(const ValueKey('chats_indicator_primary')), findsNothing);

      // Mobile search toggle filters conversations
      await tester.tap(find.byTooltip('Search chats'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'xyz-not-found');
      await tester.pumpAndSettle();
      expect(find.text('No Matching Chats'), findsOneWidget);
    });

    testWidgets('ChatScreen filters messages before deletedAt, supports optimistic send retry & in-chat search', (tester) async {
      final client = _createClient(_MockHttpClient((_, _) async => _jsonResponse([])));
      final chatRepo = _FakeControllableChatRepository(
        client: client,
        storageService: _RecordingStorageService(client: client),
        failFirstSend: true,
      );
      final match = MatchModel(
        id: 'match-ux-1',
        user1Id: 'u-self',
        user2Id: 'u-peer',
        userIds: const ['u-self', 'u-peer'],
        timestamp: DateTime.utc(2026, 11, 28, 9),
        user1DeletedAt: DateTime.utc(2026, 11, 28, 11),
      );
      final oldMsg = MessageModel(
        id: 'msg-old',
        senderId: 'u-peer',
        text: 'Message before deletion',
        timestamp: DateTime.utc(2026, 11, 28, 10),
      );
      final newerMsg = MessageModel(
        id: 'msg-new',
        senderId: 'u-peer',
        text: 'Visible message after deletion',
        timestamp: DateTime.utc(2026, 11, 28, 12),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepository(selfUser)),
            chatRepositoryProvider.overrideWithValue(chatRepo),
            userProfileProvider('u-peer').overrideWith((_) async => peerUser),
            matchesStreamProvider(currentUserId: 'u-self')
                .overrideWith((_) => Stream.value([match])),
            messagesStreamProvider(matchId: 'match-ux-1')
                .overrideWith((_) => Stream.value([newerMsg, oldMsg])),
            typingStatusStreamProvider(matchId: 'match-ux-1')
                .overrideWith((_) => Stream.value(const {'u-peer': true})),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: ChatScreen(
              matchId: 'match-ux-1',
              targetUser: peerUser,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Old message prior to u-self's deletion watermark must remain hidden
      expect(find.text('Message before deletion'), findsNothing);
      expect(find.text('Visible message after deletion'), findsOneWidget);
      // Typing indicator shows both header and typing bubble, with no Active now presence status
      expect(find.text('typing...'), findsOneWidget);
      expect(find.text('Active now'), findsNothing);
      expect(find.byType(ChatTypingBubble), findsOneWidget);

      // Sending when first send fails keeps optimistic bubble with retry CTA
      await tester.enterText(
        find.widgetWithText(TextField, 'Type a message...'),
        'Ping!',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Ping!'), findsOneWidget);
      expect(find.text('Not sent · Tap to retry'), findsOneWidget);

      // Tapping retry succeeds cleanly
      await tester.tap(find.text('Not sent · Tap to retry'));
      await tester.pump();
      expect(chatRepo.sentTexts, equals(['Ping!']));
      expect(find.text('Not sent · Tap to retry'), findsNothing);
    });

    test('isJumboEmojiMessage detects 1-3 pure emojis only', () {
      expect(isJumboEmojiMessage('❤️'), isTrue);
      expect(isJumboEmojiMessage('😂🔥'), isTrue);
      expect(isJumboEmojiMessage('Hey ❤️'), isFalse);
      expect(isJumboEmojiMessage('123'), isFalse);
    });

    testWidgets('MessageReactionBar highlights only currentUserId reaction', (tester) async {
      final msg = MessageModel(
        id: 'm-react',
        senderId: 'u-peer',
        text: 'Hello',
        timestamp: DateTime(2026, 11, 28, 12),
        reactions: const {'u-peer': '🔥', 'u-self': '❤️'},
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: MessageReactionBar(
              message: msg,
              isMe: false,
              currentUserId: 'u-self',
              onReactionSelected: (_) {},
              onReply: () {},
              onDelete: () {},
            ),
          ),
        ),
      );

      final heartContainer = tester.widget<AnimatedContainer>(
        find.ancestor(
          of: find.text('❤️'),
          matching: find.byType(AnimatedContainer),
        ),
      );
      final fireContainer = tester.widget<AnimatedContainer>(
        find.ancestor(
          of: find.text('🔥'),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect((heartContainer.decoration as BoxDecoration).color, isNot(Colors.transparent));
      expect((fireContainer.decoration as BoxDecoration).color, equals(Colors.transparent));
    });

    testWidgets('ChatScreen omits Active now text and green active indicators even when peer lastActive is recent', (tester) async {
      final client = _createClient(_MockHttpClient((_, _) async => _jsonResponse([])));
      final chatRepo = _FakeControllableChatRepository(
        client: client,
        storageService: _RecordingStorageService(client: client),
      );
      final recentPeer = peerUser.copyWith(
        isGhostMode: false,
        lastActive: DateTime.now(),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepository(selfUser)),
            chatRepositoryProvider.overrideWithValue(chatRepo),
            userProfileProvider('u-peer').overrideWith((_) async => recentPeer),
            matchesStreamProvider(currentUserId: 'u-self')
                .overrideWith((_) => Stream.value(const [])),
            messagesStreamProvider(matchId: 'match-no-active')
                .overrideWith((_) => Stream.value(const [])),
            typingStatusStreamProvider(matchId: 'match-no-active')
                .overrideWith((_) => Stream.value(const <String, bool>{})),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: ChatScreen(
              matchId: 'match-no-active',
              targetUser: recentPeer,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Meera'), findsOneWidget);
      expect(find.text('Active now'), findsNothing);
      final activeGreenContainers = tester.widgetList<Container>(
        find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color == AppTheme.activeGreen,
        ),
      );
      expect(activeGreenContainers, isEmpty);
    });
  });
}
