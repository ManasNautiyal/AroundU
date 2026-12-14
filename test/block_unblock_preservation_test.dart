import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/services/location_service.dart';
import 'package:aroundu/core/services/storage_service.dart';
import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/features/admin/presentation/controllers/admin_controller.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/chat/data/models/message_model.dart';
import 'package:aroundu/features/chat/data/models/proximity_room_model.dart';
import 'package:aroundu/features/chat/data/repositories/chat_repository.dart';
import 'package:aroundu/features/chat/presentation/controllers/proximity_rooms_controller.dart';
import 'package:aroundu/features/chat/presentation/screens/chat_screen.dart';
import 'package:aroundu/features/connections/data/models/interaction_model.dart';
import 'package:aroundu/features/connections/data/models/message_request_model.dart';
import 'package:aroundu/features/connections/data/repositories/interaction_repository.dart';
import 'package:aroundu/features/connections/presentation/screens/inbox_screen.dart';
import 'package:aroundu/features/connections/presentation/screens/main_layout.dart';
import 'package:aroundu/features/connections/presentation/widgets/match_overlay.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
import 'package:aroundu/features/discovery/data/repositories/discovery_repository.dart';
import 'package:aroundu/features/discovery/data/repositories/user_repository.dart';
import 'package:aroundu/features/discovery/presentation/controllers/user_providers.dart';
import 'package:aroundu/features/safety/data/repositories/block_service.dart';
import 'package:aroundu/features/safety/presentation/screens/blocked_users_screen.dart';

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

class _FakeBlockService extends BlockService {
  final List<({String blockerId, String blockedId})> blockCalls = [];
  final List<({String blockerId, String blockedId})> unblockCalls = [];
  final bool failUnblock;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  List<String> _blocked;

  _FakeBlockService({
    required super.client,
    List<String> initialBlocked = const [],
    this.failUnblock = false,
  }) : _blocked = List<String>.from(initialBlocked);

  @override
  Stream<void> get onBlocksChanged => _changes.stream;

