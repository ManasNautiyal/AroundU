import 'dart:async';

import 'package:aroundu/core/services/location_service.dart';
import 'package:aroundu/core/services/storage_service.dart';
import 'package:aroundu/features/admin/presentation/controllers/admin_controller.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/auth/presentation/screens/email_verification_screen.dart';
import 'package:aroundu/features/auth/presentation/screens/login_screen.dart';
import 'package:aroundu/features/auth/presentation/screens/reset_password_screen.dart';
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
import 'package:aroundu/features/settings/presentation/screens/edit_profile_screen.dart';
import 'package:aroundu/features/safety/data/repositories/block_service.dart';
import 'package:aroundu/main.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;

class _FakeAuthRepository implements AuthRepository {
  static const _validPassword = 'OldPassword123';
  User? _currentUser;
  final AuthResponse? signUpResponse;
  String? lastUpdatedPassword;
  String? lastCurrentPassword;

  _FakeAuthRepository(this._currentUser, {this.signUpResponse});

  void setUser(User? user) => _currentUser = user;

  @override
  User? get currentUser => _currentUser;

  @override
  bool get isGoogleUser => false;

  @override
  bool get isAppleUser => false;

  @override
  Future<AuthResponse> signUp(
    String email,
    String password, {
    String? name,
  }) async {
    return signUpResponse ?? AuthResponse(user: _currentUser);
  }

  @override
  Future<void> updatePassword(
    String newPassword, {
    String? currentPassword,
  }) async {
    if (currentPassword != null && currentPassword != _validPassword) {
      throw AuthException('Current password is incorrect. Please try again.');
    }
    lastCurrentPassword = currentPassword;
    lastUpdatedPassword = newPassword;
  }

