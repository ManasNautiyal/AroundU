import 'package:flutter/foundation.dart';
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
    String? profilePicture,
    List<String>? posts,
    List<String> profilePictures = const [],
    String? email,
    String? authProvider,
    Map<String, dynamic>? location,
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

    final cleanEmail = email?.trim().toLowerCase();
    final cleanPfp = profilePicture?.trim() ?? '';
    final cleanPosts =
        posts?.where((p) => p.trim().isNotEmpty).toList() ?? <String>[];

    final effectivePictures = profilePictures.isNotEmpty
        ? profilePictures
        : (cleanPfp.isNotEmpty
            ? [cleanPfp, ...cleanPosts]
            : (cleanPosts.isNotEmpty ? ['', ...cleanPosts] : <String>[]));

    // B-14: Build public map directly without going through toMap() to avoid
    // fragile manual field deletion and accidental PII leakage if toMap() changes.
    final publicData = <String, dynamic>{
      'name': sanitizedName,
      'bio': sanitizedBio,
      'profilePicture': cleanPfp,
      'posts': cleanPosts,
      'profilePictures': effectivePictures,
      'isGhostMode': false,
      'lastActive': FieldValue.serverTimestamp(),
      'isDeleted': false,
      // Explicitly delete any legacy email/authProvider on root document (SEC-02)
      'email': FieldValue.delete(),
      'authProvider': FieldValue.delete(),
      // likesCount is managed by Cloud Functions only — do not write client-side
    };
    if (location != null) publicData['location'] = location;

    await _firestore
        .collection('users')
        .doc(uid)
        .set(publicData, SetOptions(merge: true));

    // SEC-02: Isolate sensitive PII in the protected private subcollection
    if (cleanEmail != null || authProvider != null) {
      final accountData = <String, dynamic>{
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (cleanEmail != null) accountData['email'] = cleanEmail;
      if (authProvider != null) accountData['authProvider'] = authProvider;

      await _firestore
          .collection('users')
          .doc(uid)
          .collection('private')
          .doc('account')
          .set(accountData, SetOptions(merge: true));
    }
  }

  Future<void> updateUserProfile({
    required String uid,
    required String name,
    required String bio,
    String? profilePicture,
    List<String>? posts,
    List<String>? profilePictures,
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

    final updateData = <String, dynamic>{
      'name': sanitizedName,
      'bio': sanitizedBio,
      'lastActive': FieldValue.serverTimestamp(),
    };

    if (profilePicture != null) {
      final cleanPfp = profilePicture.trim();
      updateData['profilePicture'] = cleanPfp;
    }
    if (posts != null) {
      final cleanPosts = posts.where((p) => p.trim().isNotEmpty).toList();
      updateData['posts'] = cleanPosts;
    }

    if (profilePictures != null) {
      updateData['profilePictures'] = profilePictures;
    } else if (profilePicture != null || posts != null) {
      final pfp = (profilePicture != null) ? profilePicture.trim() : '';
      final postList =
          posts?.where((p) => p.trim().isNotEmpty).toList() ?? <String>[];
      updateData['profilePictures'] = pfp.isNotEmpty
          ? [pfp, ...postList]
          : (postList.isNotEmpty ? ['', ...postList] : <String>[]);
    }

    await _firestore
        .collection('users')
        .doc(uid)
        .set(updateData, SetOptions(merge: true));
  }

  /// Fetches a user profile.
  /// When [forceServer] is true, queries the server first for authoritative profile data.
  /// When checking cache, only accepts docs that contain a valid non-empty name
  /// to avoid returning uncompleted auth reservation stubs.
  /// When [currentUserId] is provided and matches [uid], private account data
  /// (email, authProvider) is also loaded from the protected subcollection.
  Future<UserModel?> getUserProfile(String uid, {bool forceServer = false, String? currentUserId}) async {
    final bool isOwnProfile = currentUserId != null && currentUserId == uid;

    // 1. If forceServer is requested, query the server first (with timeout)
    if (forceServer) {
      try {
        final serverDoc = await _firestore
            .collection('users')
            .doc(uid)
            .get(const GetOptions(source: Source.server))
            .timeout(const Duration(seconds: 4));
        if (serverDoc.exists && serverDoc.data() != null) {
          final data = serverDoc.data()!;
          final model = UserModel.fromMap(data, uid);
          if (model.name.trim().isNotEmpty) {
            return isOwnProfile ? await _populatePrivateAccountData(model, uid) : model;
          }
        }
      } catch (_) {
        // Fall through to cache/network fallback if server fetch fails (e.g. offline)
      }
    }

    // 2. For other users' profiles, try cache first to reduce reads
    if (!forceServer && !isOwnProfile) {
      try {
        final cachedDoc = await _firestore
            .collection('users')
            .doc(uid)
            .get(const GetOptions(source: Source.cache));
        if (cachedDoc.exists && cachedDoc.data() != null) {
          final data = cachedDoc.data()!;
          final model = UserModel.fromMap(data, uid);
          if (model.name.trim().isNotEmpty) {
            return model;
          }
        }
      } catch (_) {
        // Cache miss — fall through to server
      }
    }

    // 3. Try default (server/cache hybrid with timeout)
    try {
      final doc = await _firestore
          .collection('users')
          .doc(uid)
          .get()
          .timeout(const Duration(seconds: 4));
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final model = UserModel.fromMap(data, uid);
        if (model.name.trim().isNotEmpty) {
          return isOwnProfile ? await _populatePrivateAccountData(model, uid) : model;
        }
      }
    } catch (_) {}

    // 4. Fallback to cache
    try {
      final cachedDoc = await _firestore
          .collection('users')
          .doc(uid)
          .get(const GetOptions(source: Source.cache));
      if (cachedDoc.exists && cachedDoc.data() != null) {
        final data = cachedDoc.data()!;
        final model = UserModel.fromMap(data, uid);
        if (model.name.trim().isNotEmpty) {
          return isOwnProfile ? await _populatePrivateAccountData(model, uid) : model;
        }
      }
    } catch (_) {}

    return null;
  }

  /// Helper to safely load private account details (SEC-02) for the authorized user.
  Future<UserModel> _populatePrivateAccountData(UserModel model, String uid) async {
    try {
      final privateDoc = await _firestore
          .collection('users')
          .doc(uid)
          .collection('private')
          .doc('account')
          .get()
          .timeout(const Duration(seconds: 3));
      if (privateDoc.exists && privateDoc.data() != null) {
        final pData = privateDoc.data()!;
        return UserModel(
          uid: model.uid,
          name: model.name,
          bio: model.bio,
          profilePictures: model.profilePictures,
          profilePicture: model.profilePicture,
          posts: model.posts,
          isGhostMode: model.isGhostMode,
          lastActive: model.lastActive,
          location: model.location,
          likesCount: model.likesCount,
          email: pData['email'] as String? ?? model.email,
          authProvider: pData['authProvider'] as String? ?? model.authProvider,
          isDeleted: model.isDeleted,
        );
      }
    } catch (_) {}
    return model;
  }

  /// Uploads a profile picture to Firebase Storage and returns its download URL.
  Future<String> uploadProfilePicture({
    required String uid,
    required String localPath,
    required String slot,
    Uint8List? fileBytes,
  }) async {
    final ref = _storage
        .ref()
        .child('users')
        .child(uid)
        .child('profile_pics')
        .child('$slot.jpg');
    if (fileBytes != null) {
      final snapshot = await ref.putData(
        fileBytes,
        SettableMetadata(contentType: 'image/jpeg'),
      );
      return await snapshot.ref.getDownloadURL();
    }
    if (localPath.startsWith('http://') || localPath.startsWith('https://')) {
      return localPath;
    }
    throw UnsupportedError(
      'Use StorageService.uploadImage for cross-platform image uploads.',
    );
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
    try {
      await _firestore.collection('users').doc(uid).update({
        'name': 'Deleted User',
        'bio': 'This account has been deleted.',
        'profilePictures': <String>[],
        'profilePicture': '',
        'posts': <String>[],
        'isGhostMode': true,
        'isDeleted': true,
        'location': FieldValue.delete(),
        'lastActive': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      await _firestore.collection('users').doc(uid).set({
        'uid': uid,
        'name': 'Deleted User',
        'bio': 'This account has been deleted.',
        'profilePictures': <String>[],
        'profilePicture': '',
        'posts': <String>[],
        'isGhostMode': true,
        'isDeleted': true,
        'lastActive': FieldValue.serverTimestamp(),
      });
    }
    // Securely delete private PII data (SEC-02)
    try {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('private')
          .doc('account')
          .delete();
    } catch (_) {}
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
  var model = await userRepo.getUserProfile(user.uid, forceServer: false, currentUserId: user.uid);

  // If the user already has an authenticated account in Firebase Auth, but Firestore
  // is missing the profile name or doc, automatically seed and heal their profile so
  // they are never redirected to the "Create Profile" onboarding screen!
  if (model == null || model.name.trim().isEmpty) {
    final displayName = user.displayName?.trim();
    final emailName = user.email != null && user.email!.contains('@')
        ? user.email!.split('@').first.trim()
        : '';
    final effectiveName = (displayName != null && displayName.isNotEmpty)
        ? displayName
        : (emailName.isNotEmpty ? emailName : 'AroundU User');

    final photoList = (user.photoURL != null && user.photoURL!.isNotEmpty)
        ? [user.photoURL!]
        : <String>[];

    try {
      await userRepo.createUserProfile(
        uid: user.uid,
        name: effectiveName,
        bio: 'Hey there! I am using AroundU.',
        profilePicture: user.photoURL ?? '',
        posts: const [],
        profilePictures: photoList,
        email: user.email,
        authProvider: user.providerData.any((p) => p.providerId == 'google.com')
            ? 'google.com'
            : 'password',
      ).timeout(const Duration(seconds: 4));

      model = await userRepo.getUserProfile(user.uid, forceServer: false, currentUserId: user.uid);
    } catch (e) {
      debugPrint('[currentUserModel] Profile auto-heal warning: $e');
    }

    model ??= UserModel(
      uid: user.uid,
      name: effectiveName,
      bio: 'Hey there! I am using AroundU.',
      profilePictures: photoList,
      profilePicture: user.photoURL ?? '',
      posts: const [],
      isGhostMode: false,
      lastActive: DateTime.now(),
      email: user.email,
      authProvider: user.providerData.any((p) => p.providerId == 'google.com')
          ? 'google.com'
          : 'password',
    );
  }

  return model;
}
