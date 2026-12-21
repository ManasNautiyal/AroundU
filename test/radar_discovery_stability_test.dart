import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/services/location_service.dart';
import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/core/utils/scoped_realtime_stream.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/chat/data/models/proximity_room_model.dart';
import 'package:aroundu/features/chat/presentation/controllers/proximity_rooms_controller.dart';
import 'package:aroundu/features/connections/data/repositories/interaction_repository.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
import 'package:aroundu/features/discovery/data/repositories/discovery_repository.dart';
import 'package:aroundu/features/discovery/presentation/controllers/discovery_providers.dart';
import 'package:aroundu/features/discovery/presentation/screens/radar_screen.dart';

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository(this._user, {required SupabaseClient client})
    : super(client: client);

  final User _user;

  @override
  User? get currentUser => _user;
}

class _FakeInteractionRepository extends InteractionRepository {
  _FakeInteractionRepository({required SupabaseClient client})
    : super(client: client);
}

class _VisibleGhostController extends GhostModeController {
  @override
  bool build() => false;
}

class _SlowColdStartLocationService extends LocationService {
  _SlowColdStartLocationService(this._warmPos, this._currentCompleter);

  final Position _warmPos;
  final Completer<Position> _currentCompleter;
  int getCurrentPositionCalls = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position?> getLastKnownPosition() async => _warmPos;

  @override
  Future<Position?> getFastInitialPosition() async => _warmPos;

  @override
  Future<Position> getCurrentPosition() {
    getCurrentPositionCalls++;
    return _currentCompleter.future;
  }

  @override
  Stream<Position> getPositionStream() => const Stream.empty();
}

Position _pos(double lat, double lng) => Position(
  longitude: lng,
  latitude: lat,
  timestamp: DateTime(2026, 1, 1),
  accuracy: 10.0,
  altitude: 0.0,
  altitudeAccuracy: 1.0,
  heading: 0.0,
  headingAccuracy: 1.0,
  speed: 0.0,
  speedAccuracy: 1.0,
);

NearbyUser _nearby(String uid, String name, double distance) => NearbyUser(
  user: UserModel(
    uid: uid,
    name: name,
    age: 24,
    bio: 'Nearby bio',
    gender: 'Female',
    profilePictures: const [],
    profilePicture: '',
    isGhostMode: false,
    lastActive: DateTime(2026, 1, 1),
    isProfileCompleted: true,
  ),
  distanceInMeters: distance,
);

