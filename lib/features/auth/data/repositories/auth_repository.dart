import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../../../core/services/notification_service.dart';

part 'auth_repository.g.dart';

class AuthException implements Exception {
  final String message;
  AuthException(this.message);

  @override
  String toString() => message;
}

class AuthRepository {
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  static const String googleServerClientId =
      '863029322406-9c0lu7nu1ofen0q8d5f03kihlt3tpe05.apps.googleusercontent.com';

  AuthRepository(this._auth, {FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  /// Returns true if the given Firestore doc represents a deleted/scrubbed account.
  bool _isDeletedAccount(Map<String, dynamic> data) {
    final name = data['name'] as String? ?? '';
    final isDeleted = data['isDeleted'] as bool? ?? false;
    return isDeleted ||
        name == 'Deleted User' ||
        name == '[Deleted Account]' ||
        name.trim().isEmpty;
  }

  Stream<User?> get authStateChanges => _auth.userChanges();

  User? get currentUser => _auth.currentUser;

  Future<UserCredential> signIn(String email, String password) async {
    final cleanEmail = email.trim().toLowerCase();
    try {
      final userCredential = await _auth.signInWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );

      return userCredential;
    } on FirebaseAuthException catch (e) {
      throw AuthException(_getFriendlyErrorMessage(e));
    } on AuthException {
      rethrow;
    } catch (e) {
      throw AuthException(
        'Unable to sign in right now. Please check your connection and try again.',
      );
    }
  }

  Future<UserCredential> signUp(
    String email,
    String password, {
    String? name,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final sanitizedName = name?.trim();
    try {
      // Attempt account creation with Firebase Auth
      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );

      final newUser = userCredential.user;
      if (newUser != null) {
        if (sanitizedName != null && sanitizedName.isNotEmpty) {
          try {
            await newUser.updateDisplayName(sanitizedName);
          } catch (_) {}
        }

        // SEC-02: Isolate sensitive PII in the protected private subcollection
        await _firestore
            .collection('users')
            .doc(newUser.uid)
            .collection('private')
            .doc('account')
            .set({
          'email': cleanEmail,
          'authProvider': 'password',
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        final profileName = (sanitizedName != null && sanitizedName.isNotEmpty)
            ? sanitizedName
            : (cleanEmail.contains('@')
                ? cleanEmail.split('@').first
                : 'AroundU User');

        // Create root profile with full initial fields
        await _firestore.collection('users').doc(newUser.uid).set({
          'name': profileName,
          'bio': 'Hey there! I am using AroundU.',
          'profilePicture': '',
          'posts': <String>[],
          'profilePictures': <String>[],
          'isGhostMode': false,
          'isDeleted': false,
          'createdAt': FieldValue.serverTimestamp(),
          'lastActive': FieldValue.serverTimestamp(),
          'email': FieldValue.delete(),
          'authProvider': FieldValue.delete(),
        }, SetOptions(merge: true));
      }

      return userCredential;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        throw AuthException(
          'An account already exists with this email address. If you previously signed up with Google, please continue with Google.',
        );
      }
      throw AuthException(_getFriendlyErrorMessage(e));
    } on AuthException {
      rethrow;
    } catch (e) {
      throw AuthException(
        'Unable to create your account right now. Please check your connection and try again.',
      );
    }
  }

  Future<void> signOut() async {
    final currentUser = _auth.currentUser;
    final isGoogleUser = currentUser?.providerData
            .any((p) => p.providerId == 'google.com') ??
        false;

    // 1. FCM cleanup (best effort with timeout)
    if (currentUser != null) {
      try {
        await NotificationService.removeFcmToken(currentUser.uid)
            .timeout(const Duration(seconds: 2));
      } catch (e) {
        debugPrint('[AuthRepository] FCM cleanup warning on sign out: $e');
      }
    }

    // 2. Google sign out (only if authenticated with Google, with timeout)
    if (isGoogleUser) {
      try {
        final GoogleSignIn googleSignIn = GoogleSignIn(
          serverClientId: googleServerClientId,
        );
        await googleSignIn.signOut().timeout(const Duration(seconds: 2));
      } catch (e) {
        debugPrint('[AuthRepository] Google sign out warning: $e');
      }
    }

    // 3. Core Firebase Auth sign out (guaranteed to execute)
    await _auth.signOut();
  }

  /// Deletes the current authenticated user's account from Firebase Authentication.
  /// This triggers backend cleanup functions/extensions to purge all Firestore data.
  Future<void> deleteCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return;
    try {
      await user.delete();
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        throw AuthException(
          'For security reasons, please log in again before deleting your account.',
        );
      }
      throw AuthException(_getFriendlyErrorMessage(e));
    } catch (e) {
      throw AuthException(
        'Something went wrong while deleting your account. Please try again later.',
      );
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim().toLowerCase());
    } on FirebaseAuthException catch (e) {
      throw AuthException(_getFriendlyErrorMessage(e));
    } catch (e) {
      throw AuthException(
        'Unable to send password reset email. Please try again later.',
      );
    }
  }

  /// Sign in using Google Account.
  Future<UserCredential> signInWithGoogle() async {
    // ── Web Authentication Path ──────────────────────────────────────────────
    if (kIsWeb) {
      try {
        final GoogleAuthProvider googleProvider = GoogleAuthProvider();
        googleProvider.addScope('email');
        googleProvider.addScope('profile');
        googleProvider.setCustomParameters({'prompt': 'select_account'});

        final userCredential = await _auth.signInWithPopup(googleProvider);
        final authUser = userCredential.user;

        if (authUser != null) {
          final cleanEmail = (authUser.email ?? '').trim().toLowerCase();
          await _handlePostGoogleAuth(authUser, userCredential, cleanEmail);
        }

        return userCredential;
      } on FirebaseAuthException catch (e) {
        if (e.code == 'popup-closed-by-user' ||
            e.code == 'cancelled-popup-request') {
          throw AuthException('Google Sign-In was cancelled.');
        }
        if (e.code == 'account-exists-with-different-credential' ||
            e.code == 'email-already-in-use') {
          throw AuthException(
            'An account already exists with this email address using email and password. Please sign in with your email and password.',
          );
        }
        if (e.code == 'operation-not-allowed') {
          throw AuthException(
            'Google Sign-In is not enabled in Firebase Console. Please enable Google under Authentication > Sign-in method.',
          );
        }
        if (e.code == 'unauthorized-domain') {
          throw AuthException(
            'This domain is not authorized in Firebase Console. Please add localhost to Authentication > Settings > Authorized domains.',
          );
        }
        throw AuthException(_getFriendlyErrorMessage(e));
      } on AuthException {
        rethrow;
      } catch (e) {
        throw AuthException(
          'Google sign-in could not be completed on web: $e',
        );
      }
    }

    // ── Mobile Authentication Path ───────────────────────────────────────────
    final GoogleSignIn googleSignIn = GoogleSignIn(
      serverClientId: googleServerClientId,
    );

    try {
      // Ensure Google sign in presents account selection modal
      try {
        await googleSignIn.signOut();
      } catch (_) {}

      final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
      if (googleUser == null) {
        throw AuthException('Google Sign-In was cancelled by the user.');
      }

      final cleanEmail = googleUser.email.trim().toLowerCase();

      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;
      final OAuthCredential credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      final userCredential = await _auth.signInWithCredential(credential);
      final authUser = userCredential.user;

      if (authUser != null) {
        await _handlePostGoogleAuth(authUser, userCredential, cleanEmail);
      }

      return userCredential;
    } on FirebaseAuthException catch (e) {
      try {
        await googleSignIn.signOut();
      } catch (_) {}
      if (e.code == 'account-exists-with-different-credential' ||
          e.code == 'email-already-in-use') {
        throw AuthException(
          'An account already exists with this email address using email and password. Please sign in with your email and password.',
        );
      }
      throw AuthException(_getFriendlyErrorMessage(e));
    } on AuthException {
      try {
        await googleSignIn.signOut();
      } catch (_) {}
      rethrow;
    } catch (e) {
      try {
        await googleSignIn.signOut();
      } catch (_) {}
      throw AuthException(
        'Google sign-in could not be completed. Please try again.',
      );
    }
  }

  /// Handles Firestore profile initialization after successful Google Authentication
  /// on both Web and Mobile.
  Future<void> _handlePostGoogleAuth(
    User authUser,
    UserCredential userCredential,
    String cleanEmail,
  ) async {
    // SEC-02: Record email and provider in the private subcollection
    if (cleanEmail.isNotEmpty) {
      await _firestore
          .collection('users')
          .doc(authUser.uid)
          .collection('private')
          .doc('account')
          .set({
        'email': cleanEmail,
        'authProvider': 'google.com',
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }

    final userDoc =
        await _firestore.collection('users').doc(authUser.uid).get();
    final isExisting =
        userDoc.exists && !_isDeletedAccount(userDoc.data() ?? {});

    if (isExisting) {
      // Returning user — only update lastActive, don't overwrite profile
      await _firestore.collection('users').doc(authUser.uid).update({
        'lastActive': FieldValue.serverTimestamp(),
      });
    } else {
      // New user or scrubbed account — create full profile
      final sanitizedGoogleName = authUser.displayName?.trim();
      final effectiveName = (sanitizedGoogleName != null &&
              sanitizedGoogleName.isNotEmpty)
          ? sanitizedGoogleName
          : (cleanEmail.contains('@')
              ? cleanEmail.split('@').first
              : 'AroundU User');
      final photoList =
          (authUser.photoURL != null && authUser.photoURL!.isNotEmpty)
              ? [authUser.photoURL!]
              : <String>[];

      await _firestore.collection('users').doc(authUser.uid).set({
        'name': effectiveName,
        'bio': 'Hey there! I am using AroundU.',
        'profilePicture': authUser.photoURL ?? '',
        'posts': <String>[],
        if (photoList.isNotEmpty) 'profilePictures': photoList,
        'isGhostMode': false,
        'isDeleted': false,
        'createdAt': FieldValue.serverTimestamp(),
        'lastActive': FieldValue.serverTimestamp(),
        'email': FieldValue.delete(),
        'authProvider': FieldValue.delete(),
      }, SetOptions(merge: true));
    }
  }

  /// Sign in using Apple Account (SEC-09 App Store compliance).
  Future<UserCredential> signInWithApple() async {
    final appleProvider = OAuthProvider('apple.com');
    appleProvider.addScope('email');
    appleProvider.addScope('name');

    try {
      final userCredential = await _auth.signInWithProvider(appleProvider);
      final authUser = userCredential.user;
      if (authUser != null) {
        final cleanEmail = authUser.email?.trim().toLowerCase();
        if (cleanEmail != null && cleanEmail.isNotEmpty) {
          // Store email and authProvider in private subcollection
          await _firestore
              .collection('users')
              .doc(authUser.uid)
              .collection('private')
              .doc('account')
              .set({
            'email': cleanEmail,
            'authProvider': 'apple.com',
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }

        final userDoc =
            await _firestore.collection('users').doc(authUser.uid).get();
        final isExisting =
            userDoc.exists && !_isDeletedAccount(userDoc.data() ?? {});

        if (isExisting) {
          // Returning user — only update lastActive, don't overwrite profile
          await _firestore.collection('users').doc(authUser.uid).update({
            'lastActive': FieldValue.serverTimestamp(),
          });
        } else {
          // New user or scrubbed account — create full profile
          final sanitizedAppleName = authUser.displayName?.trim();
          final effectiveName = (sanitizedAppleName != null &&
                  sanitizedAppleName.isNotEmpty)
              ? sanitizedAppleName
              : (cleanEmail != null && cleanEmail.contains('@')
                  ? cleanEmail.split('@').first
                  : 'AroundU User');

          await _firestore.collection('users').doc(authUser.uid).set({
            'name': effectiveName,
            'bio': 'Hey there! I am using AroundU.',
            'profilePicture': '',
            'posts': <String>[],
            'profilePictures': <String>[],
            'isGhostMode': false,
            'isDeleted': false,
            'createdAt': FieldValue.serverTimestamp(),
            'lastActive': FieldValue.serverTimestamp(),
            'email': FieldValue.delete(),
            'authProvider': FieldValue.delete(),
          }, SetOptions(merge: true));
        }
      }

      return userCredential;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'account-exists-with-different-credential' ||
          e.code == 'email-already-in-use') {
        throw AuthException(
          'An account already exists with this email address using another sign-in method. Please sign in with your email and password.',
        );
      }
      throw AuthException(_getFriendlyErrorMessage(e));
    } on AuthException {
      rethrow;
    } catch (e) {
      throw AuthException(
        'Apple sign-in could not be completed. Please try again.',
      );
    }
  }

  /// Requests sending an SMS verification OTP to the given phone number.
  Future<void> verifyPhoneNumber({
    required String phoneNumber,
    required void Function(FirebaseAuthException error) onVerificationFailed,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(String verificationId)
    onVerificationCompletedAutomatically,
  }) async {
    try {
      await _auth.verifyPhoneNumber(
        phoneNumber: phoneNumber,
        verificationCompleted: (PhoneAuthCredential credential) async {
          await _auth.signInWithCredential(credential);
          onVerificationCompletedAutomatically(credential.verificationId ?? '');
        },
        verificationFailed: (FirebaseAuthException e) {
          onVerificationFailed(e);
        },
        codeSent: (String verificationId, int? resendToken) {
          onCodeSent(verificationId, resendToken);
        },
        codeAutoRetrievalTimeout: (String verificationId) {
          // Timeout callback
        },
        timeout: const Duration(seconds: 60),
      );
    } catch (e) {
      throw AuthException(
        'Could not send verification code. Please check your phone number and try again.',
      );
    }
  }

  /// Signs in the user using the verification code received via SMS.
  Future<UserCredential> signInWithPhoneCode({
    required String verificationId,
    required String smsCode,
  }) async {
    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId,
        smsCode: smsCode,
      );
      return await _auth.signInWithCredential(credential);
    } on FirebaseAuthException catch (e) {
      throw AuthException(_getFriendlyErrorMessage(e));
    } catch (e) {
      throw AuthException(
        'Verification code could not be verified. Please try again.',
      );
    }
  }

  String _getFriendlyErrorMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'user-not-found':
        return 'No account found with this email. Please check the email or sign up.';
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect email or password. Please try again.';
      case 'email-already-in-use':
        return 'An account already exists with this email address.';
      case 'account-exists-with-different-credential':
        return 'An account already exists with this email address using a different sign-in method. Please sign in with your email and password.';
      case 'weak-password':
        return 'The password is too weak. Please use at least 6 characters.';
      case 'network-request-failed':
        return 'Network connection failed. Please check your internet connection and try again.';
      case 'invalid-email':
        return 'The email address format is invalid.';
      case 'user-disabled':
        return 'This user account has been disabled.';
      case 'operation-not-allowed':
        return 'Sign in method not enabled. Please contact support.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      case 'invalid-verification-code':
        return 'Invalid verification code. Please check and try again.';
      case 'session-expired':
        return 'Verification session has expired. Please request a new code.';
      case 'requires-recent-login':
        return 'Please sign out and sign in again before performing this sensitive action.';
      default:
        final msg = e.message;
        if (msg != null && !msg.startsWith('[') && !msg.contains('Exception')) {
          return msg;
        }
        return 'Something went wrong. Please check your connection and try again.';
    }
  }
}

@riverpod
AuthRepository authRepository(AuthRepositoryRef ref) {
  return AuthRepository(FirebaseAuth.instance);
}

@riverpod
Stream<User?> authStateChanges(AuthStateChangesRef ref) {
  return ref.watch(authRepositoryProvider).authStateChanges;
}
