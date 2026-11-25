import 'dart:async';

import 'package:aroundu/core/services/location_service.dart';
import 'package:aroundu/features/admin/presentation/controllers/admin_controller.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/auth/presentation/screens/email_verification_screen.dart';
import 'package:aroundu/features/chat/data/models/proximity_room_model.dart';
import 'package:aroundu/features/chat/presentation/controllers/proximity_rooms_controller.dart';
import 'package:aroundu/features/connections/data/models/interaction_model.dart';
import 'package:aroundu/features/connections/data/models/message_request_model.dart';
import 'package:aroundu/features/connections/data/repositories/interaction_repository.dart';
import 'package:aroundu/features/connections/presentation/screens/inbox_screen.dart';
import 'package:aroundu/features/connections/presentation/screens/main_layout.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
import 'package:aroundu/features/discovery/data/repositories/discovery_repository.dart';
import 'package:aroundu/features/discovery/data/repositories/user_repository.dart';
import 'package:aroundu/features/discovery/presentation/screens/radar_screen.dart';
import 'package:aroundu/features/discovery/presentation/widgets/profile_reel_page.dart';
import 'package:aroundu/features/onboarding/presentation/screens/location_permission_screen.dart';
import 'package:aroundu/features/onboarding/presentation/screens/profile_setup_screen.dart';
import 'package:aroundu/features/safety/data/repositories/block_service.dart';
import 'package:aroundu/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;

class _FakeAuthRepository implements AuthRepository {
  User? _currentUser;

  _FakeAuthRepository(this._currentUser);

  void setUser(User? user) => _currentUser = user;

  @override
  User? get currentUser => _currentUser;

  @override
  bool get isGoogleUser => false;

