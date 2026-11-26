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
    int? age,
    String? gender,
    List<String>? interests,
  }) async {
    final sanitizedName = name.trim();
    final sanitizedBio = bio.trim();

    if (sanitizedName.isEmpty) {
      throw UserProfileValidationException(
        'Name cannot be empty. Please enter your first name.',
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
      'is_profile_completed': true,
      'is_ghost_mode': false,
      'email': cleanEmail,
      'last_active': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
      if (age != null) 'age': age, // ignore: use_null_aware_elements
      if (gender != null) 'gender': gender, // ignore: use_null_aware_elements
      'interests': interests ?? <String>[],
    };

    if (location != null) {
      final lat = location['latitude'] ??
          (location['geopoint'] is Map
              ? location['geopoint']['latitude']
              : null);
      final lng = location['longitude'] ??
          (location['geopoint'] is Map
              ? location['geopoint']['longitude']
              : null);
      if (lat != null && lng != null) {
        publicData['location'] = 'SRID=4326;POINT($lng $lat)';
      }
    }

    try {
      await _client.from('users').upsert(publicData);
    } catch (e) {
      debugPrint('[UserRepository] createUserProfile upsert error: $e');
      if (publicData.containsKey('location')) {
        publicData.remove('location');
        try {
          await _client.from('users').upsert(publicData);
          return;
        } catch (_) {}
      }
      try {
        await _client.from('users').update(publicData).eq('id', uid);
      } catch (updateErr) {
        debugPrint('[UserRepository] createUserProfile update fallback error: $updateErr');
        rethrow;
      }
    }
  }

  Future<void> updateUserProfile({
    required String uid,
    required String name,
    required String bio,
    String? profilePicture,
    List<String>? posts,
    List<String>? profilePictures,
    int? age,
    bool clearAge = false,
    String? gender,
    bool clearGender = false,
    List<String>? interests,
  }) async {
    final sanitizedName = name.trim();
    final sanitizedBio = bio.trim();

    if (sanitizedName.isEmpty) {
      throw UserProfileValidationException(
        'Name cannot be empty. Please enter your name.',
      );
    }
    if (sanitizedBio.length > 150) {
      throw UserProfileValidationException('Bio cannot exceed 150 characters.');
    }

    final updateData = <String, dynamic>{
      'name': sanitizedName,
      'bio': sanitizedBio,
      'is_profile_completed': true,
      'last_active': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
      if (age != null || clearAge) 'age': age, // ignore: use_null_aware_elements
      if (gender != null || clearGender) 'gender': gender, // ignore: use_null_aware_elements
      if (interests != null) 'interests': interests, // ignore: use_null_aware_elements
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
    bool throwOnError = false,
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
      if (throwOnError) rethrow;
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
              cacheControl: '31536000',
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
      final rootFiles = await _client.storage.from('avatars').list(path: uid);
      final rootPaths = rootFiles.map((f) => '$uid/${f.name}').toList();
      if (rootPaths.isNotEmpty) {
        await _client.storage.from('avatars').remove(rootPaths);
      }
    } catch (_) {}

    try {
      final profileFiles =
          await _client.storage.from('avatars').list(path: 'profiles/$uid');
      final profilePaths =
          profileFiles.map((f) => 'profiles/$uid/${f.name}').toList();
      if (profilePaths.isNotEmpty) {
        await _client.storage.from('avatars').remove(profilePaths);
      }
    } catch (_) {}

    try {
      final chatFiles =
          await _client.storage.from('avatars').list(path: 'chats/$uid');
      final chatPaths =
          chatFiles.map((f) => 'chats/$uid/${f.name}').toList();
      if (chatPaths.isNotEmpty) {
        await _client.storage.from('avatars').remove(chatPaths);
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
  final user = authState.valueOrNull ?? ref.watch(authRepositoryProvider).currentUser;
  if (user == null) return null;

  final userRepo = ref.watch(userRepositoryProvider);
  try {
    return await userRepo
        .getUserProfile(user.id, currentUserId: user.id)
        .timeout(const Duration(seconds: 5));
  } catch (e) {
    debugPrint('[currentUserModel] timeout or error: $e');
    return null;
  }
}