void main() {
  test(
    'lifecyclePollingStream keeps last value on error when keepLastValueOnError is true',
    () async {
      int attempt = 0;
      final trigger = StreamController<void>.broadcast();
      final stream = lifecyclePollingStream<List<String>>(
        interval: const Duration(minutes: 5),
        debounce: const Duration(milliseconds: 10),
        refreshTrigger: trigger.stream,
        keepLastValueOnError: true,
        fetch: () async {
          attempt++;
          if (attempt == 1) return const ['Maya'];
          throw Exception('Transient timeout');
        },
        onErrorValue: () => const [],
      );

      final emitted = <List<String>>[];
      final sub = stream.listen(emitted.add);
      await Future.delayed(const Duration(milliseconds: 30));
      expect(emitted.last, equals(['Maya']));

      trigger.add(null);
      await Future.delayed(const Duration(milliseconds: 40));
      expect(emitted.last, equals(['Maya']));

      await sub.cancel();
      await trigger.close();
    },
  );

  test('PositionStabilizer ignores alternating distant fixes', () {
    final a = _pos(12.9716, 77.5946);
    final b = _pos(12.9875, 77.5946); // ~1.77 km away
    final stabilizer = PositionStabilizer()..seed(a);

    expect(stabilizer.add(b), isNull);
    expect(stabilizer.add(a), isNotNull);
    expect(stabilizer.add(b), isNull);
    expect(stabilizer.add(a), isNotNull);
    expect(
      Geolocator.distanceBetween(
        stabilizer.stablePosition!.latitude,
        stabilizer.stablePosition!.longitude,
        a.latitude,
        a.longitude,
      ),
      lessThan(10),
    );
  });

  test('PositionStabilizer accepts a repeated new position', () {
    final a = _pos(12.9716, 77.5946);
    final b = _pos(12.9875, 77.5946);
    final stabilizer = PositionStabilizer()..seed(a);

    expect(stabilizer.add(b), isNull);
    expect(stabilizer.add(b), isNull);
    expect(stabilizer.add(b), isNotNull);
    expect(stabilizer.stablePosition!.latitude, closeTo(b.latitude, 0.00001));
  });

  test('PositionStabilizer accepts a clearly more accurate fix at once', () {
    Position withAccuracy(double lat, double accuracy) => Position(
      longitude: 77.5946,
      latitude: lat,
      timestamp: DateTime(2026, 1, 1),
      accuracy: accuracy,
      altitude: 0.0,
      altitudeAccuracy: 1.0,
      heading: 0.0,
      headingAccuracy: 1.0,
      speed: 0.0,
      speedAccuracy: 1.0,
    );
    final coarse = withAccuracy(12.9716, 1200);
    final precise = withAccuracy(12.9875, 30);
    final stabilizer = PositionStabilizer()..seed(coarse);

    expect(stabilizer.add(precise), isNotNull);
    expect(
      stabilizer.stablePosition!.latitude,
      closeTo(precise.latitude, 0.00001),
    );
  });

  test(
    'userPositionProvider yields fast warm position before getCurrentPosition completes',
    () async {
      final warm = _pos(12.9716, 77.5946);
      final slowFix = Completer<Position>();
      final fakeLoc = _SlowColdStartLocationService(warm, slowFix);

      final container = ProviderContainer(
        overrides: [
          locationServiceProvider.overrideWithValue(fakeLoc),
          locationPermissionAndServiceStatusProvider.overrideWith(
            (ref) async => true,
          ),
        ],
      );
      addTearDown(() {
        if (!slowFix.isCompleted) {
          slowFix.complete(warm);
        }
        container.dispose();
      });

      final completer = Completer<Position>();
      final sub = container.listen<AsyncValue<Position>>(userPositionProvider, (
        _,
        next,
      ) {
        if (next.hasValue && !completer.isCompleted) {
          completer.complete(next.value!);
        }
      }, fireImmediately: true);
      addTearDown(sub.close);

      final pos = await completer.future;
      await Future<void>.delayed(Duration.zero);
      // Warm start must complete before slowFix resolves.
      expect(slowFix.isCompleted, isFalse);
      expect(pos.latitude, warm.latitude);
      expect(fakeLoc.getCurrentPositionCalls, 1);
    },
  );

  testWidgets(
    'RadarScreen shows Scanning only initially and preserves loaded profiles & page index on resume/refresh',
    (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final user = User(
        id: 'u-self',
        appMetadata: const {'provider': 'email'},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      final locService = _SlowColdStartLocationService(
        _pos(12.9716, 77.5946),
        Completer<Position>()..complete(_pos(12.9716, 77.5946)),
      );

      final nearbyNotifier = StateProvider<AsyncValue<List<NearbyUser>>>(
        (ref) => const AsyncLoading(),
      );
      int permissionBuilds = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(
              _FakeAuthRepository(user, client: client),
            ),
            interactionRepositoryProvider.overrideWithValue(
              _FakeInteractionRepository(client: client),
            ),
            locationServiceProvider.overrideWithValue(locService),
            locationPermissionAndServiceStatusProvider.overrideWith((
              ref,
            ) async {
              permissionBuilds++;
              return true;
            }),
            ghostModeControllerProvider.overrideWith(
              () => _VisibleGhostController(),
            ),
            proximityRoomsProvider.overrideWith(
              (ref) => Stream.value(const <ProximityRoomModel>[]),
            ),
            sentLikesStreamProvider(
              currentUserId: 'u-self',
            ).overrideWith((ref) => Stream.value(const [])),
            matchesStreamProvider(
              currentUserId: 'u-self',
            ).overrideWith((ref) => Stream.value(const [])),
            connectionRequestsStreamProvider(
              currentUserId: 'u-self',
            ).overrideWith((ref) => Stream.value(const [])),
            nearbyUsersProvider(
              currentUserId: 'u-self',
            ).overrideWith((ref) => ref.watch(nearbyNotifier)),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const RadarScreen(),
          ),
        ),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(RadarScreen)),
      );
      // Mirror OnboardingRouter having already resolved permission status.
      await container.read(locationPermissionAndServiceStatusProvider.future);
      expect(permissionBuilds, 1);

      // 1. Initial startup before any data has loaded shows Scanning state.
      await tester.pump();
      expect(find.text('Scanning for people nearby'), findsOneWidget);

      // 2. Profiles load -> user scrolls to the 2nd profile ("Noah").
      container.read(nearbyNotifier.notifier).state = AsyncData([
        _nearby('u-1', 'Maya', 110),
        _nearby('u-2', 'Noah', 180),
      ]);
      await tester.pump();
      expect(find.text('Scanning for people nearby'), findsNothing);
      // Name now appears in the deck header (and its swipe hint).
      expect(find.textContaining('Maya'), findsWidgets);

      await tester.drag(find.byType(PageView).first, const Offset(0, -600));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Noah'), findsWidgets);

      // 3. App resumes from background -> permission still ok, must NOT reset page or flash Scanning.
      final buildsBeforeResume = permissionBuilds;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(permissionBuilds, buildsBeforeResume);
      expect(find.text('Scanning for people nearby'), findsNothing);
      expect(find.textContaining('Noah'), findsWidgets);

      // 4. Temporary AsyncLoading refresh after profiles loaded -> keeps Noah visible silently!
      container.read(nearbyNotifier.notifier).state = const AsyncLoading();
      await tester.pump();
      expect(find.text('Scanning for people nearby'), findsNothing);
      expect(find.textContaining('Noah'), findsWidgets);
    },
  );
}
