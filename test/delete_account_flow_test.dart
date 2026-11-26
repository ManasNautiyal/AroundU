import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;

import 'package:aroundu/main.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/connections/data/models/interaction_model.dart';
import 'package:aroundu/features/connections/data/repositories/interaction_repository.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
import 'package:aroundu/features/discovery/data/repositories/user_repository.dart';
import 'package:aroundu/features/settings/presentation/screens/settings_screen.dart';

class _TestAuthRepository extends AuthRepository {
  _TestAuthRepository({
    required SupabaseClient client,
    required this.initialUser,
  }) : super(client: client);

  final User initialUser;
  final _authController = StreamController<User?>.broadcast();
  User? _current;
  bool deleteCalled = false;
  bool reauthCalled = false;

  @override
  User? get currentUser => _current ??= initialUser;

  @override
  Stream<User?> get authStateChanges async* {
    yield _current ??= initialUser;
    yield* _authController.stream;
  }

  @override
  Future<void> reauthenticateWithPassword(String password) async {
    reauthCalled = true;
    if (password != 'Password123') {
      throw AuthException('Incorrect password. Please try again.');
    }
  }

  @override
  Future<void> deleteCurrentUser() async {
    deleteCalled = true;
    // Simulate real sign-out unmounting SettingsScreen mid-deletion.
    _current = null;
    _authController.add(null);
  }

  Future<void> dispose() => _authController.close();
}

class _NoOpUserRepository extends UserRepository {
  _NoOpUserRepository({required super.client});

  @override
  Future<void> deleteUserStorageData(String uid) async {}

  @override
  Future<UserModel?> getUserProfile(
    String uid, {
    bool forceServer = false,
    String? currentUserId,
    bool throwOnError = false,
  }) async {
    return UserModel(
      uid: uid,
      name: 'Alice',
      bio: 'Hello',
      profilePictures: const [],
      isGhostMode: false,
      lastActive: DateTime(2026, 1, 1),
      isProfileCompleted: true,
    );
  }
}

class _NoOpInteractionRepository extends InteractionRepository {
  _NoOpInteractionRepository({required super.client});

  @override
  Stream<List<InteractionModel>> getReceivedLikesStream(String userId) =>
      Stream.value(const []);

  @override
  Stream<List<InteractionModel>> getSentLikesStream(String userId) =>
      Stream.value(const []);

  @override
  Future<void> removeAllUserLikesAndLiked(String userId) async {}
}

Future<_TestAuthRepository> _pumpDeleteAccountApp(
  WidgetTester tester, {
  required User user,
}) async {
  final client = SupabaseClient(
    'https://example.supabase.co',
    'test-anon-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  final authRepo = _TestAuthRepository(client: client, initialUser: user);
  addTearDown(authRepo.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(authRepo),
        userRepositoryProvider.overrideWithValue(
          _NoOpUserRepository(client: client),
        ),
        interactionRepositoryProvider.overrideWithValue(
          _NoOpInteractionRepository(client: client),
        ),
      ],
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
        home: StreamBuilder<User?>(
          stream: authRepo.authStateChanges,
          initialData: authRepo.currentUser,
          builder: (context, snapshot) {
            if (snapshot.data == null) {
              return const Scaffold(
                body: Center(child: Text('Signed Out View')),
              );
            }
            return const Scaffold(body: Center(child: SettingsScreen()));
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return authRepo;
}

void main() {
  testWidgets(
    'Multi-step Delete Account completes cleanly without false error after SettingsScreen unmounts',
    (tester) async {
      final authRepo = await _pumpDeleteAccountApp(
        tester,
        user: User(
          id: 'u-del',
          email: 'alice@gmail.com',
          appMetadata: const {'provider': 'email'},
          userMetadata: const {'profile_completed': true},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        ),
      );

      // Open Settings modal & trigger Delete Account.
      await tester.ensureVisible(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Delete Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Account'));
      await tester.pumpAndSettle();

      // Step 1 of 3: Initial confirmation & Ghost Mode tip.
      expect(find.text('Step 1 of 3'), findsOneWidget);
      expect(
        find.textContaining('Are you sure you want to delete your account?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Step 2 of 3: Reason selection & permanent deletion checkbox.
      expect(find.text('Step 2 of 3'), findsOneWidget);
      await tester.tap(find.text('Taking a break'));
      await tester.tap(
        find.textContaining('I understand this action is permanent'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Step 3 of 3: Password re-authentication.
      expect(find.text('Step 3 of 3'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('delete_account_password')),
        'Password123',
      );
      await tester.tap(find.text('Delete Forever'));
      await tester.pumpAndSettle();

      expect(authRepo.reauthCalled, isTrue);
      expect(authRepo.deleteCalled, isTrue);
      expect(find.text('Signed Out View'), findsOneWidget);
      expect(
        find.textContaining('Something went wrong while deleting your account'),
        findsNothing,
      );
      expect(
        find.text('Your account has been permanently deleted.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Multi-step Delete Account requires typing DELETE for Google OAuth accounts',
    (tester) async {
      final authRepo = await _pumpDeleteAccountApp(
        tester,
        user: User(
          id: 'u-google-del',
          email: 'oauth@gmail.com',
          appMetadata: const {'provider': 'google'},
          userMetadata: const {'profile_completed': true},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        ),
      );

      await tester.tap(find.byTooltip('Settings & Privacy'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Delete Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Account'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.textContaining('I understand this action is permanent'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Rejects confirmation until DELETE is entered.
      await tester.tap(find.text('Delete Forever'));
      await tester.pumpAndSettle();
      expect(
        find.text('Please type DELETE to confirm permanent deletion.'),
        findsOneWidget,
      );
      expect(authRepo.deleteCalled, isFalse);

      await tester.enterText(
        find.byKey(const ValueKey('delete_account_confirm_phrase')),
        'DELETE',
      );
      await tester.tap(find.text('Delete Forever'));
      await tester.pumpAndSettle();

      expect(authRepo.deleteCalled, isTrue);
      expect(find.text('Signed Out View'), findsOneWidget);
      expect(
        find.textContaining('Something went wrong while deleting your account'),
        findsNothing,
      );
      expect(
        find.text('Your account has been permanently deleted.'),
        findsOneWidget,
      );
    },
  );
}
