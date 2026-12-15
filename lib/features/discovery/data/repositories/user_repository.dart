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
      'id, name, age, bio, gender, interests, photos, profile_picture, '
      'likes_count, is_ghost_mode, is_deleted, is_banned, '
      'is_profile_completed, last_active';
  static const String selfProfileColumns = '$publicProfileColumns, location, email';

  /// Optional profile-deck columns (added by the profile-deck migration).
  /// Until that migration runs, selects using these columns fall back to the
  /// legacy column lists above and writes strip them (see below), so the app
  /// keeps working either way.
  static const String deckProfileColumns =
      'about_me, prompt_question, prompt_answer, favorite_song, '
      'favorite_movie, favorite_food, currently, looking_for, occupation';
  static const String publicProfileColumnsWithDeck =
      '$publicProfileColumns, $deckProfileColumns';
  static const String selfProfileColumnsWithDeck =
      '$selfProfileColumns, $deckProfileColumns';

  /// DB column names for the deck extras, stripped on retry when the
  /// profile-deck migration has not been applied yet.
  static const List<String> deckColumnKeys = [
    'about_me',
    'prompt_question',
    'prompt_answer',
    'favorite_song',
    'favorite_movie',
    'favorite_food',
    'currently',
    'looking_for',
    'occupation',
  ];

  // Length limits for the deck extras (mirrored by DB validation triggers).
  static const int maxAboutMeLength = 400;
  static const int maxPromptQuestionLength = 80;
  static const int maxPromptAnswerLength = 160;
  static const int maxFavoriteLength = 60;
  static const int maxCurrentlyLength = 80;
  static const int maxOccupationLength = 60;

  static bool _isUnknownDeckColumnError(Object error) {
    if (error is! PostgrestException) return false;
    final haystack = '${error.code ?? ''} ${error.message}'.toLowerCase();
    if (error.code == 'PGRST204' || error.code == '42703') return true;
    return deckColumnKeys.any(haystack.contains) &&
        (haystack.contains('column') || haystack.contains('schema cache'));
  }

  static String _cleanDeckField(String? value, int maxLength, String label) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.length > maxLength) {
      throw UserProfileValidationException(
        '$label cannot exceed $maxLength characters.',
      );
    }
    return trimmed;
  }

  static String _cleanLookingFor(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return '';
    for (final option in ProfileDeckOptions.lookingForOptions) {
      if (option.toLowerCase() == trimmed.toLowerCase()) return option;
    }
    throw UserProfileValidationException(
      'Please pick what you’re looking for from the list.',
    );
  }

  /// Builds the deck-extras payload for a write (all values may be '').
  static Map<String, dynamic> deckExtrasPayload({
    String aboutMe = '',
    String promptQuestion = '',
    String promptAnswer = '',
    String favoriteSong = '',
    String favoriteMovie = '',
    String favoriteFood = '',
    String currently = '',
    String lookingFor = '',
    String occupation = '',
  }) {
    return {
      'about_me': _cleanDeckField(aboutMe, maxAboutMeLength, 'About me'),
      'prompt_question': _cleanDeckField(
        promptQuestion,
        maxPromptQuestionLength,
        'Prompt',
      ),
      'prompt_answer': _cleanDeckField(
        promptAnswer,
        maxPromptAnswerLength,
        'Prompt answer',
      ),
      'favorite_song': _cleanDeckField(
        favoriteSong,
        maxFavoriteLength,
        'Favorite song',
      ),
      'favorite_movie': _cleanDeckField(
        favoriteMovie,
        maxFavoriteLength,
        'Favorite movie or show',
      ),
      'favorite_food': _cleanDeckField(
        favoriteFood,
        maxFavoriteLength,
        'Favorite food',
      ),
      'currently': _cleanDeckField(
        currently,
        maxCurrentlyLength,
        'Currently',
      ),
      'looking_for': _cleanLookingFor(lookingFor),
      'occupation': _cleanDeckField(
        occupation,
        maxOccupationLength,
        'Occupation',
      ),
    };
  }

  static bool isValidAge(int age) => age >= minAge && age <= maxAge;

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
      if (lower.contains('about_me') ||
          lower.contains('prompt') ||
          lower.contains('favorite') ||
          lower.contains('currently') ||
          lower.contains('looking_for') ||
          lower.contains('occupation')) {
        return 'One of your profile highlights is too long. Please shorten it and try again.';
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
    String aboutMe = '',
    String promptQuestion = '',
    String promptAnswer = '',
    String favoriteSong = '',
    String favoriteMovie = '',
    String favoriteFood = '',
    String currently = '',
    String lookingFor = '',
    String occupation = '',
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
    final ageError = validateAge(age);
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
    final cleanInterests = _sanitizeInterests(interests) ?? <String>[];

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
      if (age != null) 'age': age, // ignore: use_null_aware_elements
      if (cleanGender != null) 'gender': cleanGender, // ignore: use_null_aware_elements
      'interests': cleanInterests,
      ...deckExtrasPayload(
        aboutMe: aboutMe,
        promptQuestion: promptQuestion,
        promptAnswer: promptAnswer,
        favoriteSong: favoriteSong,
        favoriteMovie: favoriteMovie,
        favoriteFood: favoriteFood,
        currently: currently,
        lookingFor: lookingFor,
        occupation: occupation,
      ),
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
      // Pre-migration fallback: strip deck extras (and location) and retry so
      // profile creation never breaks just because the SQL hasn't run yet.
      if (_isUnknownDeckColumnError(e)) {
        for (final key in deckColumnKeys) {
          publicData.remove(key);
        }
        appLog(
          '[UserRepository] Deck columns missing retrying without them. '
          'Run supabase/migrations/20261215000000_profile_deck_extras.sql to enable them.',
        );
        try {
          await _client.from('users').upsert(publicData);
          return;
        } catch (_) {
          // fall through to the legacy location/update fallbacks below
        }
      }
      if (publicData.containsKey('location')) {
        publicData.remove('location');
        try {
          await _client.from('users').upsert(publicData);
          return;
        } catch (retryErr) {
          if (!_isUnknownDeckColumnError(retryErr)) {
            // fall through to the update fallback below
          } else {
            for (final key in deckColumnKeys) {
              publicData.remove(key);
            }
          }
        }
      }
      try {
        await _client.from('users').update(publicData).eq('id', uid);
      } catch (updateErr) {
        if (_isUnknownDeckColumnError(updateErr)) {
          for (final key in deckColumnKeys) {
            publicData.remove(key);
          }
          await _client.from('users').update(publicData).eq('id', uid);
          return;
        }
        appLog('[UserRepository] createUserProfile update fallback error: $updateErr');
        rethrow;
      }
    }
  }

  static String? _sanitizeGender(String? gender) {
    if (gender == null) return null;
    final trimmed = gender.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.length > 40) {
      throw UserProfileValidationException(
        'Gender must be 40 characters or less.',
      );
    }
    return trimmed;
  }

  static List<String>? _sanitizeInterests(List<String>? interests) {
    if (interests == null) return null;
    final seen = <String>{};
    final result = <String>[];
    for (final raw in interests) {
      final clean = raw.trim();
      if (clean.isEmpty) continue;
      final clipped = clean.length > 40 ? clean.substring(0, 40) : clean;
      if (seen.add(clipped.toLowerCase())) {
        result.add(clipped);
        if (result.length >= 25) break;
      }
    }
    return result;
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
    List<String>? interests,
    String? aboutMe,
    String? promptQuestion,
    String? promptAnswer,
    String? favoriteSong,
    String? favoriteMovie,
    String? favoriteFood,
    String? currently,
    String? lookingFor,
    String? occupation,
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
    final ageError = validateAge(age);
    if (ageError != null) {
      throw UserProfileValidationException(ageError);
    }

    final cleanGender = _sanitizeGender(gender);
    final cleanInterests = _sanitizeInterests(interests);

    final updateData = <String, dynamic>{
      'name': sanitizedName,
      'bio': sanitizedBio,
      'is_profile_completed': true,
      'last_active': nowUtcIsoString(),
      'updated_at': nowUtcIsoString(),
      if (age != null || clearAge) 'age': age, // ignore: use_null_aware_elements
      if (cleanGender != null || clearGender) 'gender': cleanGender, // ignore: use_null_aware_elements
      if (cleanInterests != null) 'interests': cleanInterests, // ignore: use_null_aware_elements
      if (aboutMe != null || promptQuestion != null || promptAnswer != null ||
          favoriteSong != null || favoriteMovie != null || favoriteFood != null ||
          currently != null || lookingFor != null || occupation != null)
        ...deckExtrasPayload(
          aboutMe: aboutMe ?? '',
          promptQuestion: promptQuestion ?? '',
          promptAnswer: promptAnswer ?? '',
          favoriteSong: favoriteSong ?? '',
          favoriteMovie: favoriteMovie ?? '',
          favoriteFood: favoriteFood ?? '',
          currently: currently ?? '',
          lookingFor: lookingFor ?? '',
          occupation: occupation ?? '',
        ),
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
      if (!_isUnknownDeckColumnError(e)) rethrow;
      // Pre-migration fallback: profile core fields still save; deck extras
      // start working as soon as the migration SQL is run.
      appLog(
        '[UserRepository] Deck columns missing on update retrying without them.',
      );
      for (final key in deckColumnKeys) {
        updateData.remove(key);
      }
      await _client.from('users').update(updateData).eq('id', uid);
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
          if (!SupabaseConfig.isMissingRpcError(rpcErr)) {
            appLog('[UserRepository] get_profiles_summary error: $rpcErr');
            if (throwOnError) rethrow;
            return null;
          }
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
                  ? selfProfileColumnsWithDeck
                  : publicProfileColumnsWithDeck,
            )
            .eq('id', uid)
            .maybeSingle();
      } catch (deckErr) {
        if (!_isUnknownDeckColumnError(deckErr)) rethrow;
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
      allowDirectFallback = SupabaseConfig.isMissingRpcError(rpcErr);
      appLog('[UserRepository] get_profiles_summary RPC warning: $rpcErr');
      if (!allowDirectFallback) rethrow;
    }

    if (!allowDirectFallback) return result;

    for (var i = 0; i < uniqueIds.length; i += _profileBatchSize) {
      final chunk = uniqueIds.sublist(
        i,
        (i + _profileBatchSize).clamp(0, uniqueIds.length),
      );
      List<dynamic> rows;
      try {
        rows = await _client
            .from('users')
            .select(publicProfileColumnsWithDeck)
            .inFilter('id', chunk);
      } catch (deckErr) {
        if (!_isUnknownDeckColumnError(deckErr)) rethrow;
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
      'about_me': '',
      'prompt_question': '',
      'prompt_answer': '',
      'favorite_song': '',
      'favorite_movie': '',
      'favorite_food': '',
      'currently': '',
      'looking_for': '',
      'occupation': '',
      'interests': <String>[],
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
      if (!_isUnknownDeckColumnError(e)) return;
      for (final key in deckColumnKeys) {
        scrubData.remove(key);
      }
      try {
        await _client.from('users').update(scrubData).eq('id', uid);
      } catch (_) {}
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
