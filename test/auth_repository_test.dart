import 'package:flutter_test/flutter_test.dart';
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
  });
}
