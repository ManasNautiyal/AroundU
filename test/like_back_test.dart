import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/services/storage_service.dart';
import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/features/connections/data/models/interaction_model.dart';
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

http.Response _maybeSingleResponse(
  http.BaseRequest req,
  Map<String, dynamic>? row,
) {
  final acceptHeader = req.headers['accept'] ?? req.headers['Accept'] ?? '';
  if (acceptHeader.contains('vnd.pgrst.object+json')) {
    if (row == null) {
      return _jsonResponse(
        {'code': 'PGRST116', 'message': 'JSON object requested, multiple (or no) rows returned'},
        statusCode: 406,
      );
    }
    return _jsonResponse(row);
  }
  return _jsonResponse(row == null ? const [] : [row]);
}

void main() {
  group('Like-back RPC and ReceivedLikeTile regression tests', () {
    test('InteractionRepository.sendLike calls send_like_and_check_match RPC and notifies streams', () async {
      bool calledRpc = false;
      final client = _createClient(_MockHttpClient((req, body) async {
        if (req.url.path.endsWith('/rest/v1/rpc/send_like_and_check_match')) {
          calledRpc = true;
          final parsed = jsonDecode(body) as Map<String, dynamic>;
          expect(parsed['p_target_user_id'], equals('u-peer'));
          return _jsonResponse(true);
        }
        return _jsonResponse([]);
      }));
      final repo = InteractionRepository(
        client: client,
        storageService: StorageService(client: client),
      );

      final isMutual = await repo.sendLike(
        currentUserId: 'u-self',
        targetUserId: 'u-peer',
      );

      expect(calledRpc, isTrue);
      expect(isMutual, isTrue);
    });

    test('InteractionRepository.sendLike handles 23505 reversed-pair match error when like and match already exist', () async {
      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.url.path.endsWith('/rest/v1/rpc/send_like_and_check_match')) {
          return _jsonResponse(
            {
              'code': '23505',
              'message': 'duplicate key value violates unique constraint "unique_user_pairs_matches"',
            },
            statusCode: 409,
          );
        }
        if (req.url.path.endsWith('/rest/v1/likes')) {
          return _maybeSingleResponse(req, {'id': 'like-1'});
        }
        if (req.url.path.endsWith('/rest/v1/matches')) {
          return _maybeSingleResponse(req, {'id': 'match-1'});
        }
        return _jsonResponse([]);
      }));
      final repo = InteractionRepository(
        client: client,
        storageService: StorageService(client: client),
      );

      final isMutual = await repo.sendLike(
        currentUserId: 'u-self',
        targetUserId: 'u-peer',
      );

      expect(isMutual, isTrue);
    });

    test('InteractionRepository.sendLike legacy fallback uses ignore-duplicates without violating likes UPDATE RLS', () async {
      String? likesPreferHeader;
      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.url.path.endsWith('/rest/v1/rpc/send_like_and_check_match')) {
          return _jsonResponse(
            {
              'code': 'PGRST202',
              'message': 'Could not find the function public.send_like_and_check_match',
            },
            statusCode: 404,
          );
        }
        if (req.url.path.endsWith('/rest/v1/blocks')) {
          return _jsonResponse([]);
        }
        if (req.url.path.endsWith('/rest/v1/likes') && req.method == 'GET') {
          if (req.url.query.contains('sender_id=eq.u-self')) {
            return _maybeSingleResponse(req, null);
          }
          return _maybeSingleResponse(req, {'id': 'like-peer-to-self'});
        }
        if (req.url.path.endsWith('/rest/v1/likes') && req.method == 'POST') {
          likesPreferHeader = req.headers['Prefer'] ?? req.headers['prefer'];
          return _jsonResponse([
            {'id': 'like-self-to-peer'}
          ]);
        }
        if (req.url.path.endsWith('/rest/v1/matches') && req.method == 'GET') {
          return _maybeSingleResponse(req, {'id': 'existing-match-1'});
        }
        return _jsonResponse([]);
      }));
      final repo = InteractionRepository(
        client: client,
        storageService: StorageService(client: client),
      );

      final isMutual = await repo.sendLike(
        currentUserId: 'u-self',
        targetUserId: 'u-peer',
      );

      expect(isMutual, isTrue);
      expect(likesPreferHeader, contains('resolution=ignore-duplicates'));
    });

    testWidgets('ReceivedLikeTile Like Back shows match confirmation and no error message', (tester) async {
      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.url.path.endsWith('/rest/v1/rpc/send_like_and_check_match')) {
          return _jsonResponse(true);
        }
        return _jsonResponse([]);
      }));
      final repo = InteractionRepository(
        client: client,
        storageService: StorageService(client: client),
      );
      final sender = UserModel(
        uid: 'u-peer',
        name: 'Aarav',
        bio: 'Hi',
        profilePictures: const [],
        isGhostMode: false,
        lastActive: DateTime(2026, 11, 28),
      );
      final incomingLike = InteractionModel(
        id: 'like-1',
        senderId: 'u-peer',
        receiverId: 'u-self',
        type: InteractionType.like,
        timestamp: DateTime(2026, 11, 28, 12, 0),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            interactionRepositoryProvider.overrideWithValue(repo),
            userProfileProvider('u-peer').overrideWith((_) async => sender),
            sentLikesStreamProvider(currentUserId: 'u-self')
                .overrideWith((_) => Stream.value(const <InteractionModel>[])),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: ReceivedLikeTile(
                like: incomingLike,
                currentUserId: 'u-self',
                theme: AppTheme.darkTheme,
                onShowProfile: (_, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Like Back'), findsOneWidget);
      await tester.tap(find.text('Like Back'));
      await tester.pumpAndSettle();

      expect(find.text('You and Aarav matched!'), findsOneWidget);
      expect(find.text("Couldn't like Aarav. Please try again."), findsNothing);
    });
  });
}
