import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/services/location_service.dart';
import 'package:aroundu/core/services/storage_service.dart';
import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/chat/data/models/proximity_room_model.dart';
import 'package:aroundu/features/chat/data/repositories/chat_repository.dart';
import 'package:aroundu/features/chat/presentation/controllers/proximity_rooms_controller.dart';
import 'package:aroundu/features/chat/presentation/screens/chat_rooms_screen.dart';
import 'package:aroundu/features/chat/presentation/widgets/create_room_sheet.dart';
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

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository(this._user, {required SupabaseClient client})
      : super(client: client);

  final User _user;

  @override
  User? get currentUser => _user;
}

class _FakeChatRepository extends ChatRepository {
  _FakeChatRepository({
    required super.client,
    required super.storageService,
    this.activeCreatedRoom,
  });

  ProximityRoomModel? activeCreatedRoom;
  final List<String> deletedRoomIds = [];
  int createCalls = 0;

  @override
  Future<ProximityRoomModel?> getActiveCreatedRoom(String creatorId) async {
    if (activeCreatedRoom != null &&
        activeCreatedRoom!.creatorId == creatorId) {
      return activeCreatedRoom;
    }
    return null;
  }

  @override
  Future<void> createProximityRoom({
    required String name,
    String description = '',
    required String creatorId,
    required double latitude,
    required double longitude,
  }) async {
    createCalls++;
    if (activeCreatedRoom != null &&
        activeCreatedRoom!.creatorId == creatorId) {
      throw const ChatRoomLimitReachedException();
    }
    activeCreatedRoom = ProximityRoomModel(
      id: 'room-created',
      name: name,
      description: description,
      creatorId: creatorId,
      location: {'latitude': latitude, 'longitude': longitude},
      radiusInMeters: 500,
      createdAt: DateTime(2026, 12, 22),
    );
  }

  @override
  Future<void> deleteProximityRoom(String roomId) async {
    deletedRoomIds.add(roomId);
    if (activeCreatedRoom?.id == roomId) {
      activeCreatedRoom = null;
    }
  }
}

SupabaseClient _createStubClient([http.Client? httpClient]) => SupabaseClient(
      'https://example.supabase.co',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: httpClient,
    );

User _createTestUser([String uid = 'u-self']) => User(
      id: uid,
      appMetadata: const {'provider': 'email'},
      userMetadata: const {'profile_completed': true},
      aud: 'authenticated',
      createdAt: '2026-12-22T00:00:00Z',
    );

