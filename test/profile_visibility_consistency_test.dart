import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/features/connections/data/models/interaction_model.dart';
import 'package:aroundu/features/connections/presentation/screens/inbox_screen.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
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
  group('Profile lookup resilience & caching', () {
    test('userProfileProvider does not sticky-cache null across retries and caches non-null', () async {
      int rpcCalls = 0;
      bool returnEmpty = true;

      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.url.path.endsWith('/rest/v1/rpc/get_profiles_summary')) {
          rpcCalls++;
          if (returnEmpty) {
            return _jsonResponse([]);
          }
          return _jsonResponse([
            {
              'id': 'u-2',
              'name': 'Riya',
              'bio': 'Coffee lover',
              'profile_picture': '',
              'photos': <String>[],
              'is_ghost_mode': false,
              'is_deleted': false,
              'is_banned': false,
              'is_profile_completed': true,
              'last_active': '2026-11-28T07:00:00Z',
            },
          ]);
        }
        return _jsonResponse([]);
      }));

      final repo = UserRepository(client: client);
      final container = ProviderContainer(
        overrides: [
          userRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      // 1. Transient empty/null lookup should NOT stay pinned after listeners drop.
      final first = await container.read(userProfileProvider('u-2').future);
      expect(first, isNull);
      expect(rpcCalls, equals(1));

      // Allow autoDispose cleanup to run (since keepAlive was closed on null).
      await Future<void>.delayed(Duration.zero);

      // 2. Subsequent watch retries and loads the full profile.
      returnEmpty = false;
      final sub = container.listen(userProfileProvider('u-2'), (_, _) {});
      final second = await container.read(userProfileProvider('u-2').future);
      expect(second, isNotNull);
      expect(second!.name, equals('Riya'));
      expect(rpcCalls, equals(2));

      // 3. Non-null profile stays cached by keepAlive after unsubscribing.
      sub.close();
      await Future<void>.delayed(Duration.zero);
      final third = await container.read(userProfileProvider('u-2').future);
      expect(third?.name, equals('Riya'));
      expect(rpcCalls, equals(2));
    });

    test('getUsersByIds chunks >100 ids and preserves active profiles with empty names cleanly', () async {
      final requestedChunkSizes = <int>[];
      final client = _createClient(_MockHttpClient((req, body) async {
        if (req.url.path.endsWith('/rest/v1/rpc/get_profiles_summary')) {
          final parsed = jsonDecode(body) as Map<String, dynamic>;
          final ids = (parsed['p_user_ids'] as List).cast<String>();
          requestedChunkSizes.add(ids.length);
          final rows = ids
              .map(
                (id) => {
                  'id': id,
                  'name': id == 'u-0' ? '' : 'User $id',
                  'bio': '',
                  'profile_picture': '',
                  'photos': <String>[],
                  'is_ghost_mode': false,
                  'is_deleted': false,
                  'is_banned': false,
                  'is_profile_completed': true,
                  'last_active': '2026-11-28T07:00:00Z',
                },
              )
              .toList();
          return _jsonResponse(rows);
        }
        return _jsonResponse([]);
      }));

      final repo = UserRepository(client: client);
      final ids = List.generate(105, (i) => 'u-$i');
      final map = await repo.getUsersByIds(ids);

      expect(requestedChunkSizes, equals([100, 5]));
      expect(map.length, equals(105));
      expect(map['u-0']?.isAccountDeleted, isFalse);
      expect(map['u-0']?.displayName, equals('AroundU User'));
      expect(map['u-104']?.displayName, equals('User u-104'));
    });
  });

  group('MatchTile deleted vs unavailable account rendering', () {
    final match = MatchModel(
      id: 'match-1',
      user1Id: 'u-self',
      user2Id: 'u-peer',
      userIds: const ['u-self', 'u-peer'],
      timestamp: DateTime(2026, 11, 28),
      lastMessage: LastMessagePreview(
        text: 'hello',
        senderId: 'u-peer',
        timestamp: DateTime(2026, 11, 28, 12, 48),
        isRead: false,
      ),
    );

    testWidgets('shows neutral AroundU User fallback when profile lookup is null instead of Deleted User', (tester) async {
      UserModel? tappedTarget;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userProfileProvider('u-peer').overrideWith((_) async => null),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: MatchTile(
                connection: match,
                currentUserId: 'u-self',
                theme: AppTheme.darkTheme,
                onTap: (user) => tappedTarget = user,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AroundU User'), findsOneWidget);
      expect(find.text('Deleted User'), findsNothing);

      await tester.tap(find.text('AroundU User'));
      await tester.pump();
      expect(tappedTarget, isNotNull);
      expect(tappedTarget!.isAccountDeleted, isFalse);
    });

    testWidgets('still shows Deleted User only when backend explicitly flags isDeleted', (tester) async {
      final deletedPeer = UserModel(
        uid: 'u-peer',
        name: 'Deleted User',
        bio: '',
        profilePictures: const [],
        isGhostMode: true,
        lastActive: DateTime(2026, 11, 28),
        isDeleted: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userProfileProvider('u-peer').overrideWith((_) async => deletedPeer),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: MatchTile(
                connection: match,
                currentUserId: 'u-self',
                theme: AppTheme.darkTheme,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Deleted User'), findsOneWidget);
    });
  });
}
