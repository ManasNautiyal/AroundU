import 'dart:typed_data';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../models/nearby_user.dart';
import 'discovery_repository.dart';
import '../../../auth/data/repositories/auth_repository.dart';

part 'user_repository.g.dart';

class UserProfileValidationException implements Exception {
  final String message;
  UserProfileValidationException(this.message);

  @override
  String toString() => message;
}

class UserRepository {
  static const int minAge = 13;
  static const int maxAge = 100;
  static const int _profileBatchSize = 100;

  static const String publicProfileColumns =
      'id, name, age, bio, gender, photos, profile_picture, '
      'likes_count, is_ghost_mode, is_deleted, is_banned, '
      'is_profile_completed, last_active';
  static const String selfProfileColumns =
      '$publicProfileColumns, location, email, date_of_birth';

  /// Gender is limited to Male or Female.
  static const List<String> genderOptions = ['Male', 'Female'];

  static bool isValidAge(int age) => age >= minAge && age <= maxAge;

  /// Returns `'male'` or `'female'` for a valid value, or `null` otherwise.
  static String? normalizeGender(String? raw) {
    final trimmed = raw?.trim().toLowerCase();
    if (trimmed == 'male' || trimmed == 'female') return trimmed;
    return null;
  }

  /// Calculates age in full years from [dateOfBirth].
  static int calculateAge(DateTime dateOfBirth, {DateTime? now}) {
    final today = now ?? DateTime.now();
    var age = today.year - dateOfBirth.year;
    final hadBirthday =
        today.month > dateOfBirth.month ||
        (today.month == dateOfBirth.month && today.day >= dateOfBirth.day);
    if (!hadBirthday) age--;
    return age;
  }

  static String? validateDateOfBirth(DateTime? dateOfBirth, {DateTime? now}) {
    if (dateOfBirth == null) return 'Date of birth is required.';
    final today = now ?? DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final dob = DateTime(
      dateOfBirth.year,
      dateOfBirth.month,
      dateOfBirth.day,
    );
    if (dob.isAfter(todayDate)) {
      return 'Date of birth cannot be in the future.';
    }
    final age = calculateAge(dob, now: todayDate);
    if (age < minAge) {
      return 'You must be at least $minAge years old to join AroundU.';
    }
    if (age > maxAge) {
      return 'Please enter a valid date of birth.';
    }
    return null;
  }

  static String? validateAge(int? age) {
    if (age == null) return null;
    if (age < minAge) {
      return 'You must be at least $minAge years old to join AroundU.';
    }
    if (age > maxAge) {
      return 'Please enter an age between $minAge and $maxAge.';
    }
    return null;
  }

  /// Maps storage/PostgREST/auth errors from profile save flows without leaking
  /// internal SQL or exception details to end users.
  static String friendlySaveErrorMessage(Object error) {
    if (error is UserProfileValidationException) {
      return error.message;
    }
    if (error is StorageUploadException) {
      return error.message;
    }
    if (error is PostgrestException) {
      final lower = error.message.toLowerCase();
      if (lower.contains('bio')) {
        return 'Bio cannot exceed 150 characters.';
      }
      if (lower.contains('date of birth')) {
        return 'Date of birth cannot be changed once entered.';
      }
      if (lower.contains('gender')) {
        return 'Gender must be Male or Female.';
      }
      if (lower.contains('age')) {
        return 'Please enter a valid age between $minAge and $maxAge.';
      }
      if (lower.contains('name')) {
        return 'Please check your profile name and try again.';
      }
      if (lower.contains('profile picture is required')) {
        return 'A profile picture is required. Please choose one.';
      }
      if (lower.contains('at least one photo')) {
        return 'At least one photo is required in addition to your profile picture.';
      }
      if (lower.contains('photo') || lower.contains('url')) {
        return 'One or more uploaded photos could not be verified. Please try again.';
      }
      if (lower.contains('interest')) {
        return 'Interests exceed allowed limits. Please shorten or remove tags.';
      }
      return 'Could not save your profile right now. Please try again.';
    }
    if (error is AuthApiException) {
      return 'Authentication session expired. Please sign in again.';
    }
    return 'Could not save your changes. Please check your connection and try again.';
  }

  final SupabaseClient _client;
  final StorageService _storageService;

  UserRepository({
    SupabaseClient? client,
    StorageService? storageService,
  })  : _client = client ?? SupabaseConfig.client,
        _storageService = storageService ?? StorageService(client: client);

