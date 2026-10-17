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

  /// Fetches a user profile.
  /// When [forceServer] is true, queries the server first for authoritative profile data.
  /// When checking cache, only accepts docs that contain a valid non-empty name
  /// to avoid returning uncompleted auth reservation stubs.
  Future<UserModel?> getUserProfile(String uid, {bool forceServer = false}) async {
    // 1. If forceServer is requested, query the server first
    if (forceServer) {
      try {
        final serverDoc = await _firestore
            .collection('users')
            .doc(uid)
            .get(const GetOptions(source: Source.server));
        if (serverDoc.exists && serverDoc.data() != null) {
          final data = serverDoc.data()!;
          final name = ((data['name'] ??
                  data['displayName'] ??
                  data['username'] ??
                  data['fullName']) as String?)
              ?.trim();
          if (name != null && name.isNotEmpty) {
            return UserModel.fromMap(data, uid);
          }
        }
      } catch (_) {
        // Fall through to cache/network fallback if server fetch fails (e.g. offline)
      }
    }

    // 2. Try cache, but ONLY if it contains a non-empty profile name.
    // Cached docs without names are just email/auth reservation stubs.
    try {
      final cachedDoc = await _firestore
          .collection('users')
          .doc(uid)
          .get(const GetOptions(source: Source.cache));
      if (cachedDoc.exists && cachedDoc.data() != null) {
        final data = cachedDoc.data()!;
        final name = ((data['name'] ??
                data['displayName'] ??
                data['username'] ??
                data['fullName']) as String?)
            ?.trim();
        if (name != null && name.isNotEmpty) {
          return UserModel.fromMap(data, uid);
        }
      }
    } catch (_) {
      // Cache miss — fall through to server fetch
    }

    // 3. Fallback to server/network
    try {
      final doc = await _firestore.collection('users').doc(uid).get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        return UserModel.fromMap(data, uid);
      }
    } catch (_) {}

    return null;
  }

  /// Uploads a profile picture to Firebase Storage and returns its download URL.
  Future<String> uploadProfilePicture({
    required String uid,
    required String localPath,
    required String slot,
  }) async {
    final file = File(localPath);
    if (!await file.exists()) {
      throw Exception('Selected profile picture file does not exist on device: $localPath');
    }
    final ref = _storage
        .ref()
        .child('users')
        .child(uid)
        .child('profile_pics')
        .child('$slot.jpg');
    final snapshot = await ref.putFile(file);
    return await snapshot.ref.getDownloadURL();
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
  /// - Permanently deletes location and personal info via full document overwrite
  /// - Enables ghost mode and isDeleted flag
  /// - Resets likes count
  Future<void> scrubAndDeactivateAccount(String uid) async {
    await _firestore.collection('users').doc(uid).set({
      'uid': uid,
      'name': 'Deleted User',
      'bio': 'This account has been deleted.',
      'profilePictures': <String>[],
      'isGhostMode': true,
      'isDeleted': true,
      'likesCount': 0,
      'lastActive': FieldValue.serverTimestamp(),
    });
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
  final user = authState.valueOrNull;
  if (user == null) return null;

  final userRepo = ref.watch(userRepositoryProvider);
  UserModel? profile =
      await userRepo.getUserProfile(user.uid, forceServer: true);

  // If this account is already registered in Firebase Auth, but Firestore doesn't
  // have a profile with a valid name (e.g. only an auth reservation stub exists):
  // Auto-provision their profile using their Firebase Auth details so they are never
  // wrongfully directed to the profile creation page upon signing in.
  if (profile == null ||
      (profile.name.trim().isEmpty && !profile.isAccountDeleted)) {
    String fallbackName = '';
    if (user.displayName != null && user.displayName!.trim().isNotEmpty) {
      fallbackName = user.displayName!.trim();
    } else if (user.email != null && user.email!.contains('@')) {
      fallbackName = user.email!.split('@').first;
    }
    if (fallbackName.isEmpty) {
      fallbackName = 'User';
    }

    final isGoogle =
        user.providerData.any((p) => p.providerId == 'google.com');
    final pfp = user.photoURL != null && user.photoURL!.isNotEmpty
        ? [user.photoURL!]
        : <String>[];

    try {
      await userRepo.createUserProfile(
        uid: user.uid,
        name: fallbackName,
        bio: 'Hey there! I am using AroundU.',
        profilePictures: pfp,
        email: user.email?.trim().toLowerCase(),
        authProvider: isGoogle ? 'google.com' : 'password',
      );
      profile = await userRepo.getUserProfile(user.uid, forceServer: true);
    } catch (_) {
      profile = UserModel(
        uid: user.uid,
        name: fallbackName,
        bio: 'Hey there! I am using AroundU.',
        profilePictures: pfp,
        isGhostMode: false,
        lastActive: DateTime.now(),
        email: user.email?.trim().toLowerCase(),
        authProvider: isGoogle ? 'google.com' : 'password',
      );
    }
  }

  return profile;
}