Position _testPosition() => Position(
      latitude: 12.9716,
      longitude: 77.5946,
      timestamp: DateTime(2026, 12, 22),
      accuracy: 5.0,
      altitude: 0.0,
      altitudeAccuracy: 1.0,
      heading: 0.0,
      headingAccuracy: 1.0,
      speed: 0.0,
      speedAccuracy: 1.0,
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'ChatRoomsScreen displays room description without location icon or "Chat room" label',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final client = _createStubClient();
      final roomWithDesc = ProximityRoomModel(
        id: 'room-1',
        name: 'home',
        description: 'Late night study & coffee',
        creatorId: 'u-peer',
        location: const {'latitude': 12.9716, 'longitude': 77.5946},
        radiusInMeters: 500,
        createdAt: DateTime(2026, 12, 22),
      );
      final roomWithoutDesc = ProximityRoomModel(
        id: 'room-2',
        name: 'quiet corner',
        description: '   ',
        creatorId: 'u-other',
        location: const {'latitude': 12.9716, 'longitude': 77.5946},
        radiusInMeters: 500,
        createdAt: DateTime(2026, 12, 22),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepository(_createTestUser(), client: client),
            ),
            blockedUsersStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value(const <String>[])),
            proximityRoomsProvider.overrideWith(
              (ref) => Stream.value([roomWithDesc, roomWithoutDesc]),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const ChatRoomsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('home'), findsOneWidget);
      expect(find.text('Late night study & coffee'), findsOneWidget);
      expect(find.text('quiet corner'), findsOneWidget);
      expect(find.text('Chat room'), findsNothing);
      expect(find.byIcon(FLucideIcons.mapPin), findsNothing);
    },
  );

  testWidgets(
    'ChatRoomsScreen blocks creating a second room when the user already has one',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final client = _createStubClient();
      final ownRoom = ProximityRoomModel(
        id: 'room-own',
        name: 'home',
        description: 'My room',
        creatorId: 'u-self',
        location: const {'latitude': 12.9716, 'longitude': 77.5946},
        radiusInMeters: 500,
        createdAt: DateTime(2026, 12, 22),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepository(_createTestUser(), client: client),
            ),
            blockedUsersStreamProvider(currentUserId: 'u-self')
                .overrideWith((ref) => Stream.value(const <String>[])),
            proximityRoomsProvider
                .overrideWith((ref) => Stream.value([ownRoom])),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const ChatRoomsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Create'));
      await tester.pumpAndSettle();

      expect(find.byType(CreateRoomSheet), findsNothing);
      expect(
        find.text(
          'You can only create 1 chat room at a time. Delete "home" first.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'CreateRoomSheet blocks creation when an active room exists and unlocks after deleting it',
    (tester) async {
      tester.view.physicalSize = const Size(430, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final client = _createStubClient();
      final existingRoom = ProximityRoomModel(
        id: 'room-own',
        name: 'home',
        description: 'Earlier room',
        creatorId: 'u-self',
        location: const {'latitude': 12.9716, 'longitude': 77.5946},
        radiusInMeters: 500,
        createdAt: DateTime(2026, 12, 22),
      );
      final chatRepo = _FakeChatRepository(
        client: client,
        storageService: StorageService(client: client),
        activeCreatedRoom: existingRoom,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepository(_createTestUser(), client: client),
            ),
            chatRepositoryProvider.overrideWithValue(chatRepo),
            proximityRoomsProvider.overrideWith((ref) => Stream.value(const [])),
            userPositionProvider.overrideWith(
              (ref) => Stream.value(_testPosition()),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: CreateRoomSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Room limit reached'), findsOneWidget);
      expect(
        find.text(
          'You can only create 1 chat room at a time. Delete "home" first.',
        ),
        findsOneWidget,
      );

      final createBtn = tester.widget<FButton>(
        find.widgetWithText(FButton, 'Create'),
      );
      expect(createBtn.onPress, isNull);

      // Delete existing room via the sheet action and confirm dialog.
      await tester.tap(find.text('Delete "home"'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(chatRepo.deletedRoomIds, equals(['room-own']));
      expect(find.text('Room limit reached'), findsNothing);
      final unlockedBtn = tester.widget<FButton>(
        find.widgetWithText(FButton, 'Create'),
      );
      expect(unlockedBtn.onPress, isNotNull);
    },
  );

  test(
    'ChatRepository.createProximityRoom maps 23505 / trigger limit error to ChatRoomLimitReachedException',
    () async {
      final client = _createStubClient(
        _MockHttpClient((req, body) async {
          if (req.url.path.endsWith('/rest/v1/proximity_rooms') &&
              req.method == 'POST') {
            return http.Response(
              jsonEncode({
                'code': '23505',
                'message':
                    'duplicate key value violates unique constraint "idx_proximity_rooms_one_per_creator"',
                'details': 'Key (creator_id)=(u-self) already exists.',
              }),
              409,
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
      final repo = ChatRepository(
        client: client,
        storageService: StorageService(client: client),
      );

      await expectLater(
        repo.createProximityRoom(
          name: 'Second Room',
          description: 'Should fail',
          creatorId: 'u-self',
          latitude: 12.9716,
          longitude: 77.5946,
        ),
        throwsA(isA<ChatRoomLimitReachedException>()),
      );
    },
  );
}
