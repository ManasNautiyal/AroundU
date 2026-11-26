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
import '../../../../core/utils/email_validator.dart';

part 'auth_repository.g.dart';

class AuthException implements Exception {
  final String message;
  AuthException(this.message);

  @override
  String toString() => message;
}

class EmailNotConfirmedException extends AuthException {
  EmailNotConfirmedException([
    super.message =
        'Please verify your email address before signing in. Click the verification link sent to your inbox or request a new one.',
  ]);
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

  bool get isOAuthUser =>
      AuthRepository.hasOAuthProvider(this, 'google') ||
      AuthRepository.hasOAuthProvider(this, 'apple');

  Future<void> reload() async {
    try {
      await SupabaseConfig.client.auth.getUser();
    } catch (_) {}
  }

  Future<void> sendEmailVerification() async {
    final userEmail = email?.trim().toLowerCase();
    if (userEmail == null || userEmail.isEmpty) {
      throw AuthException('No email address is associated with this account.');
    }
    final deliveryError = await EmailValidator.verifyDeliverable(userEmail);
    if (deliveryError != null) {
      throw AuthException(deliveryError);
    }
    await SupabaseConfig.client.auth.resend(
      type: OtpType.signup,
      email: userEmail,
    );
  }

  List<dynamic> get providerData => [
        {'providerId': appMetadata['provider'] ?? 'password'}
      ];
}

typedef EmailDeliverabilityChecker = Future<String?> Function(String email);

class AuthRepository {
  final SupabaseClient _client;
  final EmailDeliverabilityChecker _verifyEmailDeliverable;

  static const Duration emailActionCooldown = Duration(seconds: 60);
  static final Map<String, DateTime> _lastResetSentAt = {};

  AuthRepository({
    SupabaseClient? client,
    EmailDeliverabilityChecker? emailDeliverabilityChecker,
  })  : _client = client ?? SupabaseConfig.client,
        _verifyEmailDeliverable =
            emailDeliverabilityChecker ?? ((email) => EmailValidator.verifyDeliverable(email));

  /// Clears client-side password-reset cooldown state (intended for testing).
  @visibleForTesting
  static void clearCooldownCache() => _lastResetSentAt.clear();

  /// Validates password complexity: minimum 6 characters, lowercase letter, uppercase letter, and digit.
  /// Returns null if valid, or a descriptive error message if invalid.
  static String? validatePassword(String? password) {
    if (password == null || password.trim().isEmpty) {
      return 'Please enter your password';
    }
    final trimmed = password.trim();
    if (trimmed.length < 6) {
      return 'Password must be at least 6 characters long.';
    }
    if (!RegExp(r'[a-z]').hasMatch(trimmed)) {
      return 'Password must contain at least one lowercase letter.';
    }
    if (!RegExp(r'[A-Z]').hasMatch(trimmed)) {
      return 'Password must contain at least one uppercase letter.';
    }
    if (!RegExp(r'[0-9]').hasMatch(trimmed)) {
      return 'Password must contain at least one number.';
    }
    return null;
  }

  Stream<User?> get authStateChanges async* {
    yield _client.auth.currentUser;
    yield* _client.auth.onAuthStateChange.map(
      (data) => data.event == AuthChangeEvent.signedOut
          ? null
          : (data.session?.user ?? _client.auth.currentUser),
    );
  }

  User? get currentUser => _client.auth.currentUser;

  /// Returns the original registration provider for an email ('email', 'google', 'apple'),
  /// or null if no account exists with this email address.
  Future<String?> getAuthProviderForEmail(String email) async {
    final result = await _lookupAuthProvider(email);
    return result.provider;
  }

