import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/services/location_service.dart';
import 'package:aroundu/core/services/storage_service.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/chat/data/models/message_model.dart';
import 'package:aroundu/features/chat/data/models/proximity_room_model.dart';
import 'package:aroundu/features/chat/data/repositories/chat_repository.dart';
import 'package:aroundu/features/chat/presentation/screens/local_room_screen.dart';
import 'package:aroundu/features/safety/data/repositories/block_service.dart';

Position _pos(double lat, double lng) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime(2026, 1, 1),
  accuracy: 5.0,
  altitude: 0.0,
  altitudeAccuracy: 1.0,
  heading: 0.0,
  headingAccuracy: 1.0,
  speed: 0.0,
  speedAccuracy: 1.0,
);

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository({required SupabaseClient client, required this.uid})
    : super(client: client);

  final String uid;

  @override
  User? get currentUser => User(
    id: uid,
    email: '$uid@example.com',
    appMetadata: const {'provider': 'email'},
    userMetadata: const {},
    aud: 'authenticated',
    createdAt: '2026-01-01T00:00:00Z',
  );
}

class _FakeChatRepository extends ChatRepository {
  _FakeChatRepository({required SupabaseClient client})
    : super(client: client, storageService: StorageService());

  final _existsController = StreamController<bool>.broadcast();
  final List<String> deletedRoomIds = [];

  void emitRoomExists(bool exists) {
    if (!_existsController.isClosed) {
      _existsController.add(exists);
    }
  }

  @override
  Stream<List<MessageModel>> getProximityRoomMessagesStream(String roomId) =>
      Stream.value(const []);

  @override
  Stream<bool> watchProximityRoomExists(String roomId) async* {
    yield true;
    yield* _existsController.stream;
  }

  @override
  Future<void> deleteProximityRoom(String roomId) async {
    deletedRoomIds.add(roomId);
  }

  Future<void> dispose() => _existsController.close();
}

class _NoOpBlockService extends BlockService {
  _NoOpBlockService({required SupabaseClient client}) : super(client: client);

  @override
  Stream<List<String>> getBlockedUsersStream(String blockerId) =>
      Stream.value(const []);
}

Future<({_FakeChatRepository chatRepo, StreamController<Position> posController})>
_pumpLocalRoom(
  WidgetTester tester, {
  required String currentUid,
  required ProximityRoomModel room,
}) async {
  final client = SupabaseClient(
    'https://example.supabase.co',
    'test-anon-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  final chatRepo = _FakeChatRepository(client: client);
  final posController = StreamController<Position>.broadcast();
  addTearDown(chatRepo.dispose);
  addTearDown(posController.close);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(
          _FakeAuthRepository(client: client, uid: currentUid),
        ),
        chatRepositoryProvider.overrideWithValue(chatRepo),
        blockServiceProvider.overrideWithValue(_NoOpBlockService(client: client)),
        userPositionProvider.overrideWith((ref) async* {
          yield _pos(12.9716, 77.5946);
          yield* posController.stream;
        }),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => LocalRoomScreen(room: room),
                    ),
                  );
                },
                child: const Text('Enter Room'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Enter Room'));
  await tester.pumpAndSettle();

  return (chatRepo: chatRepo, posController: posController);
}

void main() {
  final studyRoom = ProximityRoomModel(
    id: 'room-1',
    name: 'Study Zone',
    creatorId: 'owner-1',
    location: const {'latitude': 12.9716, 'longitude': 77.5946},
    radiusInMeters: 200.0,
    createdAt: DateTime(2026, 1, 1),
  );

  testWidgets(
    'Deletes proximity room automatically when owner moves out of range',
    (tester) async {
      final harness = await _pumpLocalRoom(
        tester,
        currentUid: 'owner-1',
        room: studyRoom,
      );

      expect(find.text('Welcome to Study Zone'), findsOneWidget);
      expect(
        find.text('Anyone within 200m can chat here.\nSay hello first.'),
        findsOneWidget,
      );
      expect(find.textContaining('in real time'), findsNothing);

      // Move owner ~1.1 km north (well past 200m radius + 150m jitter buffer).
      harness.posController.add(_pos(12.9816, 77.5946));
      await tester.pumpAndSettle();

      expect(harness.chatRepo.deletedRoomIds, equals(['room-1']));
      expect(find.text('Enter Room'), findsOneWidget);
      expect(
        find.text('You left the area, so "Study Zone" closed.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Non-owner leaving range exits room without deleting it',
    (tester) async {
      final harness = await _pumpLocalRoom(
        tester,
        currentUid: 'guest-2',
        room: studyRoom,
      );

      expect(find.text('Welcome to Study Zone'), findsOneWidget);

      harness.posController.add(_pos(12.9816, 77.5946));
      await tester.pumpAndSettle();

      expect(harness.chatRepo.deletedRoomIds, isEmpty);
      expect(find.text('Enter Room'), findsOneWidget);
      expect(
        find.text('You moved out of range for this room.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Server-side room deletion closes LocalRoomScreen for active viewers',
    (tester) async {
      final harness = await _pumpLocalRoom(
        tester,
        currentUid: 'guest-2',
        room: studyRoom,
      );

      expect(find.text('Welcome to Study Zone'), findsOneWidget);

      // Simulate backend DB trigger deleting the proximity room row.
      harness.chatRepo.emitRoomExists(false);
      await tester.pumpAndSettle();

      expect(find.text('Enter Room'), findsOneWidget);
      expect(
        find.text('"Study Zone" closed because its owner left the area.'),
        findsOneWidget,
      );
    },
  );
}
