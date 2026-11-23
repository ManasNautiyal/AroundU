import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/services/notification_service.dart';

part 'auth_repository.g.dart';

class AuthException implements Exception {
  final String message;
  AuthException(this.message);

  @override
  String toString() => message;
}

class RequiresRecentLoginException implements Exception {
  final String providerId;
  const RequiresRecentLoginException([this.providerId = '']);

  @override
  String toString() =>
      'For security reasons, please re-authenticate before deleting your account.';
}

/// Compatibility extension so existing UI code (e.g. user.uid, user.emailVerified) continues to work.
extension SupabaseUserCompat on User {
  String get uid => id;
  bool get emailVerified => emailConfirmedAt != null;
  String? get displayName =>
      (userMetadata?['name'] as String?) ??
      (userMetadata?['full_name'] as String?);
  String? get photoURL =>
      (userMetadata?['avatar_url'] as String?) ??
      (userMetadata?['picture'] as String?);

  Future<void> reload() async {
    try {
      await SupabaseConfig.client.auth.getUser();
    } catch (_) {}
  }

  Future<void> sendEmailVerification() async {
    final userEmail = email;
    if (userEmail != null && userEmail.isNotEmpty) {
      await SupabaseConfig.client.auth.resend(
        type: OtpType.signup,
        email: userEmail,
      );
    }
  }

  List<dynamic> get providerData => [
        {'providerId': appMetadata['provider'] ?? 'password'}
      ];
}

class AuthRepository {
  final SupabaseClient _client;

  AuthRepository({SupabaseClient? client})
      : _client = client ?? SupabaseConfig.client;

  Stream<User?> get authStateChanges => _client.auth.onAuthStateChange.map(
        (data) => data.session?.user ?? _client.auth.currentUser,
      );

  User? get currentUser => _client.auth.currentUser;

  Future<AuthResponse> signIn(String email, String password) async {
    final cleanEmail = email.trim().toLowerCase();
    try {
      final response = await _client.auth.signInWithPassword(
        email: cleanEmail,
        password: password,
      );

      final user = response.user;
      if (user != null) {
        try {
          await _client.from('users').update({
            'last_active': DateTime.now().toIso8601String(),
          }).eq('id', user.id);
        } catch (_) {}
      }

      return response;
    } on AuthApiException catch (e) {
      throw AuthException(_getFriendlyErrorMessage(e.message));
    } catch (e) {
      if (e is AuthException) rethrow;
      throw AuthException(
        'Unable to sign in right now. Please check your connection and try again.',
      );
    }
  }