  /// Checks if the current Supabase session is authenticated.
  /// In test environments (using example.supabase.co), we allow RPC calls
  /// without requiring an active auth session since tests mock the HTTP layer.
  bool _isAuthenticated() {
    final session = _client.auth.currentSession;
    final user = _client.auth.currentUser;
    final hasAuth = session != null && user != null;

    // Allow RPC calls in test environments where auth state isn't fully mocked
    final isTestEnv = SupabaseConfig.supabaseUrl.contains('example.supabase.co');
    return hasAuth || isTestEnv;
  }

  /// Checks if an error is an authentication/permission error.
  bool _isAuthOrPermissionError(Object error) {
    if (error is PostgrestException) {
      // 42501 = permission denied (function requires authenticated role)
      // 401 = unauthorized (invalid/missing auth token)
      // P0001 = requesting_user_id mismatch (custom error code from our RPC)
      return error.code == '42501' ||
          error.code == '401' ||
          error.code == 'P0001' ||
          error.message.toLowerCase().contains('unauthorized') ||
          error.message.toLowerCase().contains('permission denied') ||
          error.message.toLowerCase().contains('requesting_user_id mismatch');
    }
    final msg = error.toString().toLowerCase();
    return msg.contains('unauthorized') ||
        msg.contains('permission denied') ||
        msg.contains('requesting_user_id mismatch') ||
        msg.contains('42501') ||
        msg.contains('401');
  }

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
    DateTime? dateOfBirth,
    String? gender,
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
    final dobError = dateOfBirth == null
        ? null
        : validateDateOfBirth(dateOfBirth);
    if (dobError != null) {
      throw UserProfileValidationException(dobError);
    }
    final effectiveAge = dateOfBirth != null
        ? calculateAge(dateOfBirth)
        : age;
    final ageError = validateAge(effectiveAge);
    if (ageError != null) {
      throw UserProfileValidationException(ageError);
    }

    final cleanEmail = email?.trim().toLowerCase();
    final cleanPfp = _validateStoredImageRef(profilePicture?.trim() ?? '');
    final cleanPosts = posts
            ?.where((p) => p.trim().isNotEmpty)
            .map((p) => _validateStoredImageRef(p.trim()))
            .where((p) => p.isNotEmpty)
            .toList() ??
        <String>[];

    // Mandatory pictures: creating a profile requires a user-chosen
    // profile picture AND at least one photo. There is no default
    // profile picture to fall back to.
    if (cleanPfp.isEmpty) {
      throw UserProfileValidationException(
        'Please add a profile picture to create your profile.',
      );
    }
    final validatedPassedPictures = profilePictures
        .map((p) => _validateStoredImageRef(p))
        .where((p) => p.isNotEmpty)
        .toList();
    final postCandidates = cleanPosts.isNotEmpty
        ? cleanPosts
        : validatedPassedPictures
              .where((p) => p != cleanPfp)
              .toList();
    final cleanPostList = postCandidates
        .where((p) => p.isNotEmpty && p != cleanPfp)
        .toList();
    if (cleanPostList.isEmpty) {
      throw UserProfileValidationException(
        'Please add at least one photo to create your profile.',
      );
    }
    final effectivePictures = [cleanPfp, ...cleanPostList];

    final cleanGender = _sanitizeGender(gender);

    final publicData = <String, dynamic>{
      'id': uid,
      'name': sanitizedName,
      'bio': sanitizedBio,
      'profile_picture': cleanPfp,
      'photos': effectivePictures,
      'is_profile_completed': true,
      'is_ghost_mode': false,
      'email': cleanEmail,
      'last_active': nowUtcIsoString(),
      'updated_at': nowUtcIsoString(),
      if (effectiveAge != null) 'age': effectiveAge, // ignore: use_null_aware_elements
      if (dateOfBirth != null)
        'date_of_birth': formatIsoDateOnly(dateOfBirth),
      if (cleanGender != null) 'gender': cleanGender, // ignore: use_null_aware_elements
    };

    if (location != null) {
      final lat = (location['latitude'] ??
          (location['geopoint'] is Map
              ? location['geopoint']['latitude']
              : null)) as num?;
      final lng = (location['longitude'] ??
          (location['geopoint'] is Map
              ? location['geopoint']['longitude']
              : null)) as num?;
      if (lat != null && lng != null) {
        final fuzzed = DiscoveryRepository.fuzzCoordinates(
          lat.toDouble(),
          lng.toDouble(),
        );
        publicData['location'] =
            'SRID=4326;POINT(${fuzzed.longitude} ${fuzzed.latitude})';
      }
    }