  Future<({String? provider, bool lookupSucceeded})> _lookupAuthProvider(
    String email,
  ) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty) return (provider: null, lookupSucceeded: true);
    try {
      final response = await _client.rpc(
        'get_auth_provider_for_email',
        params: {'lookup_email': cleanEmail},
      );
      if (response != null && response is String && response.isNotEmpty) {
        return (provider: response.toLowerCase(), lookupSucceeded: true);
      }
      return (provider: null, lookupSucceeded: true);
    } catch (e) {
      debugPrint('[AuthRepository] getAuthProviderForEmail error: $e');
      return (provider: null, lookupSucceeded: false);
    }
  }

  Future<AuthResponse> signIn(String email, String password) async {
    final cleanEmail = email.trim().toLowerCase();
    final formatError = EmailValidator.validateFormat(
      cleanEmail,
      checkTyposAndDisposable: false,
    );
    if (formatError != null) {
      throw AuthException(formatError);
    }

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
      final lower = e.message.toLowerCase();
      if (lower.contains('email not confirmed') ||
          lower.contains('not confirmed')) {
        throw EmailNotConfirmedException();
      }

      // Only pay the provider-lookup RPC cost when password login actually fails.
      final existingProvider = await getAuthProviderForEmail(cleanEmail);
      if (existingProvider == 'google') {
        throw AuthException(
          'This account was created with Google. Please sign in using Google.',
        );
      } else if (existingProvider == 'apple') {
        throw AuthException(
          'This account was created with Apple. Please sign in using Apple.',
        );
      } else if (existingProvider != null && existingProvider != 'email') {
        throw AuthException(
          'This account was created with $existingProvider. Please sign in using $existingProvider.',
        );
      }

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

    // Prevent sending Supabase confirmation emails to invalid, disposable, typo, or non-MX domains
    final emailError = await _verifyEmailDeliverable(cleanEmail);
    if (emailError != null) {
      throw AuthException(emailError);
    }

    // Enforce strong password requirements: min 6 chars, lowercase, uppercase, and digit
    final passwordError = validatePassword(password);
    if (passwordError != null) {
      throw AuthException(passwordError);
    }

    // Prevent duplicate registration or cross-provider conflict
    final existingProvider = await getAuthProviderForEmail(cleanEmail);
    if (existingProvider == 'google') {
      throw AuthException(
        'An account already exists with Google for this email address. Please sign in with Google.',
      );
    } else if (existingProvider == 'apple') {
      throw AuthException(
        'An account already exists with Apple for this email address. Please sign in with Apple.',
      );
    } else if (existingProvider == 'email') {
      throw AuthException(
        'An account already exists with this email address. Please sign in.',
      );
    }

    try {
      final response = await _client.auth.signUp(
        email: cleanEmail,
        password: password,
        data: sanitizedName != null && sanitizedName.isNotEmpty
            ? {'name': sanitizedName}
            : null,
      );

      final newUser = response.user;
      if (newUser != null && response.session != null) {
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
            'is_profile_completed': false,
            'is_ghost_mode': false,
            'discovery_radius': 5.0,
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
        final prov = await getAuthProviderForEmail(cleanEmail);
        if (prov == 'google') {
          throw AuthException(
            'An account already exists with Google for this email address. Please sign in with Google.',
          );
        } else if (prov == 'apple') {
          throw AuthException(
            'An account already exists with Apple for this email address. Please sign in with Apple.',
          );
        }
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

  static bool hasOAuthProvider(User? user, String providerName) {
    if (user == null) return false;
    final target = providerName.toLowerCase();

    final rawProvider =
        user.appMetadata['provider']?.toString().toLowerCase() ?? '';
    if (rawProvider.contains(target)) return true;

    final providersList = user.appMetadata['providers'];
    if (providersList is List &&
        providersList.any((p) => p.toString().toLowerCase().contains(target))) {
      return true;
    }

    if (user.identities != null) {
      for (final identity in user.identities!) {
        if (identity.provider.toLowerCase().contains(target)) {
          return true;
        }
      }
    }

    if (target == 'google') {
      final iss = user.userMetadata?['iss']?.toString().toLowerCase() ?? '';
      if (iss.contains('google')) return true;
    }

    return false;
  }

  bool get isGoogleUser => hasOAuthProvider(currentUser, 'google');

  bool get isAppleUser => hasOAuthProvider(currentUser, 'apple');

  String getPrimaryAuthProvider() {
    if (isGoogleUser) return 'google';
    if (isAppleUser) return 'apple';
    return 'email';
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

  Future<bool> reauthenticateWithGoogle() async {
    return await signInWithGoogle();
  }

  Future<bool> reauthenticateWithApple() async {
    return await signInWithApple();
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

      // Delete user's auth record atomically via RPC (cascades to public.users & all related data)
      try {
        await _client.rpc('delete_user_account');
      } catch (rpcErr) {
        debugPrint(
          '[AuthRepository] RPC delete_user_account warning: $rpcErr. Falling back to table delete.',
        );
        try {
          await _client
              .from('reports')
              .delete()
              .or('reporter_id.eq.${user.id},reported_user_id.eq.${user.id}');
        } catch (_) {}
        try {
          await _client
              .from('likes')
              .delete()
              .or('sender_id.eq.${user.id},receiver_id.eq.${user.id}');
        } catch (_) {}
        try {
          await _client
              .from('connection_requests')
              .delete()
              .or('sender_id.eq.${user.id},receiver_id.eq.${user.id}');
        } catch (_) {}
        try {
          await _client
              .from('messages')
              .delete()
              .eq('sender_id', user.id);
        } catch (_) {}
        try {
          await _client
              .from('matches')
              .delete()
              .or('user1_id.eq.${user.id},user2_id.eq.${user.id}');
        } catch (_) {}
        try {
          await _client
              .from('blocks')
              .delete()
              .or('blocker_id.eq.${user.id},blocked_id.eq.${user.id}');
        } catch (_) {}
        try {
          await _client
              .from('proximity_room_messages')
              .delete()
              .eq('sender_id', user.id);
        } catch (_) {}
        try {
          await _client
              .from('proximity_rooms')
              .delete()
              .eq('creator_id', user.id);
        } catch (_) {}
        try {
          await _client.from('users').delete().eq('id', user.id);
        } catch (_) {
          // If hard delete on table fails, scrub and deactivate account safely
          try {
            await _client.from('users').update({
              'name': 'Deleted User',
              'bio': 'This account has been deleted.',
              'photos': <String>[],
              'profile_picture': '',
              'is_ghost_mode': true,
              'is_deleted': true,
              'last_active': DateTime.now().toIso8601String(),
            }).eq('id', user.id);
          } catch (_) {}
        }
      }

      // Always sign out locally and clean up session safely
      try {
        await _client.auth.signOut(scope: SignOutScope.local);
      } catch (_) {
        try {
          await _client.auth.signOut();
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[AuthRepository] Delete account warning: $e');
      if (e is AuthException) rethrow;
      throw AuthException(
        'Something went wrong while deleting your account. Please try again later.',
      );
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    final cleanEmail = email.trim().toLowerCase();

    final emailError = await _verifyEmailDeliverable(cleanEmail);
    if (emailError != null) {
      throw AuthException(emailError);
    }

    final lastSent = _lastResetSentAt[cleanEmail];
    if (lastSent != null) {
      final elapsed = DateTime.now().difference(lastSent);
      if (elapsed < emailActionCooldown) {
        final remaining = (emailActionCooldown - elapsed).inSeconds.clamp(1, 60);
        throw AuthException(
          'Please wait ${remaining}s before requesting another password reset email.',
        );
      }
    }

    final lookup = await _lookupAuthProvider(cleanEmail);
    if (lookup.provider == 'google') {
      throw AuthException(
        'This account was created with Google. Please sign in using Google.',
      );
    } else if (lookup.provider == 'apple') {
      throw AuthException(
        'This account was created with Apple. Please sign in using Apple.',
      );
    } else if (lookup.lookupSucceeded && lookup.provider == null) {
      throw AuthException(
        'No account found with this email address. Please check for typos or sign up.',
      );
    }

    try {
      await _client.auth.resetPasswordForEmail(
        cleanEmail,
        redirectTo: kIsWeb ? null : 'aroundu://login-callback',
      );
      _lastResetSentAt[cleanEmail] = DateTime.now();
    } on AuthApiException catch (e) {
      throw AuthException(_getFriendlyErrorMessage(e.message));
    } catch (e) {
      if (e is AuthException) rethrow;
      throw AuthException(
        'Unable to send password reset email. Please try again later.',
      );
    }
  }

  /// Resends signup confirmation email after validating email format & domain MX records.
  Future<void> resendSignupVerification(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    final emailError = await _verifyEmailDeliverable(cleanEmail);
    if (emailError != null) {
      throw AuthException(emailError);
    }

    try {
      await _client.auth.resend(
        type: OtpType.signup,
        email: cleanEmail,
      );
    } on AuthApiException catch (e) {
      throw AuthException(_getFriendlyErrorMessage(e.message));
    } catch (e) {
      if (e is AuthException) rethrow;
      throw AuthException(
        'Could not resend verification email right now. Please wait a moment and try again.',
      );
    }
  }

  Future<void> updatePassword(
    String newPassword, {
    String? currentPassword,
  }) async {
    final trimmedCurrent = currentPassword?.trim();
    if (currentPassword != null && (trimmedCurrent == null || trimmedCurrent.isEmpty)) {
      throw AuthException('Please enter your current password.');
    }

    final passwordError = validatePassword(newPassword);
    if (passwordError != null) {
      throw AuthException(passwordError);
    }

    final trimmed = newPassword.trim();
    if (trimmedCurrent != null && trimmedCurrent == trimmed) {
      throw AuthException(
        'New password must be different from your current password.',
      );
    }

    if (trimmedCurrent != null) {
      try {
        await reauthenticateWithPassword(trimmedCurrent);
      } on AuthException catch (e) {
        if (e.message == 'Incorrect password. Please try again.') {
          throw AuthException(
            'Current password is incorrect. Please try again.',
          );
        }
        rethrow;
      }
    }

    try {
      await _client.auth.updateUser(
        UserAttributes(password: trimmed),
      );
    } on AuthApiException catch (e) {
      throw AuthException(_getFriendlyErrorMessage(e.message));
    } catch (e) {
      if (e is AuthException) rethrow;
      throw AuthException('Could not update password. Please try again.');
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
      // On Web, google_sign_in_web forbids serverClientId (throws AssertionError in debug)
      // and signIn() yields only an accessToken (idToken == null), forcing a double login
      // before Supabase OAuth anyway. Use Supabase OAuth directly on Web.
      if (kIsWeb) {
        return await _client.auth.signInWithOAuth(
          OAuthProvider.google,
          redirectTo: '${Uri.base.origin}/',
        );
      }

      // 1. Try native Google Sign-In with ID Token on Android & iOS
      try {
        final GoogleSignIn googleSignIn = GoogleSignIn(
          serverClientId: SupabaseConfig.googleClientId,
          scopes: ['email', 'profile'],
        );
        final googleUser = await googleSignIn.signIn();
        if (googleUser == null) {
          // User closed or cancelled the account picker
          return false;
        }

        // Cross-provider conflict prevention:
        // If the account was registered with email/password or another provider, block Google sign-in.
        final googleEmail = googleUser.email.trim().toLowerCase();
        if (googleEmail.isNotEmpty) {
          final existingProvider = await getAuthProviderForEmail(googleEmail);
          if (existingProvider != null && existingProvider != 'google') {
            await googleSignIn.signOut();
            if (existingProvider == 'email') {
              throw AuthException(
                'An account already exists with this email address using email and password. Please sign in with your email and password.',
              );
            } else if (existingProvider == 'apple') {
              throw AuthException(
                'An account already exists with this email address using Apple. Please sign in with Apple.',
              );
            } else {
              throw AuthException(
                'An account already exists with this email address using $existingProvider. Please sign in with $existingProvider.',
              );
            }
          }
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
      } catch (idTokenErr) {
        if (idTokenErr is AuthException) rethrow;
        debugPrint(
          '[AuthRepository] Google sign-in with ID Token fallback: $idTokenErr',
        );
      }

      // 2. Fallback to Supabase OAuth browser redirect flow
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
      // 1. Try Native Apple Sign-In on iOS / macOS
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS)) {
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

          if (credential.email != null && credential.email!.isNotEmpty) {
            final appleEmail = credential.email!.trim().toLowerCase();
            final existingProvider = await getAuthProviderForEmail(appleEmail);
            if (existingProvider != null && existingProvider != 'apple') {
              if (existingProvider == 'email') {
                throw AuthException(
                  'An account already exists with this email address using email and password. Please sign in with your email and password.',
                );
              } else if (existingProvider == 'google') {
                throw AuthException(
                  'An account already exists with this email address using Google. Please sign in with Google.',
                );
              } else {
                throw AuthException(
                  'An account already exists with this email address using $existingProvider. Please sign in with $existingProvider.',
                );
              }
            }
          }

          if (credential.identityToken != null) {
            final res = await _client.auth.signInWithIdToken(
              provider: OAuthProvider.apple,
              idToken: credential.identityToken!,
              nonce: rawNonce,
            );
            return res.user != null;
          }
        } catch (nativeErr) {
          if (nativeErr is AuthException) rethrow;
          debugPrint(
            '[AuthRepository] Native Apple sign-in fallback: $nativeErr',
          );
        }
      }

      // 2. Fallback to Supabase OAuth flow
      final redirectUrl = kIsWeb ? '${Uri.base.origin}/' : 'aroundu://login-callback';
      return await _client.auth.signInWithOAuth(
        OAuthProvider.apple,
        redirectTo: redirectUrl,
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
    if (lower.contains('email not confirmed') ||
        lower.contains('not confirmed')) {
      return 'Please verify your email address before signing in. Check your inbox and click the verification link.';
    }
    if (lower.contains('invalid email') ||
        lower.contains('unable to validate email') ||
        lower.contains('email address') && lower.contains('invalid')) {
      return 'Please enter a valid, active email address.';
    }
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
    if (lower.contains('password should be at least') ||
        lower.contains('password should contain') ||
        lower.contains('password is too weak')) {
      return 'Password must be at least 6 characters and include an uppercase letter, lowercase letter, and a number.';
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
