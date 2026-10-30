import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:google_sign_in/google_sign_in.dart';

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
          // ignore: deprecated_member_use
          final methods = await _auth.fetchSignInMethodsForEmail(cleanEmail);
          if (methods.contains('google.com') && !methods.contains('password')) {
            throw AuthException(
              'This account was registered using Google. Please tap "Continue with Google" to sign in.',
            );
          }
        } catch (checkErr) {
          if (checkErr is AuthException) rethrow;
        }

        try {
          final query = await _firestore
              .collection('users')
              .where('email', isEqualTo: cleanEmail)
              .limit(1)
              .get();
          if (query.docs.isNotEmpty) {
            final docData = query.docs.first.data();
            // Skip deleted/scrubbed accounts — they no longer own this email
            if (!_isDeletedAccount(docData)) {
              final provider = docData['authProvider'] as String? ?? '';
              if (provider.contains('google')) {
                throw AuthException(
                  'This account was registered using Google. Please tap "Continue with Google" to sign in.',
                );
              }
            }
          }
        } catch (checkErr) {
          if (checkErr is AuthException) rethrow;
        }
      }
      throw AuthException(_getFriendlyErrorMessage(e));
    } on AuthException {
      rethrow;
    } catch (e) {
      throw AuthException(e.toString());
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
      // 1. Pre-check: Check if this email is already known to Firebase Auth under Google
      try {
        // ignore: deprecated_member_use
        final methods = await _auth.fetchSignInMethodsForEmail(cleanEmail);
        if (methods.isNotEmpty) {
          if (methods.contains('google.com')) {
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

      // 2. Pre-check: Check Firestore for existing user profiles associated with this email
      try {
        final existingQuery = await _firestore
            .collection('users')
            .where('email', isEqualTo: cleanEmail)
            .limit(1)
            .get();
        if (existingQuery.docs.isNotEmpty) {
          final doc = existingQuery.docs.first.data();
          // Skip deleted/scrubbed accounts — they no longer own this email
          if (!_isDeletedAccount(doc)) {
            final provider = doc['authProvider'] as String? ?? '';
            if (provider.contains('google')) {
              throw AuthException(
                'An account already exists with this email address using Google. Please tap "Continue with Google" to sign in.',
              );
            } else {
              throw AuthException(
                'An account already exists with this email address. Please sign in instead.',
              );
            }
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

        // Record the email and provider reservation immediately on the newly created user doc.
        // Do NOT write the name here — the stub must stay incomplete (no 'name' key) so the
        // OnboardingRouter's hasValidProfile check correctly sends new users to ProfileSetupScreen.
        // The name is preserved on the Firebase Auth user via updateDisplayName above.
        await _firestore.collection('users').doc(newUser.uid).set({
          'email': cleanEmail,
          'authProvider': 'password',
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
      throw AuthException(e.toString());
    }
  }

  Future<void> signOut() async {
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
      throw AuthException(e.toString());
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim().toLowerCase());
    } on FirebaseAuthException catch (e) {
      throw AuthException(_getFriendlyErrorMessage(e));
    } catch (e) {
      throw AuthException(e.toString());
    }
  }

  /// Sign in using Google Account.
  Future<UserCredential> signInWithGoogle() async {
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
            await googleSignIn.signOut();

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

        // Record/merge email and provider on the profile document.
        // For brand-new users, do NOT write the Google display name here so
        // the profile stub stays incomplete and the router shows the
        // ProfileSetupScreen. Returning users already have a 'name' field
        // in Firestore so merge: true keeps it intact.
        final isNewUser =
            userCredential.additionalUserInfo?.isNewUser ?? false;
        final sanitizedGoogleName = authUser.displayName?.trim();
        await _firestore.collection('users').doc(authUser.uid).set({
          'email': cleanEmail,
          'authProvider': 'google.com',
          if (!isNewUser &&
              sanitizedGoogleName != null &&
              sanitizedGoogleName.isNotEmpty)
            'name': sanitizedGoogleName,
        }, SetOptions(merge: true));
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
      throw AuthException(e.toString());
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
      throw AuthException(e.toString());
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
      throw AuthException(e.toString());
    }
  }

  String _getFriendlyErrorMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'user-not-found':
        return 'No account found with this email. Please check the email or sign up.';
      case 'wrong-password':
        return 'Incorrect password. Please try again.';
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
        return 'Too many login attempts. Please try again later.';
      default:
        return e.message ?? 'An unexpected authentication error occurred.';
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
