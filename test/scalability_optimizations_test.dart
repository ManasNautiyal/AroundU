import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;

import 'package:aroundu/core/services/storage_service.dart';
import 'package:aroundu/core/utils/scoped_realtime_stream.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/chat/data/models/message_model.dart';
import 'package:aroundu/features/chat/data/repositories/chat_repository.dart';
import 'package:aroundu/features/connections/data/repositories/interaction_repository.dart';
import 'package:aroundu/features/discovery/data/repositories/discovery_repository.dart';
import 'package:aroundu/features/discovery/data/repositories/user_repository.dart';
import 'package:aroundu/features/discovery/presentation/controllers/user_providers.dart';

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

String _dummyJwt(String uid, String email) {
  String b64(Map<String, dynamic> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final exp =
      DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000;
  return '${b64({'alg': 'HS256', 'typ': 'JWT'})}.${b64({
    'sub': uid,
    'email': email,
    'aud': 'authenticated',
    'role': 'authenticated',
    'exp': exp,
  })}.sig';
}

void main() {
  group('StorageService URL parsing and cleanup', () {
    test('extractSupabaseObjectPath parses public and signed avatar URLs', () {
      expect(
        StorageService.extractSupabaseObjectPath(
          'https://abc.supabase.co/storage/v1/object/public/avatars/profiles/u1/pfp.jpg',
        ),
        equals('profiles/u1/pfp.jpg'),
      );
      expect(
        StorageService.extractSupabaseObjectPath(
          'https://abc.supabase.co/storage/v1/object/sign/avatars/chats/u1/pic%201.png?token=xyz',
        ),
        equals('chats/u1/pic 1.png'),
      );
      expect(
        StorageService.extractSupabaseObjectPath('https://cdn.example.com/a.jpg'),
        isNull,
      );
    });

    test('extractR2ObjectKey extracts path only for configured CDN host', () {
      expect(
        StorageService.extractR2ObjectKey(
          'https://media.aroundu.app/profiles/u1/a.jpg',
          publicDomain: 'media.aroundu.app',
        ),
        equals('profiles/u1/a.jpg'),
      );
      expect(
        StorageService.extractR2ObjectKey(
          'https://other.example.com/profiles/u1/a.jpg',
          publicDomain: 'media.aroundu.app',
        ),
        isNull,
      );
    });

    test('deleteImageByUrl deletes owned Supabase Storage object key via REST', () async {
      final deletedPaths = <String>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, body) async {
          if (req.method == 'DELETE' &&
              req.url.path.contains('/storage/v1/object/avatars')) {
            final parsed = jsonDecode(body) as Map<String, dynamic>;
            final prefixes =
                (parsed['prefixes'] as List?)?.cast<String>() ?? const [];
            deletedPaths.addAll(prefixes);
            return http.Response(
              '[]',
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final storage = StorageService(client: client);
      await storage.deleteImageByUrl(
        'https://example.supabase.co/storage/v1/object/public/avatars/chats/u-1/old.jpg',
      );
      expect(deletedPaths, equals(['chats/u-1/old.jpg']));
      storage.dispose();
    });
  });

  group('Scoped stream helpers', () {
    test('lifecyclePollingStream emits initial fetch, responds to trigger, and disposes cleanly', () async {
      int calls = 0;
      final trigger = StreamController<void>.broadcast();
      final stream = lifecyclePollingStream<int>(
        interval: const Duration(minutes: 5),
        debounce: const Duration(milliseconds: 10),
        refreshTrigger: trigger.stream,
        fetch: () async => ++calls,
        onErrorValue: () => -1,
      );

      final emitted = <int>[];
      final sub = stream.listen(emitted.add);
      await Future.delayed(const Duration(milliseconds: 30));
      expect(emitted, equals([1]));

      trigger.add(null);
      await Future.delayed(const Duration(milliseconds: 80));
      expect(emitted, equals([1, 2]));

      await sub.cancel();
      await trigger.close();
    });

    test('scopedRealtimeListStream emits initial REST snapshot and reacts to local triggers', () async {
      int round = 0;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final trigger = StreamController<void>.broadcast();
      final stream = scopedRealtimeListStream<String>(
        client: client,
        channelName: 'test-scoped-channel',
        changeListeners: [
          RealtimeFilterSpec(
            table: 'matches',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'user1_id',
              value: 'u-1',
            ),
          ),
        ],
        localChangeTrigger: trigger.stream,
        fetchSnapshot: () async => ['item-${++round}'],
      );

      final emitted = <List<String>>[];
      final sub = stream.listen(emitted.add);
      await Future.delayed(const Duration(milliseconds: 30));
      expect(emitted, equals([['item-1']]));

      trigger.add(null);
      await Future.delayed(const Duration(milliseconds: 80));
      expect(emitted.last, equals(['item-2']));

      await sub.cancel();
      await trigger.close();
    });

    test('applyScopedRealtimeDelta patches INSERT, UPDATE, filter-out, and DELETE in memory without refetch', () {
      int compareItems(({String id, int ts, String status}) a, ({String id, int ts, String status}) b) =>
          b.ts.compareTo(a.ts);

      ({String id, int ts, String status})? fromRecord(Map<String, dynamic> r) {
        if (r['status'] != 'pending') return null;
        return (
          id: r['id'] as String,
          ts: r['ts'] as int,
          status: r['status'] as String,
        );
      }

      var current = [
        (id: 'r-2', ts: 20, status: 'pending'),
        (id: 'r-1', ts: 10, status: 'pending'),
      ];

      // INSERT newer item -> sorted to front and capped by maxItems
      final inserted = applyScopedRealtimeDelta<({String id, int ts, String status})>(
        currentItems: current,
        eventType: PostgresChangeEvent.insert,
        newRecord: const {'id': 'r-3', 'ts': 30, 'status': 'pending'},
        oldRecord: const {},
        itemFromRecord: fromRecord,
        itemId: (x) => x.id,
        sortComparator: compareItems,
        maxItems: 2,
      );
      expect(inserted.handled, isTrue);
      expect(inserted.items.map((e) => e.id).toList(), equals(['r-3', 'r-2']));

      // UPDATE item transitioning out of pending filter -> removed cleanly
      current = inserted.items;
      final accepted = applyScopedRealtimeDelta<({String id, int ts, String status})>(
        currentItems: current,
        eventType: PostgresChangeEvent.update,
        newRecord: const {'id': 'r-3', 'ts': 30, 'status': 'accepted'},
        oldRecord: const {},
        itemFromRecord: fromRecord,
        itemId: (x) => x.id,
        sortComparator: compareItems,
      );
      expect(accepted.handled, isTrue);
      expect(accepted.items.map((e) => e.id).toList(), equals(['r-2']));

      // DELETE removes by oldRecord id
      current = accepted.items;
      final deleted = applyScopedRealtimeDelta<({String id, int ts, String status})>(
        currentItems: current,
        eventType: PostgresChangeEvent.delete,
        newRecord: const {},
        oldRecord: const {'id': 'r-2'},
        itemFromRecord: fromRecord,
        itemId: (x) => x.id,
      );
      expect(deleted.handled, isTrue);
      expect(deleted.items, isEmpty);

      // DELETE missing oldRecord id falls back safely to snapshot refresh
      final missingOldId = applyScopedRealtimeDelta<({String id, int ts, String status})>(
        currentItems: current,
        eventType: PostgresChangeEvent.delete,
        newRecord: const {},
        oldRecord: const {},
        itemFromRecord: fromRecord,
        itemId: (x) => x.id,
      );
      expect(missingOldId.handled, isFalse);
    });
  });

  group('ChatRepository cursor pagination', () {
    test('mergePaginatedMessages appends older messages without duplicating live messages', () {
      final live = [
        MessageModel(
          id: 'm-3',
          senderId: 'u-1',
          text: 'newest',
          timestamp: DateTime.utc(2026, 1, 1, 12, 3),
        ),
        MessageModel(
          id: 'm-2',
          senderId: 'u-2',
          text: 'middle',
          timestamp: DateTime.utc(2026, 1, 1, 12, 2),
        ),
      ];
      final older = [
        MessageModel(
          id: 'm-2',
          senderId: 'u-2',
          text: 'middle duplicate',
          timestamp: DateTime.utc(2026, 1, 1, 12, 2),
        ),
        MessageModel(
          id: 'm-1',
          senderId: 'u-1',
          text: 'oldest',
          timestamp: DateTime.utc(2026, 1, 1, 12, 1),
        ),
      ];

      final merged = ChatRepository.mergePaginatedMessages(live, older);
      expect(merged.map((m) => m.id).toList(), equals(['m-3', 'm-2', 'm-1']));
    });

    test('fetchOlderMessages queries strict lt cursor and limit cleanly', () async {
      Uri? capturedUri;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, _) async {
          capturedUri = req.url;
          return http.Response(
            jsonEncode([
              {
                'id': 'm-old',
                'match_id': 'match-1',
                'sender_id': 'u-2',
                'text': 'Earlier note',
                'type': 'text',
                'created_at': '2026-01-01T10:00:00Z',
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final repo = ChatRepository(
        client: client,
        storageService: StorageService(client: client),
      );

      final before = DateTime.utc(2026, 1, 1, 11, 0);
      final page = await repo.fetchOlderMessages(
        targetId: 'match-1',
        before: before,
        limit: 25,
      );

      expect(page.length, equals(1));
      expect(page.first.id, equals('m-old'));
      expect(capturedUri?.queryParameters['match_id'], equals('eq.match-1'));
      expect(capturedUri?.queryParameters['limit'], equals('25'));
      expect(
        capturedUri?.queryParameters['created_at'],
        startsWith('lt.'),
      );
    });
  });

  group('AuthRepository signIn RPC optimization', () {
    test('happy-path password login avoids preflight get_auth_provider_for_email RPC and last_active writes', () async {
      int providerRpcCount = 0;
      int userPatchCount = 0;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, _) async {
          if (req.method == 'PATCH' && req.url.path.endsWith('/rest/v1/users')) {
            userPatchCount++;
          }
          if (req.url.path.endsWith('/rest/v1/rpc/get_auth_provider_for_email')) {
            providerRpcCount++;
            return http.Response(
              'null',
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (req.url.path.endsWith('/auth/v1/token')) {
            return http.Response(
              jsonEncode({
                'access_token': _dummyJwt('u-1', 'alice@gmail.com'),
                'token_type': 'bearer',
                'expires_in': 7200,
                'refresh_token': 'ref-1',
                'user': {
                  'id': 'u-1',
                  'aud': 'authenticated',
                  'role': 'authenticated',
                  'email': 'alice@gmail.com',
                  'email_confirmed_at': '2026-01-01T00:00:00Z',
                  'app_metadata': {'provider': 'email'},
                  'user_metadata': {},
                  'created_at': '2026-01-01T00:00:00Z',
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final repo = AuthRepository(client: client);
      final res = await repo.signIn('alice@gmail.com', 'ValidPass123');
      expect(res.user?.id, equals('u-1'));
      expect(providerRpcCount, equals(0));
      expect(userPatchCount, equals(0));
    });

    test('failed password login checks get_auth_provider_for_email and surfaces Google conflict hint', () async {
      int providerRpcCount = 0;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, _) async {
          if (req.url.path.endsWith('/auth/v1/token')) {
            return http.Response(
              jsonEncode({
                'error': 'invalid_grant',
                'error_description': 'Invalid login credentials',
              }),
              400,
              headers: {'content-type': 'application/json'},
            );
          }
          if (req.url.path.endsWith('/rest/v1/rpc/get_auth_provider_for_email')) {
            providerRpcCount++;
            return http.Response(
              '"google"',
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final repo = AuthRepository(client: client);
      await expectLater(
        repo.signIn('oauth@gmail.com', 'ValidPass123'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('created with Google'),
          ),
        ),
      );
      expect(providerRpcCount, equals(1));
    });

    test('signUp with an already-registered email directs to sign-in without creating an account', () async {
      int signUpCalls = 0;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, _) async {
          if (req.url.path.endsWith('/auth/v1/signup')) {
            signUpCalls++;
          }
          if (req.url.path.endsWith('/rest/v1/rpc/get_auth_provider_for_email')) {
            return http.Response(
              '"email"',
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final repo = AuthRepository(
        client: client,
        emailDeliverabilityChecker: (_) async => null,
      );
      await expectLater(
        repo.signUp('alice@gmail.com', 'ValidPass123'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('already exists'),
              contains('Please sign in.'),
            ),
          ),
        ),
      );
      expect(signUpCalls, equals(0));
    });

    test('signUp obfuscated fake user (empty identities) is treated as already registered', () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(
          autoRefreshToken: false,
          authFlowType: AuthFlowType.implicit,
        ),
        httpClient: _MockHttpClient((req, _) async {
          if (req.url.path.endsWith('/rest/v1/rpc/get_auth_provider_for_email')) {
            return http.Response(
              'null',
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (req.url.path.endsWith('/auth/v1/signup')) {
            // Supabase email-confirmation obfuscation for an existing email:
            // a fake user with no identities instead of an error.
            return http.Response(
              jsonEncode({
                'id': 'u-fake',
                'aud': 'authenticated',
                'role': 'authenticated',
                'email': 'alice@gmail.com',
                'app_metadata': {'provider': 'email'},
                'user_metadata': {},
                'identities': <dynamic>[],
                'created_at': '2026-01-01T00:00:00Z',
                'updated_at': '2026-01-01T00:00:00Z',
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final repo = AuthRepository(
        client: client,
        emailDeliverabilityChecker: (_) async => null,
      );
      await expectLater(
        repo.signUp('alice@gmail.com', 'ValidPass123'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('already exists'),
          ),
        ),
      );
    });
  });

  group('Batched profiles, atomic RPCs, and last_active deduplication', () {
    test('UserProfileBatcher coalesces concurrent profile requests into one batched RPC', () async {
      int batchCalls = 0;
      int singleUserCalls = 0;

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, body) async {
          if (req.url.path.endsWith('/rest/v1/rpc/get_profiles_summary')) {
            batchCalls++;
            final parsed = jsonDecode(body) as Map<String, dynamic>;
            final ids = (parsed['p_user_ids'] as List).cast<String>();
            final rows = ids
                .map((id) => {
                      'id': id,
                      'name': 'User $id',
                      'bio': 'Hi',
                      'profile_picture': '',
                      'photos': <String>[],
                      'is_ghost_mode': false,
                      'is_deleted': false,
                      'is_banned': false,
                      'is_profile_completed': true,
                      'last_active': '2026-01-01T00:00:00Z',
                    })
                .toList();
            return http.Response(
              jsonEncode(rows),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (req.url.path.endsWith('/rest/v1/users')) {
            singleUserCalls++;
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }),
      );

      final repo = UserRepository(client: client);
      final batcher = UserProfileBatcher(repo);

      final results = await Future.wait([
        batcher.fetch('u-1'),
        batcher.fetch('u-2'),
        batcher.fetch('u-3'),
        batcher.fetch('u-2'),
      ]);

      expect(batchCalls, equals(1));
      expect(singleUserCalls, equals(0));
      expect(results[0]?.name, equals('User u-1'));
      expect(results[1]?.name, equals('User u-2'));
      expect(results[2]?.name, equals('User u-3'));
      expect(results[3]?.name, equals('User u-2'));
    });

    test('sendMessage, markMessagesAsRead, and toggleReaction use atomic RPCs and fall back when missing', () async {
      final rpcHits = <String>[];
      final restHits = <String>[];
      bool simulateMissingRpc = false;

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, body) async {
          if (req.url.path.contains('/rest/v1/rpc/')) {
            final name = req.url.path.split('/rest/v1/rpc/').last;
            rpcHits.add(name);
            if (simulateMissingRpc) {
              return http.Response(
                jsonEncode({
                  'code': 'PGRST202',
                  'message': 'Could not find the function public.$name in the schema cache',
                }),
                404,
                headers: {'content-type': 'application/json'},
              );
            }
            return http.Response(
              name == 'send_direct_message' ? '"msg-1"' : 'null',
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          restHits.add('${req.method}:${req.url.path}');
          if (req.method == 'GET' && req.url.path.endsWith('/rest/v1/messages')) {
            return http.Response(
              jsonEncode({'reactions': <String, dynamic>{}}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (req.method == 'GET' && req.url.path.endsWith('/rest/v1/matches')) {
            return http.Response(
              jsonEncode({'last_message': {'sender_id': 'u-2', 'is_read': false}}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }),
      );

      final chatRepo = ChatRepository(
        client: client,
        storageService: StorageService(client: client),
      );

      // 1. Deployed RPC fast-path: 1 round-trip each, zero REST table queries.
      await chatRepo.sendMessage(matchId: 'm-1', senderId: 'u-1', text: 'Hello');
      await chatRepo.markMessagesAsRead(matchId: 'm-1', currentUserId: 'u-1');
      await chatRepo.toggleReaction(
        matchId: 'm-1',
        messageId: 'msg-1',
        userId: 'u-1',
        emoji: '❤️',
      );
      expect(
        rpcHits,
        equals(['send_direct_message', 'mark_match_messages_read', 'toggle_message_reaction']),
      );
      expect(restHits, isEmpty);

      // 2. Fallback path when RPCs return PGRST202.
      simulateMissingRpc = true;
      await chatRepo.sendMessage(matchId: 'm-1', senderId: 'u-1', text: 'Fallback');
      expect(restHits, contains('POST:/rest/v1/messages'));
    });

    test('sendLike uses send_like_and_check_match RPC and DiscoveryRepository.updateLastActive makes zero DB writes', () async {
      int likeRpcCalls = 0;
      int userUpdates = 0;

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, body) async {
          if (req.url.path.endsWith('/rest/v1/rpc/send_like_and_check_match')) {
            likeRpcCalls++;
            return http.Response('true', 200, headers: {'content-type': 'application/json'});
          }
          if (req.method == 'PATCH' && req.url.path.endsWith('/rest/v1/users')) {
            userUpdates++;
            return http.Response('[]', 200, headers: {'content-type': 'application/json'});
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }),
      );

      final interactionRepo = InteractionRepository(client: client);
      final isMutual = await interactionRepo.sendLike(
        currentUserId: 'u-1',
        targetUserId: 'u-2',
      );
      expect(isMutual, isTrue);
      expect(likeRpcCalls, equals(1));

      final discoveryRepo = DiscoveryRepository(client: client);
      await discoveryRepo.updateLastActive('u-1');
      await discoveryRepo.updateLastActive('u-1');
      expect(userUpdates, equals(0));

      await discoveryRepo.updateUserLocation(uid: 'u-1', latitude: 12.97, longitude: 77.59);
      await discoveryRepo.updateLastActive('u-1');
      // Only updateUserLocation performs a DB write; updateLastActive is a zero-write no-op.
      expect(userUpdates, equals(1));
    });
  });
}
