import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../models/nearby_user.dart';
import '../../../auth/data/repositories/auth_repository.dart';

part 'user_repository.g.dart';

class UserProfileValidationException implements Exception {
  final String message;
  UserProfileValidationException(this.message);

  @override
  String toString() => message;
}

class UserRepository {
  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;

  UserRepository(this._firestore, this._storage);

  Future<void> createUserProfile({
    required String uid,
    required String name,
    required String bio,
    List<String> profilePictures = const [],
    String? email,
    String? authProvider,
  }) async {
    final sanitizedName = name.trim();
    final sanitizedBio = bio.trim();

    if (sanitizedName.isEmpty) {
      throw UserProfileValidationException(
        'Name cannot be empty. Please enter your first name.',
      );
    }
    if (sanitizedBio.isEmpty) {
      throw UserProfileValidationException(
        'Bio cannot be empty. Please share a little about yourself.',
      );
    }
    if (sanitizedBio.length > 150) {
      throw UserProfileValidationException('Bio cannot exceed 150 characters.');
    }

    final userModel = UserModel(
      uid: uid,
      name: sanitizedName,
      bio: sanitizedBio,
      profilePictures: profilePictures,
      isGhostMode: false,
      lastActive: DateTime.now(),
      email: email?.trim().toLowerCase(),
      authProvider: authProvider,
    );
    await _firestore
        .collection('users')
        .doc(uid)
        .set(userModel.toMap(), SetOptions(merge: true));
  }

  Future<void> updateUserProfile({
    required String uid,
    required String name,
    required String bio,
    required List<String> profilePictures,
  }) async {
    final sanitizedName = name.trim();
    final sanitizedBio = bio.trim();

    if (sanitizedName.isEmpty) {
      throw UserProfileValidationException(
        'Name cannot be empty. Please enter your name.',
      );
    }
    if (sanitizedBio.isEmpty) {
      throw UserProfileValidationException(
        'Bio cannot be empty. Please share a little about yourself.',
      );
    }
    if (sanitizedBio.length > 150) {
      throw UserProfileValidationException('Bio cannot exceed 150 characters.');
    }

    await _firestore.collection('users').doc(uid).set({
      'name': sanitizedName,
      'bio': sanitizedBio,
      'profilePictures': profilePictures,
      'lastActive': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Fetches a user profile, trying the local Firestore cache first
  /// to avoid redundant network reads for already-fetched profiles.
  Future<UserModel?> getUserProfile(String uid) async {
    // Try cache first to reduce network reads
    try {
      final cachedDoc = await _firestore
          .collection('users')
          .doc(uid)
          .get(const GetOptions(source: Source.cache));
      if (cachedDoc.exists && cachedDoc.data() != null) {
        return UserModel.fromMap(cachedDoc.data()!, uid);
      }
    } catch (_) {
      // Cache miss — fall through to server fetch
    }

    // Fallback to server
    final doc = await _firestore.collection('users').doc(uid).get();
    if (doc.exists && doc.data() != null) {
      return UserModel.fromMap(doc.data()!, uid);
    }
    return null;
  }

  /// Uploads a profile picture to Firebase Storage and returns its download URL.
  Future<String> uploadProfilePicture({
    required String uid,
    required String localPath,
    required String slot,
  }) async {
    final ref = _storage
        .ref()
        .child('users')
        .child(uid)
        .child('profile_pics')
        .child('$slot.jpg');
    final file = File(localPath);
    final uploadTask = await ref.putFile(file);
    return await uploadTask.ref.getDownloadURL();
  }

  /// Updates the ghost mode status. If enabled, deletes the user location from the database.
  Future<void> updateGhostMode(String uid, bool isGhostMode) async {
    await _firestore.collection('users').doc(uid).update({
      'isGhostMode': isGhostMode,
      'lastActive': FieldValue.serverTimestamp(),
      if (isGhostMode) 'location': FieldValue.delete(),
    });
  }

  /// Scrubs and deactivates a user account in Firestore:
  /// - Overwrites name to 'Deleted User'
  /// - Clears profile pictures to []
  /// - Sets bio to 'This account has been deleted.'
  /// - Permanently deletes location
  /// - Enables ghost mode and isDeleted flag
  /// - Resets likes count
  Future<void> scrubAndDeactivateAccount(String uid) async {
    await _firestore.collection('users').doc(uid).set({
      'name': 'Deleted User',
      'bio': 'This account has been deleted.',
      'profilePictures': <String>[],
      'isGhostMode': true,
      'isDeleted': true,
      'location': FieldValue.delete(),
      'email': FieldValue.delete(),
      'authProvider': FieldValue.delete(),
      'likesCount': 0,
      'lastActive': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}

@riverpod
UserRepository userRepository(UserRepositoryRef ref) {
  return UserRepository(FirebaseFirestore.instance, FirebaseStorage.instance);
}

@riverpod
Future<UserModel?> currentUserModel(CurrentUserModelRef ref) async {
  // Prevent auto-disposal during navigation transitions to avoid
  // momentary null states that could redirect to the login screen.
  ref.keepAlive();
  final authState = ref.watch(authStateChangesProvider);
  final uid = authState.valueOrNull?.uid;
  if (uid == null) return null;
  return ref.watch(userRepositoryProvider).getUserProfile(uid);
}
