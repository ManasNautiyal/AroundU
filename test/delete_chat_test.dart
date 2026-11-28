import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/services/storage_service.dart';
import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/features/admin/data/repositories/admin_repository.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/chat/data/models/message_model.dart';
import 'package:aroundu/features/chat/data/repositories/chat_repository.dart';
import 'package:aroundu/features/chat/presentation/screens/chat_screen.dart';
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

http.Response _jsonResponse(Object body, {int statusCode = 200}) =>
    http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json'},
    );

class _RecordingStorageService extends StorageService {
  final List<String> deletedMatchMediaIds = [];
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

void main() {
  group('Delete chat & ban flag regression tests', () {
    test('InteractionRepository.deleteChat purges R2 media and deletes matches row', () async {
      final deletedPaths = <String>[];
      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.method == 'DELETE' && req.url.path.endsWith('/rest/v1/matches')) {
          deletedPaths.add('${req.url.path}?${req.url.query}');
          return _jsonResponse([]);
        }
        return _jsonResponse([]);
      }));
      final storage = _RecordingStorageService(client: client);
      final repo = InteractionRepository(client: client, storageService: storage);

      await repo.deleteChat(matchId: 'match-123');

      expect(storage.deletedMatchMediaIds, equals(['match-123']));
      expect(deletedPaths, hasLength(1));
      expect(deletedPaths.first, contains('id=eq.match-123'));
    });

    test('InteractionRepository.deleteChat still deletes matches row when R2 cleanup throws', () async {
      bool deletedMatchRow = false;
      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.method == 'DELETE' && req.url.path.endsWith('/rest/v1/matches')) {
          deletedMatchRow = true;
          return _jsonResponse([]);
        }
        return _jsonResponse([]);
      }));
      final storage = _RecordingStorageService(
        client: client,
        throwOnMatchMediaDelete: true,
      );
      final repo = InteractionRepository(client: client, storageService: storage);

      await repo.deleteChat(matchId: 'match-456');

      expect(storage.deletedMatchMediaIds, equals(['match-456']));
      expect(deletedMatchRow, isTrue);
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

      await tester.tap(find.byIcon(Icons.more_vert_rounded));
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
}
