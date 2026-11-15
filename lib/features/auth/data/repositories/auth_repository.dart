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
      if (e.code == 'user-not-found' ||
          e.code == 'wrong-password' ||
          e.code == 'invalid-credential') {
        try {
          // B-10: Check auth methods directly via FirebaseAuth instead of unauthenticated
          // Firestore queries that trigger permission-denied security rule failures.
          // ignore: deprecated_member_use
          final methods = await _auth.fetchSignInMethodsForEmail(cleanEmail);
          if (methods.isNotEmpty &&
              methods.contains('google.com') &&
              !methods.contains('password')) {
            throw AuthException(
              'This account was registered using Google. Please tap "Continue with Google" to sign in.',
            );
          }
        } catch (checkErr) {
          if (checkErr is AuthException) rethrow;
        }
      }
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
      // 1. Pre-check: Check if this email is already registered via another provider
      try {
        // ignore: deprecated_member_use
        final methods = await _auth.fetchSignInMethodsForEmail(cleanEmail);
        if (methods.isNotEmpty) {
          if (methods.contains('google.com') && !methods.contains('password')) {
            throw AuthException(
              'An account already exists with this email address using Google. Please tap "Continue with Google" to sign in.',
            );
          } else {
            throw AuthException(
              'An account already exists with this email address. Please sign in instead.',
            );
          }
        }
      } catch (e) {
        if (e is AuthException) rethrow;
      }

      // 3. Attempt account creation with Firebase Auth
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

        // 4. Post-creation verification: Protects against multi-account mode
        // where Firebase Auth issues a new UID for the same email address.
        final duplicateCheck = await _firestore
            .collection('users')
            .where('email', isEqualTo: cleanEmail)
            .get();

        final conflictingDocs =
            duplicateCheck.docs.where((d) => d.id != newUser.uid);
        if (conflictingDocs.isNotEmpty) {
          // Separate deleted/scrubbed docs from truly active ones
          final activeDocs = conflictingDocs
              .where((d) => !_isDeletedAccount(d.data()));
          if (activeDocs.isNotEmpty) {
            // A real active account already owns this email — abort
            final conflictingData = activeDocs.first.data();
            final existingProvider =
                conflictingData['authProvider'] as String? ?? 'Google';
            try {
              await newUser.delete();
            } catch (_) {
              await _auth.signOut();
            }
            if (existingProvider.contains('google')) {
              throw AuthException(
                'An account already exists with this email address using Google. Please tap "Continue with Google" to sign in.',
              );
            } else {
              throw AuthException(
                'An account already exists with this email address. Please sign in with your email and password.',
              );
            }
          } else {
            // All conflicting docs are deleted accounts — release their stale email
            for (final doc in conflictingDocs) {
              doc.reference.update({
                'email': FieldValue.delete(),
                'authProvider': FieldValue.delete(),
              }).catchError((_) {});
            }
          }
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

        // Create root profile stub without exposing email PII to public reads
        await _firestore.collection('users').doc(newUser.uid).set({
          'createdAt': FieldValue.serverTimestamp(),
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
    try {
      final currentUser = _auth.currentUser;
      if (currentUser != null) {
        await NotificationService.removeFcmToken(currentUser.uid);
      }
    } catch (_) {}
    try {
      final GoogleSignIn googleSignIn = GoogleSignIn(
        serverClientId: googleServerClientId,
      );
      await googleSignIn.signOut();
    } catch (_) {}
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

      // 1. Pre-check: Check if this email is already registered via password only
      try {
        // ignore: deprecated_member_use
        final methods = await _auth.fetchSignInMethodsForEmail(cleanEmail);
        if (methods.isNotEmpty &&
            methods.contains('password') &&
            !methods.contains('google.com')) {
          await googleSignIn.signOut();
          throw AuthException(
            'An account already exists with this email address using email and password. Please sign in with your email and password.',
          );
        }
      } catch (e) {
        if (e is AuthException) rethrow;
      }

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

  /// Handles duplicate account validation and Firestore profile initialization
  /// after successful Google Authentication on both Web and Mobile.
  Future<void> _handlePostGoogleAuth(
    User authUser,
    UserCredential userCredential,
    String cleanEmail,
  ) async {
    // 2. Post-sign-in check in Firestore: Detect if another user profile
    // already claimed this email under a different UID.
    final duplicateCheck = await _firestore
        .collection('users')
        .where('email', isEqualTo: cleanEmail)
        .get();

    final conflictingDocs =
        duplicateCheck.docs.where((d) => d.id != authUser.uid);
    if (conflictingDocs.isNotEmpty) {
      // Separate deleted/scrubbed docs from truly active ones
      final activeDocs = conflictingDocs
          .where((d) => !_isDeletedAccount(d.data()));
      if (activeDocs.isNotEmpty) {
        final conflictingData = activeDocs.first.data();
        final existingProvider =
            conflictingData['authProvider'] as String? ?? 'password';

        final isNewUser =
            userCredential.additionalUserInfo?.isNewUser ?? false;
        if (isNewUser) {
          try {
            await authUser.delete();
          } catch (_) {
            await _auth.signOut();
          }
        } else {
          await _auth.signOut();
        }

        throw AuthException(
          'An account already exists with this email address using $existingProvider. Please sign in with your email and password.',
        );
      } else {
        // All conflicting docs are deleted accounts — release their stale email
        for (final doc in conflictingDocs) {
          doc.reference.update({
            'email': FieldValue.delete(),
            'authProvider': FieldValue.delete(),
          }).catchError((_) {});
        }
      }
    }

    // SEC-02: Record email and provider in the private subcollection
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

    // For root document: purge email/authProvider and save name if returning user
    final isNewUser =
        userCredential.additionalUserInfo?.isNewUser ?? false;
    final sanitizedGoogleName = authUser.displayName?.trim();
    await _firestore.collection('users').doc(authUser.uid).set({
      'email': FieldValue.delete(),
      'authProvider': FieldValue.delete(),
      if (!isNewUser &&
          sanitizedGoogleName != null &&
          sanitizedGoogleName.isNotEmpty)
        'name': sanitizedGoogleName,
    }, SetOptions(merge: true));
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

        final isNewUser =
            userCredential.additionalUserInfo?.isNewUser ?? false;
        final sanitizedAppleName = authUser.displayName?.trim();
        await _firestore.collection('users').doc(authUser.uid).set({
          'email': FieldValue.delete(),
          'authProvider': FieldValue.delete(),
          if (!isNewUser &&
              sanitizedAppleName != null &&
              sanitizedAppleName.isNotEmpty)
            'name': sanitizedAppleName,
        }, SetOptions(merge: true));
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