  @override
  Future<void> blockUser({
    required String blockerId,
    required String blockedId,
  }) async {
    blockCalls.add((blockerId: blockerId, blockedId: blockedId));
    if (!_blocked.contains(blockedId)) {
      _blocked = [..._blocked, blockedId];
    }
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  Future<void> unblockUser({
    required String blockerId,
    required String blockedId,
  }) async {
    unblockCalls.add((blockerId: blockerId, blockedId: blockedId));
    if (failUnblock) {
      throw Exception('Network error');
    }
    _blocked = _blocked.where((id) => id != blockedId).toList();
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  Stream<List<String>> getBlockedUsersStream(String blockerId) async* {
    yield _blocked;
    await for (final _ in _changes.stream) {
      yield _blocked;
    }
  }

  @override
  void dispose() {
    if (!_changes.isClosed) _changes.close();
    super.dispose();
  }
}

class _RecordingInteractionRepository extends InteractionRepository {
  final List<String> deletedMatchIds = [];
  int notifyCount = 0;

  _RecordingInteractionRepository({
    required super.client,
    required super.storageService,
  });

  @override
  Future<void> deleteChat({required String matchId}) async {
    deletedMatchIds.add(matchId);
  }

  @override
  void notifyInteractionsChanged() {
    notifyCount++;
    super.notifyInteractionsChanged();
  }
}

class _NoOpChatRepository extends ChatRepository {
  _NoOpChatRepository({required super.client, required super.storageService});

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

class _FakeUserRepository extends UserRepository {
  final UserModel selfProfile;
  final Map<String, UserModel> peers;

  _FakeUserRepository({
    required super.client,
    required this.selfProfile,
    required this.peers,
  });

  @override
  Future<UserModel?> getUserProfile(
    String uid, {
    bool forceServer = false,
    String? currentUserId,
    bool throwOnError = false,
  }) async {
    if (uid == selfProfile.uid) return selfProfile;
    return peers[uid];
  }
}

class _FakeDiscoveryRepository extends DiscoveryRepository {
  final List<NearbyUser> users;
  _FakeDiscoveryRepository({required super.client, required this.users});

  @override
  Stream<List<NearbyUser>> getRawNearbyUsersStream({
    required String currentUserId,
    required Position currentPosition,
  }) =>
      Stream.value(users);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  const selfId = '11111111-1111-1111-1111-111111111111';
  const peerId = '22222222-2222-2222-2222-222222222222';

  final selfAuthUser = User(
    id: selfId,
    appMetadata: const {'provider': 'email'},
    userMetadata: const {'profile_completed': true},
    aud: 'authenticated',
    createdAt: '2026-01-01T00:00:00Z',
  );

  final selfProfile = UserModel(
    uid: selfId,
    name: 'Self User',
    bio: 'Bio',
    profilePictures: const [],
    isGhostMode: false,
    lastActive: DateTime(2026, 12, 1),
    isProfileCompleted: true,
  );

  final peerUser = UserModel(
    uid: peerId,
    name: 'Meera',
    bio: 'Coffee & code',
    profilePictures: const [],
    isGhostMode: false,
    lastActive: DateTime(2026, 12, 1),
    isProfileCompleted: true,
  );

  group('Non-destructive block & unblock preservation', () {
    test('BlockService.blockUser (RPC) preserves matches, likes, requests, and R2 media', () async {
      final requests = <String>[];
      final client = _createClient(_MockHttpClient((req, _) async {
        requests.add('${req.method} ${req.url.path}');
        if (req.url.path.endsWith('/rest/v1/rpc/block_user_safe')) {
          return _jsonResponse(null);
        }
        return _jsonResponse([]);
      }));

      final service = BlockService(client: client);
      addTearDown(service.dispose);

      var notified = 0;
      final sub = service.onBlocksChanged.listen((_) => notified++);
      addTearDown(sub.cancel);

      await service.blockUser(blockerId: selfId, blockedId: peerId);
      await Future<void>.delayed(Duration.zero);

      expect(requests, equals(['POST /rest/v1/rpc/block_user_safe']));
      expect(notified, equals(1));
    });

    test('BlockService.blockUser (legacy fallback) only upserts blocks and does not delete interactions', () async {
      final requests = <String>[];
      final client = _createClient(_MockHttpClient((req, _) async {
        requests.add('${req.method} ${req.url.path}');
        if (req.url.path.endsWith('/rest/v1/rpc/block_user_safe')) {
          return _jsonResponse(
            {'code': 'PGRST202', 'message': 'Could not find function'},
            statusCode: 404,
          );
        }
        return _jsonResponse([]);
      }));

      final service = BlockService(client: client);
      addTearDown(service.dispose);

      await service.blockUser(blockerId: selfId, blockedId: peerId);

      expect(requests, contains('POST /rest/v1/blocks'));
      expect(requests.any((r) => r.startsWith('DELETE ')), isFalse);
      expect(requests.any((r) => r.contains('/matches')), isFalse);
      expect(requests.any((r) => r.contains('/likes')), isFalse);
      expect(requests.any((r) => r.contains('/connection_requests')), isFalse);
      expect(requests.any((r) => r.contains('/r2-presign')), isFalse);
    });

    test('BlockService.unblockUser removes only blocks row, notifies listeners, and rethrows errors', () async {
      final requests = <String>[];
      bool failDelete = false;
      final client = _createClient(_MockHttpClient((req, _) async {
        requests.add('${req.method} ${req.url.path}?${req.url.query}');
        if (failDelete) {
          return _jsonResponse({'message': 'Server error'}, statusCode: 500);
        }
        return _jsonResponse([]);
      }));

      final service = BlockService(client: client);
      addTearDown(service.dispose);

      var notified = 0;
      final sub = service.onBlocksChanged.listen((_) => notified++);
      addTearDown(sub.cancel);

      await service.unblockUser(blockerId: selfId, blockedId: peerId);
      await Future<void>.delayed(Duration.zero);

      expect(requests, hasLength(1));
      expect(requests.first, startsWith('DELETE /rest/v1/blocks?'));
      expect(requests.first, contains('blocker_id=eq.$selfId'));
      expect(requests.first, contains('blocked_id=eq.$peerId'));
      expect(notified, equals(1));

      failDelete = true;
      await expectLater(
        service.unblockUser(blockerId: selfId, blockedId: peerId),
        throwsException,
      );
    });

    test('InteractionRepository refreshes interaction streams when BlockService emits onBlocksChanged', () async {
      var matchHttpFetches = 0;
      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.url.path.endsWith('/rest/v1/matches')) {
          matchHttpFetches++;
        }
        return _jsonResponse([]);
      }));
      final fakeBlocks = _FakeBlockService(client: client);
      final storage = StorageService(client: client);
      addTearDown(storage.dispose);

      final container = ProviderContainer(
        overrides: [
          blockServiceProvider.overrideWithValue(fakeBlocks),
          storageServiceProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(
        matchesStreamProvider(currentUserId: selfId),
        (_, _) {},
      );
      addTearDown(sub.close);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      final before = matchHttpFetches;
      expect(before, greaterThanOrEqualTo(1));

      await fakeBlocks.blockUser(blockerId: selfId, blockedId: peerId);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(matchHttpFetches, greaterThan(before));

      final afterBlock = matchHttpFetches;
      await fakeBlocks.unblockUser(blockerId: selfId, blockedId: peerId);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(matchHttpFetches, greaterThan(afterBlock));
    });

    testWidgets('ChatScreen block option blocks user without calling deleteChat', (tester) async {
      final client = _createClient(_MockHttpClient((_, _) async => _jsonResponse([])));
      final storage = StorageService(client: client);
      addTearDown(storage.dispose);
      final fakeBlockService = _FakeBlockService(client: client);
      final recordingInteractions = _RecordingInteractionRepository(
        client: client,
        storageService: storage,
      );
      final chatRepo = _NoOpChatRepository(
        client: client,
        storageService: storage,
      );
      var onClosed = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepository(selfAuthUser)),
            blockServiceProvider.overrideWithValue(fakeBlockService),
            interactionRepositoryProvider.overrideWithValue(recordingInteractions),
            chatRepositoryProvider.overrideWithValue(chatRepo),
            userProfileProvider(peerId).overrideWith((_) async => peerUser),
            matchesStreamProvider(currentUserId: selfId).overrideWith(
              (_) => Stream.value([
                MatchModel(
                  id: 'match-1',
                  user1Id: selfId,
                  user2Id: peerId,
                  userIds: const [selfId, peerId],
                  timestamp: DateTime.utc(2026, 12, 1),
                  lastMessage: LastMessagePreview(
                    text: 'See you at 5?',
                    senderId: peerId,
                    timestamp: DateTime.utc(2026, 12, 1, 12),
                    isRead: true,
                  ),
                ),
              ]),
            ),
            messagesStreamProvider(matchId: 'match-1')
                .overrideWith((_) => Stream.value(const <MessageModel>[])),
            typingStatusStreamProvider(matchId: 'match-1')
                .overrideWith((_) => Stream.value(const <String, bool>{})),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: ChatScreen(
              matchId: 'match-1',
              targetUser: peerUser,
              isEmbedded: true,
              onClose: () => onClosed = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(FLucideIcons.ellipsisVertical));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block User'));
      await tester.pumpAndSettle();

      expect(find.text('Block Meera?'), findsOneWidget);
      await tester.tap(find.text('Block'));
      await tester.pumpAndSettle();

      expect(fakeBlockService.blockCalls, equals([(blockerId: selfId, blockedId: peerId)]));
      expect(recordingInteractions.deletedMatchIds, isEmpty);
      expect(onClosed, isTrue);
    });

    testWidgets('InboxScreen hides chat, likes, and requests while blocked and restores exact state after unblock', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final blockedController = StreamController<List<String>>.broadcast();
      addTearDown(blockedController.close);

      final existingMatch = MatchModel(
        id: 'match-keep',
        user1Id: peerId,
        user2Id: selfId,
        userIds: const [peerId, selfId],
        timestamp: DateTime.utc(2026, 12, 1, 9),
        lastMessage: LastMessagePreview(
          text: 'Hey! Still meeting today?',
          senderId: peerId,
          timestamp: DateTime.utc(2026, 12, 1, 10),
          isRead: false,
        ),
      );
      final incomingReq = MessageRequestModel(
        id: 'req-in-1',
        senderId: peerId,
        receiverId: selfId,
        introMessage: 'Want to grab coffee?',
        timestamp: DateTime.utc(2026, 12, 1, 8),
      );
      final receivedLike = InteractionModel(
        id: 'like-rec-1',
        senderId: peerId,
        receiverId: selfId,
        type: InteractionType.like,
        timestamp: DateTime.utc(2026, 12, 1, 7),
      );
      final sentLike = InteractionModel(
        id: 'like-sent-1',
        senderId: selfId,
        receiverId: peerId,
        type: InteractionType.like,
        timestamp: DateTime.utc(2026, 12, 1, 7, 30),
      );

      final matchesController = StreamController<List<MatchModel>>.broadcast();
      final requestsController = StreamController<List<MessageRequestModel>>.broadcast();
      final receivedLikesController = StreamController<List<InteractionModel>>.broadcast();
      final sentLikesController = StreamController<List<InteractionModel>>.broadcast();
      addTearDown(() async {
        await matchesController.close();
        await requestsController.close();
        await receivedLikesController.close();
        await sentLikesController.close();
      });

      Widget buildApp(int tab) => ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(_FakeAuthRepository(selfAuthUser)),
              blockedUsersStreamProvider(currentUserId: selfId)
                  .overrideWith((_) => blockedController.stream),
              matchesStreamProvider(currentUserId: selfId)
                  .overrideWith((_) => matchesController.stream),
              connectionRequestsStreamProvider(currentUserId: selfId)
                  .overrideWith((_) => requestsController.stream),
              receivedLikesStreamProvider(currentUserId: selfId)
                  .overrideWith((_) => receivedLikesController.stream),
              sentLikesStreamProvider(currentUserId: selfId)
                  .overrideWith((_) => sentLikesController.stream),
              proximityRoomsProvider
                  .overrideWith((_) => Stream.value(const <ProximityRoomModel>[])),
              userProfileProvider(peerId).overrideWith((_) async => peerUser),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: InboxScreen(selectedTabOverride: tab),
            ),
          );

      // 1. Chats & Requests tab
      await tester.pumpWidget(buildApp(0));
      blockedController.add(const <String>[]);
      matchesController.add([existingMatch]);
      requestsController.add([incomingReq]);
      await tester.pumpAndSettle();

      expect(find.text('Primary (1)'), findsOneWidget);
      expect(find.text('Requests (1)'), findsOneWidget);
      expect(find.text('Meera'), findsOneWidget);
      expect(find.text('Hey! Still meeting today?'), findsOneWidget);

      // Block peer -> server/client hides match & request
      blockedController.add(const [peerId]);
      matchesController.add(const <MatchModel>[]);
      requestsController.add(const <MessageRequestModel>[]);
      await tester.pumpAndSettle();

      expect(find.text('Primary (0)'), findsOneWidget);
      expect(find.text('Requests (0)'), findsOneWidget);
      expect(find.text('Meera'), findsNothing);

      // Unblock peer -> exact same match & request return
      blockedController.add(const <String>[]);
      matchesController.add([existingMatch]);
      requestsController.add([incomingReq]);
      await tester.pumpAndSettle();

      expect(find.text('Primary (1)'), findsOneWidget);
      expect(find.text('Requests (1)'), findsOneWidget);
      expect(find.text('Meera'), findsOneWidget);
      expect(find.text('Hey! Still meeting today?'), findsOneWidget);

      await tester.tap(find.text('Requests (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Want to grab coffee?'), findsOneWidget);

      // 2. Likes tab (Received & Sent)
      await tester.pumpWidget(buildApp(1));
      blockedController.add(const <String>[]);
      matchesController.add([existingMatch]);
      receivedLikesController.add([receivedLike]);
      sentLikesController.add([sentLike]);
      await tester.pumpAndSettle();

      expect(find.text('Received (1)'), findsOneWidget);
      expect(find.text('Sent (1)'), findsOneWidget);
      expect(find.text('Meera'), findsOneWidget);

      // Block peer -> hidden
      blockedController.add(const [peerId]);
      receivedLikesController.add(const <InteractionModel>[]);
      sentLikesController.add(const <InteractionModel>[]);
      await tester.pumpAndSettle();

      expect(find.text('Received (0)'), findsOneWidget);
      expect(find.text('Sent (0)'), findsOneWidget);
      expect(find.text('Meera'), findsNothing);

      // Unblock peer -> exact same received & sent likes return
      blockedController.add(const <String>[]);
      matchesController.add([existingMatch]);
      receivedLikesController.add([receivedLike]);
      sentLikesController.add([sentLike]);
      await tester.pumpAndSettle();

      expect(find.text('Received (1)'), findsOneWidget);
      expect(find.text('Sent (1)'), findsOneWidget);
      expect(find.text('Meera'), findsOneWidget);

      await tester.tap(find.text('Sent (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Meera'), findsOneWidget);
      expect(find.text('You liked their profile'), findsOneWidget);
    });

    testWidgets('BlockedUsersScreen unblocks cleanly, refreshes interactions, and surfaces errors on failure', (tester) async {
      final client = _createClient(_MockHttpClient((_, _) async => _jsonResponse([])));
      final storage = StorageService(client: client);
      addTearDown(storage.dispose);

      // Failure path shows error and keeps user blocked
      final failingBlocks = _FakeBlockService(
        client: client,
        initialBlocked: const [peerId],
        failUnblock: true,
      );
      final recordingRepo = _RecordingInteractionRepository(
        client: client,
        storageService: storage,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepository(selfAuthUser)),
            blockServiceProvider.overrideWithValue(failingBlocks),
            interactionRepositoryProvider.overrideWithValue(recordingRepo),
            userProfileProvider(peerId).overrideWith((_) async => peerUser),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const BlockedUsersScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Meera'), findsOneWidget);
      await tester.tap(find.text('Unblock'));
      await tester.pumpAndSettle();
      expect(find.text('Unblock Meera?'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(FDialog),
          matching: find.widgetWithText(FButton, 'Unblock'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Could not unblock Meera right now. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Meera'), findsOneWidget);

      // Success path unblocks, notifies interactions, and clears empty state
      final workingBlocks = _FakeBlockService(
        client: client,
        initialBlocked: const [peerId],
      );
      final workingRepo = _RecordingInteractionRepository(
        client: client,
        storageService: storage,
      );

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('working-blocked-screen'),
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepository(selfAuthUser)),
            blockServiceProvider.overrideWithValue(workingBlocks),
            interactionRepositoryProvider.overrideWithValue(workingRepo),
            userProfileProvider(peerId).overrideWith((_) async => peerUser),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const BlockedUsersScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Unblock'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(FDialog),
          matching: find.widgetWithText(FButton, 'Unblock'),
        ),
      );
      await tester.pumpAndSettle();

      expect(workingBlocks.unblockCalls, equals([(blockerId: selfId, blockedId: peerId)]));
      expect(workingRepo.notifyCount, greaterThanOrEqualTo(1));
      expect(find.text('Meera has been unblocked.'), findsOneWidget);
      expect(find.text('No Blocked Users'), findsOneWidget);
    });

    testWidgets('MainLayout does not show MatchOverlay when an existing match is restored on unblock, but shows it for genuinely new matches', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final client = _createClient(_MockHttpClient((_, _) async => _jsonResponse([])));
      final blockedController = StreamController<List<String>>.broadcast();
      final matchesController = StreamController<List<MatchModel>>.broadcast();
      addTearDown(() async {
        await blockedController.close();
        await matchesController.close();
      });

      const peer2Id = '33333333-3333-3333-3333-333333333333';
      final peer2 = peerUser.copyWith(uid: peer2Id, name: 'Aarav');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(_FakeAuthRepository(selfAuthUser)),
            userRepositoryProvider.overrideWith(
              (_) => _FakeUserRepository(
                client: client,
                selfProfile: selfProfile,
                peers: {peerId: peerUser, peer2Id: peer2},
              ),
            ),
            discoveryRepositoryProvider.overrideWith(
              (_) => _FakeDiscoveryRepository(client: client, users: const []),
            ),
            locationPermissionAndServiceStatusProvider.overrideWith((_) async => true),
            userPositionProvider.overrideWith(
              (_) => Stream.value(
                Position(
                  latitude: 28.6139,
                  longitude: 77.2090,
                  timestamp: DateTime(2026, 12, 1),
                  accuracy: 10,
                  altitude: 0,
                  altitudeAccuracy: 0,
                  heading: 0,
                  headingAccuracy: 0,
                  speed: 0,
                  speedAccuracy: 0,
                ),
              ),
            ),
            proximityRoomsProvider
                .overrideWith((_) => Stream.value(const <ProximityRoomModel>[])),
            isAdminProvider.overrideWith((_) async => false),
            blockedUsersStreamProvider(currentUserId: selfId)
                .overrideWith((_) => blockedController.stream),
            matchesStreamProvider(currentUserId: selfId)
                .overrideWith((_) => matchesController.stream),
            connectionRequestsStreamProvider(currentUserId: selfId)
                .overrideWith((_) => Stream.value(const <MessageRequestModel>[])),
            receivedLikesStreamProvider(currentUserId: selfId)
                .overrideWith((_) => Stream.value(const <InteractionModel>[])),
            sentLikesStreamProvider(currentUserId: selfId)
                .overrideWith((_) => Stream.value(const <InteractionModel>[])),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const MainLayout(),
          ),
        ),
      );

      // Initial startup while peerId is blocked: match is hidden
      blockedController.add(const [peerId]);
      matchesController.add(const <MatchModel>[]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Unblock peerId -> pre-existing match (even created moments ago) is restored without MatchOverlay
      blockedController.add(const <String>[]);
      await tester.pump();
      final restoredMatch = MatchModel(
        id: 'match-restored',
        user1Id: selfId,
        user2Id: peerId,
        userIds: const [selfId, peerId],
        timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      matchesController.add([restoredMatch]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(MatchOverlay), findsNothing);
      expect(find.text("You're Connected"), findsNothing);

      // Brand-new match with unblocked peer2 DOES show MatchOverlay
      final brandNewMatch = MatchModel(
        id: 'match-brand-new',
        user1Id: selfId,
        user2Id: peer2Id,
        userIds: const [selfId, peer2Id],
        timestamp: DateTime.now(),
      );
      matchesController.add([restoredMatch, brandNewMatch]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(MatchOverlay), findsOneWidget);
      expect(find.text("You're Connected"), findsOneWidget);
    });

    test('SQL schemas preserve interactions in block_user_safe and accept_connection_request, and filter blocks via RLS', () {
      for (final fileName in [
        'supabase_schema.sql',
        'fix_schema_and_security.sql',
        'supabase_scalability_and_cost_optimization.sql',
      ]) {
        final sql = File(fileName).readAsStringSync();

        final blockFnStart = sql.indexOf('CREATE OR REPLACE FUNCTION public.block_user_safe');
        expect(blockFnStart, isNot(-1), reason: '$fileName missing block_user_safe');
        final blockFnEnd = sql.indexOf(r'$$;', blockFnStart);
        final blockFnBody = sql.substring(blockFnStart, blockFnEnd);

        expect(blockFnBody, contains('INSERT INTO public.blocks'));
        expect(blockFnBody, isNot(contains('DELETE FROM public.matches')));
        expect(blockFnBody, isNot(contains('DELETE FROM public.connection_requests')));
        expect(blockFnBody, isNot(contains('DELETE FROM public.likes')));

        final acceptFnStart = sql.indexOf('CREATE OR REPLACE FUNCTION public.accept_connection_request');
        expect(acceptFnStart, isNot(-1), reason: '$fileName missing accept_connection_request');
        final acceptFnEnd = sql.indexOf(r'$$;', acceptFnStart);
        final acceptFnBody = sql.substring(acceptFnStart, acceptFnEnd);
        final blockGuardIdx = acceptFnBody.indexOf("RAISE EXCEPTION 'Cannot connect with blocked user.'");
        expect(blockGuardIdx, isNot(-1));
        final guardSnippet = acceptFnBody.substring(
          (blockGuardIdx - 300).clamp(0, acceptFnBody.length),
          blockGuardIdx,
        );
        expect(guardSnippet, isNot(contains('DELETE FROM public.connection_requests')));

        for (final policyName in [
          'Users can view likes they sent or received',
          'Users can view requests they sent or received',
          'Participants can view their matches',
          'Match participants can view messages',
        ]) {
          final pIdx = sql.indexOf('CREATE POLICY "$policyName"');
          expect(pIdx, isNot(-1), reason: '$fileName missing policy $policyName');
          final pEnd = sql.indexOf(';', pIdx);
          final policySql = sql.substring(pIdx, pEnd);
          expect(policySql, contains('public.blocks'), reason: '$fileName $policyName should enforce block visibility');
        }
      }
    });
  });
}