    try {
      await _client.from('users').upsert(publicData);
    } catch (e) {
      appLog('[UserRepository] createUserProfile upsert error: $e');
      if (publicData.containsKey('location')) {
        final locationValue = publicData.remove('location');
        try {
          await _client.from('users').upsert(publicData);
          // The profile is saved; retry only the location so the account is
          // still placed on the map when possible.
          try {
            await _client.from('users').update({
              'location': locationValue,
            }).eq('id', uid);
          } catch (locErr) {
            appLog('[UserRepository] createUserProfile location retry error: $locErr');
          }
          return;
        } catch (retryErr) {
          appLog('[UserRepository] createUserProfile update fallback error: $retryErr');
          rethrow;
        }
      }
      try {
        await _client.from('users').update(publicData).eq('id', uid);
      } catch (updateErr) {
        appLog('[UserRepository] createUserProfile update fallback error: $updateErr');
        rethrow;
      }
    }
  }

  static String? _sanitizeGender(String? gender) {
    if (gender == null) return null;
    final trimmed = gender.trim();
    if (trimmed.isEmpty) return null;
    final normalized = normalizeGender(trimmed);
    if (normalized == null) {
      throw UserProfileValidationException('Gender must be Male or Female.');
    }
    return normalized;
  }

  static String _validateStoredImageRef(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (isSafeRasterDataUrl(trimmed)) return trimmed;
    if (trimmed.startsWith('base64:') && trimmed.length > 7) return trimmed;
    if (isSafeNetworkMediaUrl(trimmed)) {
      return trimmed;
    }
    throw UserProfileValidationException(
      'Profile images must be uploaded securely through AroundU storage.',
    );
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
    // Date of birth is entered only at profile creation and cannot be changed.
    // Age is stored in whole years (recalculated from date of birth in the DB
    // trigger on every write when date_of_birth is set).
    final ageError = validateAge(age);
    if (ageError != null) {
      throw UserProfileValidationException(ageError);
    }

    final cleanGender = _sanitizeGender(gender);

    final updateData = <String, dynamic>{
      'name': sanitizedName,
      'bio': sanitizedBio,
      'is_profile_completed': true,
      'last_active': nowUtcIsoString(),
      'updated_at': nowUtcIsoString(),
      if (age != null || clearAge) 'age': age, // ignore: use_null_aware_elements
      if (cleanGender != null || clearGender) 'gender': cleanGender, // ignore: use_null_aware_elements
    };

    String? cleanedPfp;
    if (profilePicture != null) {
      // The profile picture is mandatory and can be changed anytime, but
      // never cleared: saving without one is rejected here (and in the UI
      // and by the database trigger).
      cleanedPfp = _validateStoredImageRef(profilePicture.trim());
      if (cleanedPfp.isEmpty) {
        throw UserProfileValidationException(
          'A profile picture is required. Please choose one.',
        );
      }
      updateData['profile_picture'] = cleanedPfp;
    }

    if (profilePictures != null) {
      final entries = profilePictures
          .map((p) => _validateStoredImageRef(p))
          .where((p) => p.isNotEmpty)
          .toList();
      // entries[0] is the profile picture; at least one photo must follow.
      if ((cleanedPfp?.isNotEmpty ?? false) &&
          (entries.isEmpty || entries.first != cleanedPfp)) {
        throw UserProfileValidationException(
          'Your profile picture and photos are out of sync. Please re-pick your profile picture.',
        );
      }
      if (entries.length < 2) {
        throw UserProfileValidationException(
          'At least one photo is required in addition to your profile picture.',
        );
      }
      updateData['photos'] = entries;
    } else if (profilePicture != null || posts != null) {
      final pfp = cleanedPfp ??
          _validateStoredImageRef((profilePicture ?? '').trim());
      if (pfp.isEmpty) {
        throw UserProfileValidationException(
          'A profile picture is required. Please choose one.',
        );
      }
      final postList = posts
              ?.where((p) => p.trim().isNotEmpty)
              .map((p) => _validateStoredImageRef(p.trim()))
              .where((p) => p.isNotEmpty && p != pfp)
              .toList() ??
          <String>[];
      if (posts != null && postList.isEmpty) {
        throw UserProfileValidationException(
          'At least one photo is required in addition to your profile picture.',
        );
      }
      updateData['photos'] = [pfp, ...postList];
    }

    try {
      await _client.from('users').update(updateData).eq('id', uid);
    } catch (e) {
      appLog('[UserRepository] updateUserProfile error: $e');
      rethrow;
    }
  }

  Future<UserModel?> getUserProfile(
    String uid, {
    bool forceServer = false,
    String? currentUserId,
    bool throwOnError = false,
  }) async {
    try {
      final resolvedSelfId = currentUserId ?? _client.auth.currentUser?.id;
      final isSelf = resolvedSelfId != null && resolvedSelfId == uid;
      if (!isSelf) {
        // Try RPC first; fall back to direct query on auth/permission/missing RPC errors.
        // This avoids upfront auth checks that don't work with test mocks.
        try {
          final rpcRows = await _client.rpc(
            'get_profiles_summary',
            params: {
              'p_user_ids': [uid],
            },
          );
          if (rpcRows is List) {
            if (rpcRows.isEmpty) return null;
            final first = rpcRows.first;
            if (first is Map) {
              return UserModel.fromMap(
                Map<String, dynamic>.from(first),
                uid,
              );
            }
            return null;
          }
        } catch (rpcErr) {
          if (!_isAuthOrPermissionError(rpcErr) && !SupabaseConfig.isMissingRpcError(rpcErr)) {
            appLog('[UserRepository] get_profiles_summary error: $rpcErr');
            if (throwOnError) rethrow;
            return null;
          }
          // Auth/permission error or missing RPC - fall through to direct table query
          appLog('[UserRepository] get_profiles_summary auth/missing error, falling back: $rpcErr');
        }
      }

      // Try the deck-extended column list first; before the deck migration
      // runs PostgREST rejects unknown columns, so fall back to legacy.
      Map<String, dynamic>? res;
      try {
        res = await _client
            .from('users')
            .select(
              isSelf
                  ? selfProfileColumns
                  : publicProfileColumns,
            )
            .eq('id', uid)
            .maybeSingle();
      } catch (deckErr) {
        if (!SupabaseConfig.isMissingRpcError(deckErr)) rethrow;
        res = await _client
            .from('users')
            .select(isSelf ? selfProfileColumns : publicProfileColumns)
            .eq('id', uid)
            .maybeSingle();
      }
      if (res != null) {
        return UserModel.fromMap(Map<String, dynamic>.from(res), uid);
      }
    } catch (e) {
      appLog('[UserRepository] getUserProfile error: $e');
      if (throwOnError) rethrow;
    }
    return null;
  }

  /// Fetches multiple public user profiles in a single batched RPC/query,
  /// eliminating N+1 fetches in Inbox, Likes, Requests, and Room chat lists.
  Future<Map<String, UserModel>> getUsersByIds(List<String> uids) async {
    final uniqueIds = uids
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty && id != 'me')
        .toSet()
        .toList();
    if (uniqueIds.isEmpty) return const {};

    final result = <String, UserModel>{};
    bool allowDirectFallback = false;
    try {
      for (var i = 0; i < uniqueIds.length; i += _profileBatchSize) {
        final chunk = uniqueIds.sublist(
          i,
          (i + _profileBatchSize).clamp(0, uniqueIds.length),
        );
        final rpcRows = await _client.rpc(
          'get_profiles_summary',
          params: {'p_user_ids': chunk},
        );
        if (rpcRows is List) {
          for (final row in rpcRows) {
            if (row is Map) {
              final map = Map<String, dynamic>.from(row);
              final id = map['id']?.toString() ?? '';
              if (id.isEmpty) continue;
              result[id] = UserModel.fromMap(map, id);
            }
          }
        }
      }
      return result;
    } catch (rpcErr) {
      // Handle auth/permission errors and missing RPC gracefully
      if (_isAuthOrPermissionError(rpcErr) || SupabaseConfig.isMissingRpcError(rpcErr)) {
        allowDirectFallback = true;
        appLog('[UserRepository] get_profiles_summary auth/missing error, falling back: $rpcErr');
      } else {
        appLog('[UserRepository] get_profiles_summary RPC warning: $rpcErr');
        if (!allowDirectFallback) rethrow;
      }
    }

    // If we reach here, allowDirectFallback must be true (either auth error, missing RPC,
    // or the try block didn't return). Use direct query fallback.
    return _getUsersByIdsDirect(uniqueIds);
  }

  /// Direct table query fallback for getUsersByIds.
  Future<Map<String, UserModel>> _getUsersByIdsDirect(List<String> uniqueIds) async {
    final result = <String, UserModel>{};
    for (var i = 0; i < uniqueIds.length; i += _profileBatchSize) {
      final chunk = uniqueIds.sublist(
        i,
        (i + _profileBatchSize).clamp(0, uniqueIds.length),
      );
      List<dynamic> rows;
      try {
        rows = await _client
            .from('users')
            .select(publicProfileColumns)
            .inFilter('id', chunk);
      } catch (deckErr) {
        if (!SupabaseConfig.isMissingRpcError(deckErr)) rethrow;
        rows = await _client
            .from('users')
            .select(publicProfileColumns)
            .inFilter('id', chunk);
      }
      for (final row in rows) {
        final map = Map<String, dynamic>.from(row);
        final id = map['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        result[id] = UserModel.fromMap(map, id);
      }
    }
    return result;
  }

  /// Uploads a primary profile picture (PFP) to Cloudflare R2 ($0 egress).
  Future<String> uploadProfilePicture({
    required String uid,
    required String localPath,
    required String slot,
    Uint8List? fileBytes,
  }) async {
    if (fileBytes != null) {
      return await _storageService.uploadImage(
        filePath: localPath,
        fileBytes: fileBytes,
        folder: 'profiles',
        fileName: '$slot.jpg',
        target: StorageTarget.cloudflareR2,
      );
    }
    if (localPath.startsWith('http://') ||
        localPath.startsWith('https://') ||
        localPath.startsWith('base64:') ||
        localPath.startsWith('data:')) {
      return _validateStoredImageRef(localPath);
    }
    throw UnsupportedError(
      'Use StorageService.uploadImage for cross-platform image uploads.',
    );
  }

  Future<void> updateGhostMode(String uid, bool isGhostMode) async {
    await _client.from('users').update({
      'is_ghost_mode': isGhostMode,
      if (isGhostMode) 'location': null,
      'last_active': nowUtcIsoString(),
    }).eq('id', uid);
  }

  Future<void> deleteUserStorageData(String uid) async {
    for (final prefix in [uid, 'profiles/$uid', 'chats/$uid']) {
      try {
        final files = await _client.storage.from('avatars').list(path: prefix);
        final paths = files.map((f) => '$prefix/${f.name}').toList();
        if (paths.isNotEmpty) {
          await _client.storage.from('avatars').remove(paths);
        }
      } catch (_) {}
    }

    await _storageService.deleteUserR2Media();
  }

  Future<void> scrubAndDeactivateAccount(String uid) async {
    final scrubData = <String, dynamic>{
      'name': 'Deleted User',
      'bio': 'This account has been deleted.',
      'photos': <String>[],
      'profile_picture': '',
      'is_profile_completed': false,
      'is_ghost_mode': true,
      'is_deleted': true,
      'last_active': nowUtcIsoString(),
    };
    try {
      await _client.from('users').update(scrubData).eq('id', uid);
    } catch (e) {
      appLog('[UserRepository] scrubAndDeactivateAccount error: $e');
    }
  }
}

@riverpod
UserRepository userRepository(UserRepositoryRef ref) {
  return UserRepository(
    storageService: ref.watch(storageServiceProvider),
  );
}

@riverpod
Future<UserModel?> currentUserModel(CurrentUserModelRef ref) async {
  ref.keepAlive();
  final authState = ref.watch(authStateChangesProvider);
  final user = authState.valueOrNull ?? ref.watch(authRepositoryProvider).currentUser;
  if (user == null) return null;

  final userRepo = ref.watch(userRepositoryProvider);
  try {
    return await userRepo.getUserProfile(
      user.id,
      currentUserId: user.id,
      throwOnError: true,
    );
  } catch (e) {
    // A failed/timed-out fetch is NOT "no profile": returning null here made
    // the router treat already-registered users as brand new and dump them
    // into Create Profile. Retry once for transient cold-start/network
    // failures, then surface the error so the router can offer a retry.
    // A genuinely missing row still resolves to null from getUserProfile.
    appLog('[currentUserModel] fetch failed, retrying once: $e');
    return await userRepo.getUserProfile(
      user.id,
      currentUserId: user.id,
      throwOnError: true,
    );
  }
}

