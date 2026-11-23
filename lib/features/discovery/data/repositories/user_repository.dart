import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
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
  final SupabaseClient _client;

  UserRepository({SupabaseClient? client})
      : _client = client ?? SupabaseConfig.client;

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

    final publicData = <String, dynamic>{
      'id': uid,
      'name': sanitizedName,
      'bio': sanitizedBio,
      'profile_picture': cleanPfp,
      'photos': effectivePictures,
      'is_ghost_mode': false,
      'is_deleted': false,
      'email': cleanEmail,
      'last_active': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    };

    await _client.from('users').upsert(publicData);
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
      'last_active': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    };

    if (profilePicture != null) {
      updateData['profile_picture'] = profilePicture.trim();
    }

    if (profilePictures != null) {
      updateData['photos'] = profilePictures;
    } else if (profilePicture != null || posts != null) {
      final pfp = (profilePicture != null) ? profilePicture.trim() : '';
      final postList =
          posts?.where((p) => p.trim().isNotEmpty).toList() ?? <String>[];
      updateData['photos'] = pfp.isNotEmpty
          ? [pfp, ...postList]
          : (postList.isNotEmpty ? ['', ...postList] : <String>[]);
    }

    await _client.from('users').update(updateData).eq('id', uid);
  }

  Future<UserModel?> getUserProfile(
    String uid, {
    bool forceServer = false,
    String? currentUserId,
  }) async {
    try {
      final res =
          await _client.from('users').select().eq('id', uid).maybeSingle();
      if (res != null) {
        final model = UserModel.fromMap(Map<String, dynamic>.from(res), uid);
        if (model.name.trim().isNotEmpty) {
          return model;
        }
      }
    } catch (e) {
      debugPrint('[UserRepository] getUserProfile error: $e');
    }
    return null;
  }

  Future<String> uploadProfilePicture({
    required String uid,
    required String localPath,
    required String slot,
    Uint8List? fileBytes,
  }) async {
    if (fileBytes != null) {
      final key = 'profiles/$uid/$slot.jpg';
      await _client.storage.from('avatars').uploadBinary(
            key,
            fileBytes,
            fileOptions: const FileOptions(
              contentType: 'image/jpeg',
              upsert: true,
            ),
          );
      return _client.storage.from('avatars').getPublicUrl(key);
    }
    if (localPath.startsWith('http://') || localPath.startsWith('https://')) {
      return localPath;
    }
    throw UnsupportedError(
      'Use StorageService.uploadImage for cross-platform image uploads.',
    );
  }

  Future<void> updateGhostMode(String uid, bool isGhostMode) async {
    await _client.from('users').update({
      'is_ghost_mode': isGhostMode,
      'last_active': DateTime.now().toIso8601String(),
    }).eq('id', uid);
  }

  Future<void> deleteUserStorageData(String uid) async {
    try {
      final files = await _client.storage.from('avatars').list(path: uid);
      final paths = files.map((f) => '$uid/${f.name}').toList();
      if (paths.isNotEmpty) {
        await _client.storage.from('avatars').remove(paths);
      }
    } catch (_) {}
  }

  Future<void> scrubAndDeactivateAccount(String uid) async {
    try {
      await _client.from('users').update({
        'name': 'Deleted User',
        'bio': 'This account has been deleted.',
        'photos': <String>[],
        'profile_picture': '',
        'is_ghost_mode': true,
        'is_deleted': true,
        'last_active': DateTime.now().toIso8601String(),
      }).eq('id', uid);
    } catch (_) {}
  }
}

@riverpod
UserRepository userRepository(UserRepositoryRef ref) {
  return UserRepository();
}

@riverpod
Future<UserModel?> currentUserModel(CurrentUserModelRef ref) async {
  ref.keepAlive();
  final authState = ref.watch(authStateChangesProvider);
  final user = authState.valueOrNull;
  if (user == null) return null;

  final userRepo = ref.watch(userRepositoryProvider);
  var model = await userRepo.getUserProfile(user.id, currentUserId: user.id);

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
        uid: user.id,
        name: effectiveName,
        bio: '',
        profilePicture: user.photoURL ?? '',
        posts: const [],
        profilePictures: photoList,
        email: user.email,
        authProvider: 'password',
      ).timeout(const Duration(seconds: 4));

      model = await userRepo.getUserProfile(user.id, currentUserId: user.id);
    } catch (e) {
      debugPrint('[currentUserModel] Profile auto-heal warning: $e');
    }

    model ??= UserModel(
      uid: user.id,
      name: effectiveName,
      bio: '',
      profilePictures: photoList,
      profilePicture: user.photoURL ?? '',
      posts: const [],
      isGhostMode: false,
      lastActive: DateTime.now(),
      email: user.email,
      authProvider: 'password',
    );
  }

  return model;
}
