import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/connections/data/models/message_request_model.dart';
import 'package:aroundu/features/connections/data/repositories/interaction_repository.dart';
import 'package:aroundu/features/connections/presentation/screens/inbox_screen.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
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

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository(this._user, {required super.client});

  final User _user;

  @override
  User? get currentUser => _user;
}

class _FakeAcceptInteractionRepository extends InteractionRepository {
  _FakeAcceptInteractionRepository({required super.client});

  int acceptCallCount = 0;
  Future<String> Function(MessageRequestModel request)? onAccept;

  @override
  Future<String> acceptConnectionRequest(MessageRequestModel request) {
    acceptCallCount++;
    final handler = onAccept;
    if (handler != null) {
      return handler(request);
    }
    return Future.value('match-1');
  }
}

SupabaseClient _createClient(_MockHttpClient httpClient) => SupabaseClient(
      'https://example.supabase.co',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: httpClient,
    );

http.Response _jsonResponse(Object body, {int statusCode = 200}) =>
    http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json'},
    );

void main() {
  const senderUid = '11111111-1111-4111-8111-111111111111';
  const receiverUid = '22222222-2222-4222-8222-222222222222';
  const requestId = '33333333-3333-4333-8333-333333333333';
  const matchId = '44444444-4444-4444-8444-444444444444';

  group('InteractionRepository.acceptConnectionRequest deduplication', () {
    test('coalesces concurrent RPC calls for the same user pair into one RPC call', () async {
      int rpcCalls = 0;
      final rpcGate = Completer<void>();

      final client = _createClient(_MockHttpClient((req, body) async {
        if (req.url.path.endsWith('/rest/v1/rpc/accept_connection_request')) {
          rpcCalls++;
          await rpcGate.future;
          return _jsonResponse(matchId);
        }
        return _jsonResponse([]);
      }));

      final repo = InteractionRepository(client: client);
      final req = MessageRequestModel(
        id: requestId,
        senderId: senderUid,
        receiverId: receiverUid,
        introMessage: 'hello',
        timestamp: DateTime(2026, 1, 1),
      );
      final reverseReq = MessageRequestModel(
        id: '55555555-5555-4555-8555-555555555555',
        senderId: receiverUid,
        receiverId: senderUid,
        introMessage: 'hello',
        timestamp: DateTime(2026, 1, 1),
      );

      final futures = Future.wait([
        repo.acceptConnectionRequest(req),
        repo.acceptConnectionRequest(req),
        repo.acceptConnectionRequest(reverseReq),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(rpcCalls, equals(1));

      rpcGate.complete();
      final results = await futures;
      expect(results, equals([matchId, matchId, matchId]));
      expect(rpcCalls, equals(1));
    });

    test('legacy fallback claims request before inserting intro message and skips duplicates', () async {
      bool requestPresent = true;
      final List<Map<String, dynamic>> storedMessages = [];
      int messagePostCount = 0;

      final client = _createClient(_MockHttpClient((req, body) async {
        if (req.url.path.endsWith('/rest/v1/rpc/accept_connection_request')) {
          return _jsonResponse(
            {
              'code': 'PGRST202',
              'message': 'Could not find the function public.accept_connection_request',
            },
            statusCode: 404,
          );
        }

        if (req.url.path.endsWith('/rest/v1/matches')) {
          final acceptHeader = req.headers['accept'] ?? '';
          final row = {'id': matchId};
          return _jsonResponse(
            acceptHeader.contains('vnd.pgrst.object+json') ? row : [row],
          );
        }

        if (req.url.path.endsWith('/rest/v1/connection_requests') &&
            req.method == 'DELETE') {
          final selectIdOnly = req.url.queryParameters['select'] == 'id';
          final acceptHeader = req.headers['accept'] ?? '';
          if (selectIdOnly && requestPresent) {
            requestPresent = false;
            final row = {'id': requestId};
            return _jsonResponse(
              acceptHeader.contains('vnd.pgrst.object+json') ? row : [row],
            );
          }
          requestPresent = false;
          if (acceptHeader.contains('vnd.pgrst.object+json')) {
            return http.Response(
              '',
              406,
              headers: {'content-type': 'application/json'},
            );
          }
          return _jsonResponse([]);
        }

        if (req.url.path.endsWith('/rest/v1/messages')) {
          if (req.method == 'GET') {
            return _jsonResponse(storedMessages);
          }
          if (req.method == 'POST') {
            messagePostCount++;
            final payload = jsonDecode(body) as Map<String, dynamic>;
            storedMessages.add({
              'id': 'msg-$messagePostCount',
              ...payload,
            });
            return _jsonResponse([], statusCode: 201);
          }
        }

        return _jsonResponse([]);
      }));

      // Two independent repositories simulate a cross-device / cross-flow race
      // without RPC deployed. Only the first claim should insert "hello".
      final repoA = InteractionRepository(client: client);
      final repoB = InteractionRepository(client: client);
      final req = MessageRequestModel(
        id: requestId,
        senderId: senderUid,
        receiverId: receiverUid,
        introMessage: 'hello',
        timestamp: DateTime(2026, 1, 1),
      );

      final resA = await repoA.acceptConnectionRequest(req);
      final resB = await repoB.acceptConnectionRequest(req);

      expect(resA, equals(matchId));
      expect(resB, equals(matchId));
      expect(messagePostCount, equals(1));
      expect(storedMessages.length, equals(1));
      expect(storedMessages.single['text'], equals('hello'));
    });

    test('legacy fallback skips inserting intro if matching recent intro message already exists', () async {
      int messagePostCount = 0;

      final client = _createClient(_MockHttpClient((req, body) async {
        if (req.url.path.endsWith('/rest/v1/rpc/accept_connection_request')) {
          return _jsonResponse({'code': 'PGRST202'}, statusCode: 404);
        }
        if (req.url.path.endsWith('/rest/v1/matches')) {
          final acceptHeader = req.headers['accept'] ?? '';
          final row = {'id': matchId};
          return _jsonResponse(
            acceptHeader.contains('vnd.pgrst.object+json') ? row : [row],
          );
        }
        if (req.url.path.endsWith('/rest/v1/connection_requests') &&
            req.method == 'DELETE') {
          final acceptHeader = req.headers['accept'] ?? '';
          final row = {'id': requestId};
          return _jsonResponse(
            acceptHeader.contains('vnd.pgrst.object+json') ? row : [row],
          );
        }
        if (req.url.path.endsWith('/rest/v1/messages')) {
          if (req.method == 'GET') {
            return _jsonResponse([
              {
                'id': 'existing-msg-1',
                'sender_id': senderUid,
                'text': 'hello',
                'created_at': DateTime.now().toUtc().toIso8601String(),
              },
            ]);
          }
          if (req.method == 'POST') {
            messagePostCount++;
            return _jsonResponse([], statusCode: 201);
          }
        }
        return _jsonResponse([]);
      }));

      final repo = InteractionRepository(client: client);
      final res = await repo.acceptConnectionRequest(
        MessageRequestModel(
          id: requestId,
          senderId: senderUid,
          receiverId: receiverUid,
          introMessage: 'hello',
          timestamp: DateTime(2026, 1, 1),
        ),
      );

      expect(res, equals(matchId));
      expect(messagePostCount, equals(0));
    });
  });

  group('MessageRequestTile accept processing lock', () {
    testWidgets('ignores duplicate Accept taps while processing and re-enables on failure', (tester) async {
      final stubClient = _createClient(
        _MockHttpClient((_, _) async => _jsonResponse([])),
      );
      final fakeRepo = _FakeAcceptInteractionRepository(client: stubClient);
      final authRepo = _FakeAuthRepository(
        User(
          id: receiverUid,
          appMetadata: const {'provider': 'email'},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        ),
        client: stubClient,
      );
      final peerUser = UserModel(
        uid: senderUid,
        name: 'Aarav',
        age: 25,
        bio: 'Coffee & code',
        gender: 'Male',
        interests: const ['Coffee'],
        profilePictures: const [],
        profilePicture: '',
        isGhostMode: false,
        lastActive: DateTime(2026, 1, 1),
        isProfileCompleted: true,
      );
      final request = MessageRequestModel(
        id: requestId,
        senderId: senderUid,
        receiverId: receiverUid,
        introMessage: 'hello',
        timestamp: DateTime(2026, 1, 1),
      );

      final firstAttempt = Completer<String>();
      int attempt = 0;
      fakeRepo.onAccept = (_) {
        attempt++;
        if (attempt == 1) return firstAttempt.future;
        return Future.value(matchId);
      };

      final acceptedMatches = <String>[];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(authRepo),
            interactionRepositoryProvider.overrideWithValue(fakeRepo),
            userProfileProvider(senderUid).overrideWith((_) async => peerUser),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: MessageRequestTile(
                request: request,
                theme: AppTheme.darkTheme,
                onShowProfile: (_, _) {},
                onAccepted: (mId, _) => acceptedMatches.add(mId),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Accept'), findsOneWidget);

      // Tap Accept rapidly twice before first future resolves.
      await tester.tap(find.text('Accept'));
      await tester.pump();
      expect(find.text('Accepting...'), findsOneWidget);

      await tester.tap(find.text('Accepting...'), warnIfMissed: false);
      await tester.pump();
      expect(fakeRepo.acceptCallCount, equals(1));

      // First attempt fails -> button unlocks so user can retry.
      firstAttempt.complete('');
      await tester.pumpAndSettle();
      expect(acceptedMatches, isEmpty);
      expect(find.text('Accept'), findsOneWidget);

      // Second tap succeeds once and stays locked while transitioning.
      await tester.tap(find.text('Accept'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(fakeRepo.acceptCallCount, equals(2));
      expect(acceptedMatches, equals([matchId]));
      expect(find.text('Accepting...'), findsOneWidget);

      await tester.tap(find.text('Accepting...'), warnIfMissed: false);
      await tester.pump();
      expect(fakeRepo.acceptCallCount, equals(2));
      await tester.pump(const Duration(milliseconds: 150));
    });
  });
}