  @override
  bool get isAppleUser => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDiscoveryRepository implements DiscoveryRepository {
  final List<NearbyUser> users;

  _FakeDiscoveryRepository([this.users = const []]);

  @override
  Future<void> updateLastActive(String uid) async {}

  @override
  Future<void> updateUserLocation({
    required String uid,
    required double latitude,
    required double longitude,
  }) async {}

  @override
  Stream<List<NearbyUser>> getRawNearbyUsersStream({
    required String currentUserId,
    required Position currentPosition,
  }) =>
      Stream.value(users);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUserRepository implements UserRepository {
  final UserModel? currentProfile;
  final Map<String, UserModel?> peers;

  _FakeUserRepository({this.currentProfile, this.peers = const {}});

  @override
  Future<UserModel?> getUserProfile(
    String uid, {
    bool forceServer = false,
    String? currentUserId,
    bool throwOnError = false,
  }) async {
    if (uid == currentProfile?.uid) return currentProfile;
    return peers[uid];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final verifiedCompletedUser = User(
    id: 'user-1',
    appMetadata: const {'provider': 'email'},
    userMetadata: const {'profile_completed': true, 'name': 'Test User'},
    aud: 'authenticated',
    email: 'test@example.com',
    emailConfirmedAt: '2026-01-01T00:00:00Z',
    createdAt: '2026-01-01T00:00:00Z',
  );

  final verifiedIncompleteUser = User(
    id: 'user-2',
    appMetadata: const {'provider': 'email'},
    userMetadata: const {},
    aud: 'authenticated',
    email: 'new@example.com',
    emailConfirmedAt: '2026-01-01T00:00:00Z',
    createdAt: '2026-01-01T00:00:00Z',
  );

  final unverifiedUser = User(
    id: 'user-3',
    appMetadata: const {'provider': 'email'},
    userMetadata: const {},
    aud: 'authenticated',
    email: 'unverified@example.com',
    emailConfirmedAt: null,
    createdAt: '2026-01-01T00:00:00Z',
  );

  final bannedUser = User(
    id: 'user-4',
    appMetadata: const {'provider': 'email'},
    userMetadata: const {'profile_completed': true},
    aud: 'authenticated',
    email: 'banned@example.com',
    emailConfirmedAt: '2026-01-01T00:00:00Z',
    createdAt: '2026-01-01T00:00:00Z',
  );

  final completedProfile = UserModel(
    uid: 'user-1',
    name: 'Test User',
    bio: 'Hi there',
    age: 24,
    profilePictures: const [],
    isGhostMode: false,
    lastActive: DateTime(2026, 1, 1),
    isProfileCompleted: true,
    location: const {
      'latitude': 28.6139,
      'longitude': 77.2090,
      'geopoint': {'latitude': 28.6139, 'longitude': 77.2090},
    },
  );

  final incompleteProfile = UserModel(
    uid: 'user-2',
    name: '',
    bio: '',
    profilePictures: const [],
    isGhostMode: false,
    lastActive: DateTime(2026, 1, 1),
    isProfileCompleted: false,
  );

  final bannedProfile = UserModel(
    uid: 'user-4',
    name: 'Banned User',
    bio: '',
    profilePictures: const [],
    isGhostMode: true,
    lastActive: DateTime(2026, 1, 1),
    isBanned: true,
    isProfileCompleted: true,
  );

  final peerUser = UserModel(
    uid: 'peer-1',
    name: 'Peer User',
    bio: 'Coffee & code',
    age: 25,
    interests: const ['Music', 'Tech'],
    profilePictures: const [],
    isGhostMode: false,
    lastActive: DateTime(2026, 1, 1),
    isProfileCompleted: true,
  );

  List<Override> commonOverrides(
    _FakeAuthRepository auth,
    UserModel? profile,
    String uid, {
    bool locationOk = true,
    List<MatchModel> matches = const [],
    List<ProximityRoomModel> rooms = const [],
  }) {
    return [
      authRepositoryProvider.overrideWith((ref) => auth),
      userRepositoryProvider.overrideWith(
        (ref) => _FakeUserRepository(
          currentProfile: profile,
          peers: {'peer-1': peerUser},
        ),
      ),
      discoveryRepositoryProvider.overrideWith(
        (ref) => _FakeDiscoveryRepository([
          NearbyUser(user: peerUser, distanceInMeters: 120),
        ]),
      ),
      locationPermissionAndServiceStatusProvider.overrideWith((ref) async => locationOk),
      userPositionProvider.overrideWith(
        (ref) => Stream.value(
          Position(
            latitude: 28.6139,
            longitude: 77.2090,
            timestamp: DateTime(2026, 1, 1),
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
      proximityRoomsProvider.overrideWith((ref) => Stream.value(rooms)),
      isAdminProvider.overrideWith((ref) async => false),
      matchesStreamProvider(currentUserId: uid)
          .overrideWith((ref) => Stream.value(matches)),
      connectionRequestsStreamProvider(currentUserId: uid)
          .overrideWith((ref) => Stream.value(const <MessageRequestModel>[])),
      receivedLikesStreamProvider(currentUserId: uid)
          .overrideWith((ref) => Stream.value(const <InteractionModel>[])),
      sentLikesStreamProvider(currentUserId: uid)
          .overrideWith((ref) => Stream.value(const <InteractionModel>[])),
      blockedUsersStreamProvider(currentUserId: uid)
          .overrideWith((ref) => Stream.value(const <String>[])),
    ];
  }

  testWidgets('OnboardingRouter transitions cleanly on login (desktop)', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final authStream = StreamController<User?>.broadcast();
    final fakeAuth = _FakeAuthRepository(null);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...commonOverrides(
            fakeAuth,
            completedProfile,
            'user-1',
            matches: [
              MatchModel(
                id: 'match-uuid-1',
                user1Id: 'peer-1',
                user2Id: 'user-1',
                userIds: const ['peer-1', 'user-1'],
                timestamp: DateTime(2026, 1, 1),
              ),
            ],
            rooms: [
              ProximityRoomModel(
                id: 'room-1',
                name: 'Campus Cafe',
                creatorId: 'peer-1',
                location: const {'latitude': 28.6139, 'longitude': 77.2090},
                radiusInMeters: 250,
                createdAt: DateTime(2026, 1, 1),
              ),
            ],
          ),
          authStateChangesProvider.overrideWith((ref) => authStream.stream),
        ],
        child: const MyApp(),
      ),
    );
    authStream.add(null);
    await tester.pump();
    await tester.pump();

    fakeAuth.setUser(verifiedCompletedUser);
    authStream.add(verifiedCompletedUser);
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.byType(MainLayout), findsOneWidget);
    expect(find.byType(RadarScreen), findsOneWidget);
    expect(find.byType(InboxScreen, skipOffstage: false), findsNWidgets(2));
    expect(find.byType(ProfileReelPage, skipOffstage: false), findsOneWidget);
    await authStream.close();
  });

  testWidgets('OnboardingRouter transitions cleanly on login (mobile)', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final authStream = StreamController<User?>.broadcast();
    final fakeAuth = _FakeAuthRepository(null);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...commonOverrides(fakeAuth, completedProfile, 'user-1'),
          authStateChangesProvider.overrideWith((ref) => authStream.stream),
        ],
        child: const MyApp(),
      ),
    );
    authStream.add(null);
    await tester.pump();
    await tester.pump();

    fakeAuth.setUser(verifiedCompletedUser);
    authStream.add(verifiedCompletedUser);
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.byType(MainLayout), findsOneWidget);
    expect(find.byType(ProfileReelPage), findsOneWidget);
    await authStream.close();
  });

  testWidgets('OnboardingRouter renders ProfileSetupScreen for incomplete user', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final fakeAuth = _FakeAuthRepository(verifiedIncompleteUser);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...commonOverrides(fakeAuth, incompleteProfile, 'user-2', locationOk: false),
          authStateChangesProvider.overrideWith((ref) => Stream.value(verifiedIncompleteUser)),
        ],
        child: const MyApp(),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(ProfileSetupScreen), findsOneWidget);
  });

  testWidgets('OnboardingRouter renders LocationPermissionScreen when location missing', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final fakeAuth = _FakeAuthRepository(verifiedCompletedUser);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...commonOverrides(fakeAuth, completedProfile, 'user-1', locationOk: false),
          authStateChangesProvider.overrideWith((ref) => Stream.value(verifiedCompletedUser)),
        ],
        child: const MyApp(),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(LocationPermissionScreen), findsOneWidget);
  });

  testWidgets('OnboardingRouter renders EmailVerificationScreen and AccountRestrictedScreen', (tester) async {
    final fakeAuthUnverified = _FakeAuthRepository(unverifiedUser);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...commonOverrides(fakeAuthUnverified, null, 'user-3', locationOk: false),
          authStateChangesProvider.overrideWith((ref) => Stream.value(unverifiedUser)),
        ],
        child: const MyApp(),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(EmailVerificationScreen), findsOneWidget);

    final fakeAuthBanned = _FakeAuthRepository(bannedUser);
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('banned_scope'),
        overrides: [
          ...commonOverrides(fakeAuthBanned, bannedProfile, 'user-4', locationOk: false),
          authStateChangesProvider.overrideWith((ref) => Stream.value(bannedUser)),
        ],
        child: const MyApp(),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(AccountRestrictedScreen), findsOneWidget);
  });

  testWidgets('Desktop 1280x800 renders ProfileSetupScreen, LocationPermissionScreen, and Admin MainLayout cleanly', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final fakeAuthIncomplete = _FakeAuthRepository(verifiedIncompleteUser);
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('desktop_profile_setup'),
        overrides: [
          ...commonOverrides(fakeAuthIncomplete, incompleteProfile, 'user-2', locationOk: false),
          authStateChangesProvider.overrideWith((ref) => Stream.value(verifiedIncompleteUser)),
        ],
        child: const MyApp(),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull);
    expect(find.byType(ProfileSetupScreen), findsOneWidget);

    final fakeAuthLoc = _FakeAuthRepository(verifiedCompletedUser);
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('desktop_location_perm'),
        overrides: [
          ...commonOverrides(fakeAuthLoc, completedProfile, 'user-1', locationOk: false),
          authStateChangesProvider.overrideWith((ref) => Stream.value(verifiedCompletedUser)),
        ],
        child: const MyApp(),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull);
    expect(find.byType(LocationPermissionScreen), findsOneWidget);

    final fakeAuthAdmin = _FakeAuthRepository(verifiedCompletedUser);
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('desktop_admin_main'),
        overrides: [
          ...commonOverrides(fakeAuthAdmin, completedProfile, 'user-1', locationOk: true),
          isAdminProvider.overrideWith((ref) async => true),
          authStateChangesProvider.overrideWith((ref) => Stream.value(verifiedCompletedUser)),
        ],
        child: const MyApp(),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull);
    expect(find.byType(MainLayout), findsOneWidget);
  });
}
