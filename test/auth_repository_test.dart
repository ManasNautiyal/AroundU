import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';

void main() {
  group('AuthRepository Exceptions', () {
    test('RequiresRecentLoginException formats message correctly', () {
      const ex = RequiresRecentLoginException('password');
      expect(ex.providerId, equals('password'));
      expect(
        ex.toString(),
        equals('For security reasons, please re-authenticate before deleting your account.'),
      );
    });

    test('AuthException formats message correctly', () {
      final ex = AuthException('Invalid credentials.');
      expect(ex.toString(), equals('Invalid credentials.'));
    });

    test('EmailNotConfirmedException extends AuthException with actionable message', () {
      final ex = EmailNotConfirmedException();
      expect(ex, isA<AuthException>());
      expect(ex.message, contains('verify your email'));
      expect(ex.message, contains('verification link'));
      expect(ex.message, isNot(contains('6-digit')));
    });

    test('Conflict exception messages are clear and actionable', () {
      final googleConflictEx = AuthException(
        'An account already exists with this email address using email and password. Please sign in with your email and password.',
      );
      expect(googleConflictEx.message, contains('Please sign in with your email and password'));

      final emailConflictEx = AuthException(
        'This account was created with Google. Please sign in using Google.',
      );
      expect(emailConflictEx.message, contains('Please sign in using Google'));

      final signUpGoogleEx = AuthException(
        'An account already exists with Google for this email address. Please sign in with Google.',
      );
      expect(signUpGoogleEx.message, contains('Please sign in with Google'));
    });

    test('Password complexity validation enforces lowercase, uppercase, and digits', () {
      // Empty or null
      expect(AuthRepository.validatePassword(null), contains('Please enter your password'));
      expect(AuthRepository.validatePassword(''), contains('Please enter your password'));

      // Too short (< 6)
      expect(AuthRepository.validatePassword('Ab1'), contains('at least 6 characters'));

      // No lowercase
      expect(AuthRepository.validatePassword('ABCDEF123'), contains('lowercase letter'));

      // No uppercase
      expect(AuthRepository.validatePassword('abcdef123'), contains('uppercase letter'));

      // No number
      expect(AuthRepository.validatePassword('Abcdefgh'), contains('number'));

      // Valid password with lowercase, uppercase, and digits
      expect(AuthRepository.validatePassword('ValidPass123'), isNull);
      expect(AuthRepository.validatePassword('Secret9'), isNull);
    });
  });

  group('AuthRepository Email Bounce Guards', () {
    late AuthRepository repo;

    setUp(() {
      AuthRepository.clearCooldownCache();
      final dummyClient = SupabaseClient(
        'https://lmbilqgougwqazkdsxaq.supabase.co',
        'dummy-anon-key',
      );
      repo = AuthRepository(
        client: dummyClient,
        emailDeliverabilityChecker: (email) async {
          if (email.endsWith('@example.com') || email.endsWith('@gmial.com')) {
            return 'Blocked non-deliverable domain: $email';
          }
          return null;
        },
      );
    });

    test('signUp blocks test/typo/non-deliverable emails before contacting Supabase', () async {
      await expectLater(
        repo.signUp('user@example.com', 'ValidPass123'),
        throwsA(isA<AuthException>().having(
          (e) => e.message,
          'message',
          contains('Blocked non-deliverable domain'),
        )),
      );

      await expectLater(
        repo.signUp('user@gmial.com', 'ValidPass123'),
        throwsA(isA<AuthException>().having(
          (e) => e.message,
          'message',
          contains('Blocked non-deliverable domain'),
        )),
      );
    });

    test('sendPasswordResetEmail blocks non-deliverable emails before contacting Supabase', () async {
      await expectLater(
        repo.sendPasswordResetEmail('user@example.com'),
        throwsA(isA<AuthException>().having(
          (e) => e.message,
          'message',
          contains('Blocked non-deliverable domain'),
        )),
      );
    });

    test('resendSignupVerification blocks non-deliverable emails before contacting Supabase', () async {
      await expectLater(
        repo.resendSignupVerification('user@gmial.com'),
        throwsA(isA<AuthException>().having(
          (e) => e.message,
          'message',
          contains('Blocked non-deliverable domain'),
        )),
      );
    });

    test('signIn rejects invalid email format before contacting Supabase', () async {
      await expectLater(
        repo.signIn('not-an-email', 'ValidPass123'),
        throwsA(isA<AuthException>().having(
          (e) => e.message,
          'message',
          contains('valid email'),
        )),
      );
    });

    test('hasOAuthProvider detects google and apple across metadata and identities', () {
      final appleUser = User(
        id: 'u1',
        appMetadata: {'provider': 'apple'},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      expect(AuthRepository.hasOAuthProvider(appleUser, 'apple'), isTrue);
      expect(AuthRepository.hasOAuthProvider(appleUser, 'google'), isFalse);
      expect(appleUser.isOAuthUser, isTrue);

      final emailUser = User(
        id: 'u2',
        appMetadata: {'provider': 'email'},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      expect(emailUser.isOAuthUser, isFalse);
    });

    test('authStateChanges yields current null session without stalling', () async {
      await expectLater(repo.authStateChanges.first, completion(isNull));
    });

    test('updatePassword validates currentPassword when supplied', () async {
      await expectLater(
        repo.updatePassword('NewPass123', currentPassword: '   '),
        throwsA(isA<AuthException>().having(
          (e) => e.message,
          'message',
          contains('current password'),
        )),
      );

      await expectLater(
        repo.updatePassword('SamePass123', currentPassword: 'SamePass123'),
        throwsA(isA<AuthException>().having(
          (e) => e.message,
          'message',
          contains('different from your current password'),
        )),
      );
    });
  });
}