  bool resetPasswordShouldFail = false;
  String? lastResetEmail;

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (resetPasswordShouldFail) {
      throw AuthException('No account found with this email address.');
    }
    lastResetEmail = email;
  }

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
  }) => Stream.value(users);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUserRepository implements UserRepository {
  final UserModel? currentProfile;
  final Map<String, UserModel?> peers;
  final Future<void> Function()? onCreateProfile;
  final Object? profileError;

  _FakeUserRepository({
    this.currentProfile,
    this.peers = const {},
    this.onCreateProfile,
    this.profileError,
  });

  @override
  Future<UserModel?> getUserProfile(
    String uid, {
    bool forceServer = false,
    String? currentUserId,
    bool throwOnError = false,
  }) async {
    if (profileError != null) throw profileError!;
    if (uid == currentProfile?.uid) return currentProfile;
    return peers[uid];
  }

  @override
  Future<void> createUserProfile({
    required String uid,
    required String name,
    required String bio,
    String? profilePicture,
    List<String>? posts,
    List<String> profilePictures = const [],
    String? email,
    String? authProvider,
    Map<String, dynamic>? location,
    int? age,
    String? gender,
    List<String>? interests,
    String aboutMe = '',
    String promptQuestion = '',
    String promptAnswer = '',
    String favoriteSong = '',
    String favoriteMovie = '',
    String favoriteFood = '',
    String currently = '',
    String lookingFor = '',
    String occupation = '',
  }) async {
    if (onCreateProfile != null) {
      await onCreateProfile!();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStorageService implements StorageService {
  @override
  Future<UploadedProfileMedia> uploadProfileMedia({
    required String uid,
    String? profilePicture,
    List<String> posts = const [],
  }) async {
    final cleanPosts = posts.where((p) => p.trim().isNotEmpty).toList();
    return UploadedProfileMedia(
      profilePictureUrl: profilePicture,
      postUrls: cleanPosts,
      allPictures: [
        if (profilePicture != null && profilePicture.isNotEmpty)
          profilePicture,
        ...cleanPosts,
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLocationService implements LocationService {
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.denied;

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
    // Mandatory pictures: profile picture + at least one photo.
    profilePictures: const [
      'https://cdn.example.com/pfp.jpg',
      'https://cdn.example.com/post1.jpg',
    ],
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
    profilePictures: const [
      'https://cdn.example.com/pfp.jpg',
      'https://cdn.example.com/post1.jpg',
    ],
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
      locationPermissionAndServiceStatusProvider.overrideWith(
        (ref) async => locationOk,
      ),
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
      matchesStreamProvider(
        currentUserId: uid,
      ).overrideWith((ref) => Stream.value(matches)),
      connectionRequestsStreamProvider(
        currentUserId: uid,
      ).overrideWith((ref) => Stream.value(const <MessageRequestModel>[])),
      receivedLikesStreamProvider(
        currentUserId: uid,
      ).overrideWith((ref) => Stream.value(const <InteractionModel>[])),
      sentLikesStreamProvider(
        currentUserId: uid,
      ).overrideWith((ref) => Stream.value(const <InteractionModel>[])),
      blockedUsersStreamProvider(
        currentUserId: uid,
      ).overrideWith((ref) => Stream.value(const <String>[])),
    ];
  }

  testWidgets('OnboardingRouter transitions cleanly on login (desktop)', (
    tester,
  ) async {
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

  testWidgets('OnboardingRouter transitions cleanly on login (mobile)', (
    tester,
  ) async {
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
    for (final label in ['Discover', 'Chats', 'Connections', 'Profile']) {
      expect(
        find.descendant(
          of: find.byType(FBottomNavigationBar),
          matching: find.text(label),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(FBottomNavigationBar),
          matching: find.bySemanticsLabel(RegExp(label)),
        ),
        findsOneWidget,
      );
    }
    await authStream.close();
  });

  testWidgets(
    'OnboardingRouter renders ProfileSetupScreen for incomplete user',
    (tester) async {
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
            ...commonOverrides(
              fakeAuth,
              incompleteProfile,
              'user-2',
              locationOk: false,
            ),
            authStateChangesProvider.overrideWith(
              (ref) => Stream.value(verifiedIncompleteUser),
            ),
          ],
          child: const MyApp(),
        ),
      );
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(ProfileSetupScreen), findsOneWidget);
    },
  );

  testWidgets(
    'Already-registered completed account with only a profile picture (legacy) reaches MainLayout, not Create Profile',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // Legacy completed profile: profile completed earlier, but only a
      // profile picture and no separate post photo (pre-mandatory-photo
      // accounts). Signing in must not force account/profile creation again.
      final legacyProfile = completedProfile.copyWith(
        profilePictures: const ['https://cdn.example.com/pfp.jpg'],
        posts: const [],
      );
      expect(legacyProfile.hasMandatoryPhotos, isFalse);
      expect(legacyProfile.isProfileCompleted, isTrue);

      final fakeAuth = _FakeAuthRepository(verifiedCompletedUser);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...commonOverrides(fakeAuth, legacyProfile, 'user-1'),
            authStateChangesProvider.overrideWith(
              (ref) => Stream.value(verifiedCompletedUser),
            ),
          ],
          child: const MyApp(),
        ),
      );
      for (int i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);
      expect(find.byType(MainLayout), findsOneWidget);
      expect(find.byType(ProfileSetupScreen), findsNothing);
    },
  );

  testWidgets(
    'Profile fetch failure for signed-in user shows retry screen, not Create Profile',
    (tester) async {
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
            ...commonOverrides(fakeAuth, completedProfile, 'user-1'),
            userRepositoryProvider.overrideWith(
              (ref) => _FakeUserRepository(
                currentProfile: completedProfile,
                profileError: Exception('network down'),
              ),
            ),
            authStateChangesProvider.overrideWith(
              (ref) => Stream.value(verifiedCompletedUser),
            ),
          ],
          child: const MyApp(),
        ),
      );
      for (int i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(ProfileLoadErrorScreen), findsOneWidget);
      expect(find.byType(ProfileSetupScreen), findsNothing);
      expect(find.byType(MainLayout), findsNothing);
      expect(find.text('Try Again'), findsOneWidget);
    },
  );

  testWidgets(
    'ProfileSetupScreen seeds saved bio and age for an existing incomplete profile',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final existingProfile = incompleteProfile.copyWith(
        bio: 'Hello bio',
        age: 27,
        gender: 'female',
        interests: const ['Music'],
      );
      final fakeAuth = _FakeAuthRepository(verifiedIncompleteUser);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...commonOverrides(
              fakeAuth,
              existingProfile,
              'user-2',
              locationOk: false,
            ),
          ],
          child: const MaterialApp(home: ProfileSetupScreen()),
        ),
      );
      await tester.pumpAndSettle();

      bool editableTextIs(String text) => tester
          .widgetList<EditableText>(find.byType(EditableText))
          .any((w) => w.controller.text == text);
      expect(editableTextIs('Hello bio'), isTrue);
      expect(editableTextIs('27'), isTrue);
    },
  );

  testWidgets(
    'OnboardingRouter renders LocationPermissionScreen when location missing',
    (tester) async {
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
            ...commonOverrides(
              fakeAuth,
              completedProfile,
              'user-1',
              locationOk: false,
            ),
            authStateChangesProvider.overrideWith(
              (ref) => Stream.value(verifiedCompletedUser),
            ),
          ],
          child: const MyApp(),
        ),
      );
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(LocationPermissionScreen), findsOneWidget);
    },
  );

  testWidgets(
    'OnboardingRouter renders EmailVerificationScreen and AccountRestrictedScreen',
    (tester) async {
      final fakeAuthUnverified = _FakeAuthRepository(unverifiedUser);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...commonOverrides(
              fakeAuthUnverified,
              null,
              'user-3',
              locationOk: false,
            ),
            authStateChangesProvider.overrideWith(
              (ref) => Stream.value(unverifiedUser),
            ),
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
            ...commonOverrides(
              fakeAuthBanned,
              bannedProfile,
              'user-4',
              locationOk: false,
            ),
            authStateChangesProvider.overrideWith(
              (ref) => Stream.value(bannedUser),
            ),
          ],
          child: const MyApp(),
        ),
      );
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(AccountRestrictedScreen), findsOneWidget);
    },
  );

  testWidgets(
    'Desktop 1280x800 renders ProfileSetupScreen, LocationPermissionScreen, and Admin MainLayout cleanly',
    (tester) async {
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
            ...commonOverrides(
              fakeAuthIncomplete,
              incompleteProfile,
              'user-2',
              locationOk: false,
            ),
            authStateChangesProvider.overrideWith(
              (ref) => Stream.value(verifiedIncompleteUser),
            ),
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
            ...commonOverrides(
              fakeAuthLoc,
              completedProfile,
              'user-1',
              locationOk: false,
            ),
            authStateChangesProvider.overrideWith(
              (ref) => Stream.value(verifiedCompletedUser),
            ),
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
            ...commonOverrides(
              fakeAuthAdmin,
              completedProfile,
              'user-1',
              locationOk: true,
            ),
            isAdminProvider.overrideWith((ref) async => true),
            authStateChangesProvider.overrideWith(
              (ref) => Stream.value(verifiedCompletedUser),
            ),
          ],
          child: const MyApp(),
        ),
      );
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);
      expect(find.byType(MainLayout), findsOneWidget);
      Finder inSidebarText(String text) =>
          find.descendant(of: find.byType(FSidebar), matching: find.text(text));
      Finder inSidebarSemantics(String label) => find.descendant(
        of: find.byType(FSidebar),
        matching: find.bySemanticsLabel(label),
      );
      for (final label in [
        'Discover',
        'Chats',
        'Connections',
        'Profile',
        'Admin',
        'More',
      ]) {
        expect(inSidebarText(label), findsNothing);
        expect(inSidebarSemantics(label), findsOneWidget);
      }
      expect(inSidebarText('EXPLORE'), findsNothing);
      expect(inSidebarText('MANAGEMENT'), findsNothing);
    },
  );

  testWidgets(
    'EmailVerificationScreen uses link-only instructions without OTP input and returns to Sign In',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final fakeAuth = _FakeAuthRepository(
        null,
        signUpResponse: AuthResponse(user: unverifiedUser, session: null),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWith((ref) => fakeAuth)],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Verify minimal login layout: Google button above email form, no Apple button.
      final googleDy = tester.getCenter(find.text('Continue with Google')).dy;
      final emailDy = tester
          .getCenter(find.byKey(const ValueKey('signin_email')))
          .dy;
      expect(googleDy, lessThan(emailDy));
      expect(find.text('Continue with Apple'), findsNothing);

      // Switch to Sign Up mode.
      final toggleToSignUpFinder = find.textContaining(
        'No account?',
        findRichText: true,
      );
      await tester.ensureVisible(toggleToSignUpFinder);
      await tester.tap(toggleToSignUpFinder);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('signup_name')),
        'Alice',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signup_email')),
        'alice@gmail.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signup_password')),
        'Password123',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signup_confirmpassword')),
        'Password123',
      );

      await tester.ensureVisible(find.widgetWithText(FButton, 'Sign Up'));
      await tester.tap(find.widgetWithText(FButton, 'Sign Up'));
      await tester.pumpAndSettle();

      // Verify EmailVerificationScreen is displayed with link-only guidance and NO OTP/code field.
      expect(find.byType(EmailVerificationScreen), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Enter verification code'), findsNothing);
      expect(find.text('Verify Code'), findsNothing);
      expect(find.text('Check your inbox'), findsOneWidget);
      expect(find.textContaining('alice@gmail.com'), findsOneWidget);
      expect(find.textContaining('no code needed'), findsOneWidget);
      expect(find.text("I've Verified, Sign In"), findsOneWidget);
      expect(find.textContaining('Resend in '), findsOneWidget);

      // Tapping "I've Verified, Sign In" returns to LoginScreen in Sign In mode.
      await tester.ensureVisible(find.text("I've Verified, Sign In"));
      await tester.tap(find.text("I've Verified, Sign In"));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(EmailVerificationScreen), findsNothing);
      expect(find.text('Sign in to AroundU'), findsOneWidget);
      expect(find.widgetWithText(FButton, 'Sign In'), findsOneWidget);
    },
  );

  testWidgets(
    'ProfileSetupScreen and EditProfileScreen validate age range 13 to 100',
    (tester) async {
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
            ...commonOverrides(
              fakeAuth,
              incompleteProfile,
              'user-2',
              locationOk: false,
            ),
          ],
          child: const MaterialApp(home: ProfileSetupScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(FTextFormField, 'Name *'),
        'Sam',
      );
      final setupAgeField = find.widgetWithText(FTextFormField, 'Age');
      await tester.ensureVisible(setupAgeField);
      await tester.enterText(setupAgeField, '12');
      await tester.tap(find.text('Next Step'));
      await tester.pumpAndSettle();
      expect(find.text('Must be 13+'), findsOneWidget);

      ScaffoldMessenger.of(
        tester.element(find.byType(ProfileSetupScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();

      await tester.enterText(setupAgeField, '101');
      await tester.tap(find.text('Next Step'));
      await tester.pumpAndSettle();
      expect(find.text('Invalid age'), findsOneWidget);

      ScaffoldMessenger.of(
        tester.element(find.byType(ProfileSetupScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();

      await tester.enterText(setupAgeField, '13');
      await tester.tap(find.text('Next Step'));
      await tester.pumpAndSettle();
      expect(find.text('Must be 13+'), findsNothing);
      expect(find.text('Step 2 of 3'), findsOneWidget);

      final fakeAuthCompleted = _FakeAuthRepository(verifiedCompletedUser);
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('edit_profile_age_scope'),
          overrides: [
            ...commonOverrides(fakeAuthCompleted, completedProfile, 'user-1'),
          ],
          child: const MaterialApp(home: EditProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final editAgeField = find.widgetWithText(FTextFormField, 'Age');
      await tester.ensureVisible(editAgeField);
      await tester.enterText(editAgeField, '12');
      await tester.ensureVisible(find.text('Save Profile'));
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      expect(find.text('13-100'), findsOneWidget);

      await tester.ensureVisible(editAgeField);
      await tester.enterText(editAgeField, '100');
      final editForm = tester.widget<Form>(find.byType(Form));
      expect(
        (editForm.key as GlobalKey<FormState>).currentState!.validate(),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(find.text('13-100'), findsNothing);
    },
  );

  testWidgets(
    'ProfileSetupScreen shows descriptive progress text while profile is being created',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final createCompleter = Completer<void>();
      final fakeAuth = _FakeAuthRepository(verifiedIncompleteUser);
      // Mandatory pictures are seeded from the existing profile so the
      // Finish Profile flow can proceed (PFP + at least one photo).
      final seededProfile = incompleteProfile.copyWith(
        profilePictures: const [
          'https://cdn.example.com/pfp.jpg',
          'https://cdn.example.com/post1.jpg',
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...commonOverrides(
              fakeAuth,
              seededProfile,
              'user-2',
              locationOk: false,
            ),
            userRepositoryProvider.overrideWith(
              (ref) => _FakeUserRepository(
                currentProfile: seededProfile,
                onCreateProfile: () => createCompleter.future,
              ),
            ),
            storageServiceProvider.overrideWith((ref) => _FakeStorageService()),
            locationServiceProvider.overrideWith(
              (ref) => _FakeLocationService(),
            ),
          ],
          child: const MaterialApp(home: ProfileSetupScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(FTextFormField, 'Name *'),
        'Sam',
      );
      await tester.tap(find.text('Next Step'));
      await tester.pumpAndSettle();

      // Step 2 of 3 is the optional “Make it yours” page — advance again
      // to reach the pictures page where Finish Profile lives.
      expect(find.text('Step 2 of 3'), findsOneWidget);
      await tester.tap(find.text('Next Step'));
      await tester.pumpAndSettle();

      expect(find.text('Finish Profile'), findsOneWidget);
      await tester.tap(find.text('Finish Profile'));
      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(tester.takeException(), isNull);
      expect(find.text('Creating your profile…'), findsOneWidget);
      expect(find.text('Saving your profile…'), findsOneWidget);
      expect(find.textContaining('Setting up your account.'), findsOneWidget);

      createCompleter.complete();
      await tester.pumpAndSettle();
      expect(find.text('Profile Created!'), findsOneWidget);
    },
  );

  testWidgets(
    'Change Password requires verifying current password while password recovery skips it',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final fakeAuth = _FakeAuthRepository(verifiedCompletedUser);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWith((ref) => fakeAuth)],
          child: const MaterialApp(home: ResetPasswordScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Change Password'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('change_password_current')),
        findsOneWidget,
      );

      // Submitting without current password shows required validation error.
      await tester.enterText(
        find.byKey(const ValueKey('change_password_new')),
        'NewPass123',
      );
      await tester.enterText(
        find.byKey(const ValueKey('change_password_confirm')),
        'NewPass123',
      );
      await tester.ensureVisible(find.text('Update Password'));
      await tester.tap(find.text('Update Password'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter your current password'), findsOneWidget);

      // Wrong current password surfaces error and keeps screen open.
      await tester.enterText(
        find.byKey(const ValueKey('change_password_current')),
        'WrongPass123',
      );
      await tester.ensureVisible(find.text('Update Password'));
      await tester.tap(find.text('Update Password'));
      await tester.pumpAndSettle();
      expect(
        find.text('Current password is incorrect. Please try again.'),
        findsWidgets,
      );
      expect(fakeAuth.lastUpdatedPassword, isNull);

      ScaffoldMessenger.of(
        tester.element(find.byType(ResetPasswordScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();

      // Matching current and new password is rejected before network call.
      await tester.enterText(
        find.byKey(const ValueKey('change_password_current')),
        'OldPassword123',
      );
      await tester.enterText(
        find.byKey(const ValueKey('change_password_new')),
        'OldPassword123',
      );
      await tester.enterText(
        find.byKey(const ValueKey('change_password_confirm')),
        'OldPassword123',
      );
      await tester.ensureVisible(find.text('Update Password'));
      await tester.tap(find.text('Update Password'));
      await tester.pumpAndSettle();
      expect(
        find.text('New password must be different from your current password.'),
        findsOneWidget,
      );

      // Valid current password + valid new password succeeds.
      await tester.enterText(
        find.byKey(const ValueKey('change_password_new')),
        'FreshPass123',
      );
      await tester.enterText(
        find.byKey(const ValueKey('change_password_confirm')),
        'FreshPass123',
      );
      await tester.ensureVisible(find.text('Update Password'));
      await tester.tap(find.text('Update Password'));
      await tester.pumpAndSettle();
      expect(fakeAuth.lastCurrentPassword, equals('OldPassword123'));
      expect(fakeAuth.lastUpdatedPassword, equals('FreshPass123'));

      // Password recovery mode does not ask for current password.
      final fakeRecoveryAuth = _FakeAuthRepository(verifiedCompletedUser);
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('recovery_scope'),
          overrides: [
            authRepositoryProvider.overrideWith((ref) => fakeRecoveryAuth),
          ],
          child: const MaterialApp(
            home: ResetPasswordScreen(isFromRecovery: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Set New Password'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('change_password_current')),
        findsNothing,
      );
      await tester.enterText(
        find.byKey(const ValueKey('change_password_new')),
        'RecoveredPass123',
      );
      await tester.enterText(
        find.byKey(const ValueKey('change_password_confirm')),
        'RecoveredPass123',
      );
      await tester.ensureVisible(find.text('Update Password'));
      await tester.tap(find.text('Update Password'));
      await tester.pumpAndSettle();
      expect(fakeRecoveryAuth.lastCurrentPassword, isNull);
      expect(fakeRecoveryAuth.lastUpdatedPassword, equals('RecoveredPass123'));
    },
  );

  testWidgets(
    'Forgot Password bottom sheet opens, validates, submits, and dismisses cleanly without framework errors',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final fakeAuth = _FakeAuthRepository(null);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWith((ref) => fakeAuth)],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Open Forgot Password sheet, focus text field, simulate keyboard inset, and dismiss by tapping scrim.
      await tester.tap(find.text('Reset password'));
      await tester.pumpAndSettle();
      expect(find.text('Reset Password'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(FTextFormField, 'Email Address').last,
        'alice@gmail.com',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();

      await tester.tapAt(const Offset(20, 20));
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Reset Password'), findsNothing);

      // 2. Re-open Forgot Password sheet, test failure error, then submit valid email successfully.
      fakeAuth.resetPasswordShouldFail = true;
      await tester.tap(find.text('Reset password'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(FTextFormField, 'Email Address').last,
        'alice@gmail.com',
      );
      await tester.tap(find.text('Send Reset Link'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Reset Password'), findsOneWidget);
      expect(
        find.text('No account found with this email address.'),
        findsOneWidget,
      );

      fakeAuth.resetPasswordShouldFail = false;
      await tester.tap(find.text('Send Reset Link'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(fakeAuth.lastResetEmail, equals('alice@gmail.com'));
      expect(find.text('Reset Password'), findsNothing);
      expect(
        find.text('Password reset link sent to alice@gmail.com!'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 3));
    },
  );
}