  Future<AuthResponse> signUp(
    String email,
    String password, {
    String? name,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final sanitizedName = name?.trim();
    try {
      final response = await _client.auth.signUp(
        email: cleanEmail,
        password: password,
        data: sanitizedName != null && sanitizedName.isNotEmpty
            ? {'name': sanitizedName}
            : null,
      );

      final newUser = response.user;
      if (newUser != null) {
        final profileName = (sanitizedName != null && sanitizedName.isNotEmpty)
            ? sanitizedName
            : (cleanEmail.contains('@')
                ? cleanEmail.split('@').first
                : 'AroundU User');

        try {
          await _client.from('users').upsert({
            'id': newUser.id,
            'email': cleanEmail,
            'name': profileName,
            'bio': '',
            'gender': 'other',
            'interests': <String>[],
            'photos': <String>[],
            'profile_picture': '',
            'is_ghost_mode': false,
            'discovery_radius': 5.0,
            'is_email_verified': newUser.emailConfirmedAt != null,
            'is_admin': false,
            'likes_count': 0,
            'last_active': DateTime.now().toIso8601String(),
            'created_at': DateTime.now().toIso8601String(),
          });
        } catch (e) {
          debugPrint('[AuthRepository] Profile table upsert warning: $e');
        }
      }

      return response;
    } on AuthApiException catch (e) {
      if (e.message.toLowerCase().contains('already registered') ||
          e.message.toLowerCase().contains('already in use')) {
        throw AuthException(
          'An account already exists with this email address. Please sign in.',
        );
      }
      throw AuthException(_getFriendlyErrorMessage(e.message));
    } catch (e) {
      if (e is AuthException) rethrow;
      throw AuthException(
        'Unable to create your account right now. Please check your connection and try again.',
      );
    }
  }

  Future<void> signOut() async {
    final user = currentUser;
    if (user != null) {
      try {
        await NotificationService.removeFcmToken(user.id)
            .timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    try {
      await _client.auth.signOut();
    } catch (e) {
      debugPrint('[AuthRepository] SignOut error: $e');
    }
  }

  String getPrimaryAuthProvider() {
    final user = currentUser;
    if (user == null) return '';
    return user.appMetadata['provider'] as String? ?? 'password';
  }

  Future<void> reauthenticateWithPassword(String password) async {
    final user = currentUser;
    final email = user?.email;
    if (user == null || email == null || email.isEmpty) {
      throw AuthException('No account email found for verification.');
    }
    try {
      await _client.auth.signInWithPassword(
        email: email,
        password: password,
      );
    } on AuthApiException catch (e) {
      if (e.message.toLowerCase().contains('invalid') ||
          e.message.toLowerCase().contains('credentials')) {
        throw AuthException('Incorrect password. Please try again.');
      }
      throw AuthException(_getFriendlyErrorMessage(e.message));
    } catch (e) {
      if (e is AuthException) rethrow;
      throw AuthException('Verification failed: $e');
    }
  }

  Future<void> reauthenticateWithGoogle() async {
    await signInWithGoogle();
  }

  Future<void> reauthenticateWithApple() async {
    await signInWithApple();
  }

  Future<void> deleteCurrentUser() async {
    final user = currentUser;
    if (user == null) {
      throw AuthException('No active user to delete.');
    }

    try {
      try {
        await NotificationService.removeFcmToken(user.id)
            .timeout(const Duration(seconds: 2));
      } catch (_) {}

      // Delete user's row from the database (cascades via ON DELETE CASCADE)
      await _client.from('users').delete().eq('id', user.id);

      // Sign out from Supabase
      await _client.auth.signOut();
    } catch (e) {
      debugPrint('[AuthRepository] Delete account warning: $e');
      throw AuthException(
        'Something went wrong while deleting your account. Please try again later.',
      );
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(email.trim().toLowerCase());
    } on AuthApiException catch (e) {
      throw AuthException(_getFriendlyErrorMessage(e.message));
    } catch (e) {
      throw AuthException(
        'Unable to send password reset email. Please try again later.',
      );
    }
  }

  static String _generateNonce([int length = 32]) {
    const charset =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(length, (_) => charset[random.nextInt(charset.length)])
        .join();
  }

  Future<bool> signInWithGoogle() async {
    try {
      if (kIsWeb) {
        return await _client.auth.signInWithOAuth(
          OAuthProvider.google,
        );
      }

      // 1. Try Native Google Sign-In on iOS & Android
      try {
        final GoogleSignIn googleSignIn = GoogleSignIn(
          serverClientId: SupabaseConfig.googleClientId,
          scopes: ['email', 'profile'],
        );
        final googleUser = await googleSignIn.signIn();
        if (googleUser == null) {
          return false; // User cancelled the account picker
        }
        final googleAuth = await googleUser.authentication;
        if (googleAuth.idToken != null) {
          final res = await _client.auth.signInWithIdToken(
            provider: OAuthProvider.google,
            idToken: googleAuth.idToken!,
            accessToken: googleAuth.accessToken,
          );
          return res.user != null;
        }
      } catch (nativeErr) {
        debugPrint(
          '[AuthRepository] Native Google sign-in fallback: $nativeErr',
        );
      }

      // 2. Fallback to Supabase OAuth browser flow with deep link redirect
      return await _client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: 'aroundu://login-callback',
      );
    } on AuthApiException catch (e) {
      throw AuthException(_getFriendlyErrorMessage(e.message));
    } catch (e) {
      if (e is AuthException) rethrow;
      throw AuthException('Google sign-in could not be completed: $e');
    }
  }

  Future<bool> signInWithApple() async {
    try {
      if (kIsWeb) {
        return await _client.auth.signInWithOAuth(
          OAuthProvider.apple,
        );
      }

      // 1. Try Native Apple Sign-In on iOS / macOS
      if (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS) {
        try {
          final rawNonce = _generateNonce();
          final hashedNonce = sha256.convert(utf8.encode(rawNonce)).toString();

          final credential = await SignInWithApple.getAppleIDCredential(
            scopes: [
              AppleIDAuthorizationScopes.email,
              AppleIDAuthorizationScopes.fullName,
            ],
            nonce: hashedNonce,
          );

          if (credential.identityToken != null) {
            final res = await _client.auth.signInWithIdToken(
              provider: OAuthProvider.apple,
              idToken: credential.identityToken!,
              nonce: rawNonce,
            );
            return res.user != null;
          }
        } catch (nativeErr) {
          debugPrint(
            '[AuthRepository] Native Apple sign-in fallback: $nativeErr',
          );
        }
      }

      // 2. Fallback to Supabase OAuth flow with deep link redirect
      return await _client.auth.signInWithOAuth(
        OAuthProvider.apple,
        redirectTo: 'aroundu://login-callback',
      );
    } on AuthApiException catch (e) {
      throw AuthException(_getFriendlyErrorMessage(e.message));
    } catch (e) {
      if (e is AuthException) rethrow;
      throw AuthException('Apple sign-in could not be completed: $e');
    }
  }

  String _getFriendlyErrorMessage(String rawMessage) {
    final lower = rawMessage.toLowerCase();
    if (lower.contains('invalid login credentials') ||
        lower.contains('invalid grant')) {
      return 'Incorrect email or password. Please try again.';
    }
    if (lower.contains('user not found')) {
      return 'No account found with this email. Please check the email or sign up.';
    }
    if (lower.contains('already registered') ||
        lower.contains('already in use')) {
      return 'An account already exists with this email address.';
    }
    if (lower.contains('password should be at least')) {
      return 'The password is too weak. Please use at least 6 characters.';
    }
    if (lower.contains('rate limit') || lower.contains('too many requests')) {
      return 'Too many attempts. Please wait a moment and try again.';
    }
    return rawMessage.isNotEmpty ? rawMessage : 'An unexpected error occurred.';
  }
}

@riverpod
AuthRepository authRepository(AuthRepositoryRef ref) {
  return AuthRepository();
}

@riverpod
Stream<User?> authStateChanges(AuthStateChangesRef ref) {
  return ref.watch(authRepositoryProvider).authStateChanges;
}
