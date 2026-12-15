import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../discovery/data/repositories/discovery_repository.dart';
import '../../../discovery/data/repositories/user_repository.dart';

part 'onboarding_providers.g.dart';

/// State representation for the multi-step onboarding profile setup.
class OnboardingState {
  /// Basic info → Make it yours (deck extras) → Pictures.
  static const int pageCount = 3;

  final int currentPage;
  final String name;
  final String bio;
  final int? age;
  final String? gender;
  final List<String> interests;
  // Optional profile-deck extras (Step 2: “Make it yours”).
  final String aboutMe;
  final String promptQuestion;
  final String promptAnswer;
  final String favoriteSong;
  final String favoriteMovie;
  final String favoriteFood;
  final String currently;
  final String lookingFor;
  final String occupation;
  final String? profilePicture;
  final List<String> posts; // Maximum 6 posts
  final bool isLoading;
  final String? loadingMessage;

  OnboardingState({
    this.currentPage = 0,
    this.name = '',
    this.bio = '',
    this.age,
    this.gender,
    this.interests = const [],
    this.aboutMe = '',
    this.promptQuestion = '',
    this.promptAnswer = '',
    this.favoriteSong = '',
    this.favoriteMovie = '',
    this.favoriteFood = '',
    this.currently = '',
    this.lookingFor = '',
    this.occupation = '',
    this.profilePicture,
    this.posts = const [],
    this.isLoading = false,
    this.loadingMessage,
  });

  OnboardingState copyWith({
    int? currentPage,
    String? name,
    String? bio,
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
    String? profilePicture,
    bool clearProfilePicture = false,
    List<String>? posts,
    bool? isLoading,
    String? loadingMessage,
    bool clearLoadingMessage = false,
  }) {
    return OnboardingState(
      currentPage: currentPage ?? this.currentPage,
      name: name ?? this.name,
      bio: bio ?? this.bio,
      age: clearAge ? null : (age ?? this.age),
      gender: clearGender ? null : (gender ?? this.gender),
      interests: interests ?? this.interests,
      aboutMe: aboutMe ?? this.aboutMe,
      promptQuestion: promptQuestion ?? this.promptQuestion,
      promptAnswer: promptAnswer ?? this.promptAnswer,
      favoriteSong: favoriteSong ?? this.favoriteSong,
      favoriteMovie: favoriteMovie ?? this.favoriteMovie,
      favoriteFood: favoriteFood ?? this.favoriteFood,
      currently: currently ?? this.currently,
      lookingFor: lookingFor ?? this.lookingFor,
      occupation: occupation ?? this.occupation,
      profilePicture: clearProfilePicture
          ? null
          : (profilePicture ?? this.profilePicture),
      posts: posts ?? this.posts,
      isLoading: isLoading ?? this.isLoading,
      loadingMessage: clearLoadingMessage
          ? null
          : (loadingMessage ?? this.loadingMessage),
    );
  }

  /// Helper to check if step 1 (Basic Info) is valid and complete.
  /// Only name is required; bio, age, gender, interests are optional.
  /// If age is provided, user must be between [UserRepository.minAge] and [UserRepository.maxAge].
  bool get isBasicInfoValid =>
      name.trim().isNotEmpty &&
      (age == null || UserRepository.isValidAge(age!));

  /// Helper to check if the mandatory pictures are set: a user-chosen
  /// profile picture AND at least one photo. Both are required to create
  /// a profile — there is no default picture to fall back to.
  bool get isPicturesValid =>
      (profilePicture?.trim().isNotEmpty ?? false) &&
      posts.any((p) => p.trim().isNotEmpty);
}

@riverpod
class OnboardingController extends _$OnboardingController {
  @override
  OnboardingState build() {
    final user = ref.watch(authRepositoryProvider).currentUser;
    final userModel = ref.read(currentUserModelProvider).valueOrNull;
    String initialName = '';
    String? initialPfp;

    if (userModel != null &&
        userModel.name.trim().isNotEmpty &&
        userModel.name.trim() != 'AroundU User' &&
        userModel.name.trim() != 'Deleted User') {
      initialName = userModel.name.trim();
    } else if (user != null) {
      if (user.displayName != null && user.displayName!.trim().isNotEmpty) {
        initialName = user.displayName!.trim();
      } else if (user.email != null && user.email!.contains('@')) {
        initialName = user.email!.split('@').first;
      }
    }

    // Only the user's own saved profile picture seeds the form. An OAuth
    // provider photo must never silently become the profile picture: the
    // user must explicitly choose a profile picture and a photo here.
    if (userModel != null && userModel.profilePicture.isNotEmpty) {
      initialPfp = userModel.profilePicture;
    }

    // Seed name / avatar asynchronously if currentUserModelProvider resolves later,
    // without clobbering any form fields the user has already edited.
    ref.listen(currentUserModelProvider, (prev, next) {
      final loaded = next.valueOrNull;
      if (loaded == null) return;
      final loadedName = loaded.name.trim();
      final shouldSeedName =
          state.name.trim().isEmpty &&
          loadedName.isNotEmpty &&
          loadedName != 'AroundU User' &&
          loadedName != 'Deleted User';
      final shouldSeedPfp =
          state.profilePicture == null && loaded.profilePicture.isNotEmpty;
      final shouldSeedPosts =
          state.posts.isEmpty && loaded.posts.isNotEmpty;
      // Existing registered users who land here (e.g. genuinely incomplete
      // profile) must see their saved basic info, not a blank form that
      // looks like creating a new account — and finishing must not wipe it.
      final seedBio = state.bio.trim().isEmpty && loaded.bio.trim().isNotEmpty;
      final seedAge = state.age == null && loaded.age != null;
      final seedGender =
          (state.gender == null || state.gender!.trim().isEmpty) &&
              (loaded.gender?.trim().isNotEmpty ?? false);
      final seedInterests =
          state.interests.isEmpty && loaded.interests.isNotEmpty;
      final shouldSeedDeck =
          state.aboutMe.isEmpty &&
          state.promptAnswer.isEmpty &&
          state.favoriteSong.isEmpty &&
          state.currently.isEmpty &&
          (loaded.aboutMe.isNotEmpty ||
              loaded.promptAnswer.isNotEmpty ||
              loaded.favoriteSong.isNotEmpty ||
              loaded.currently.isNotEmpty);
      if (shouldSeedName ||
          shouldSeedPfp ||
          shouldSeedPosts ||
          shouldSeedDeck ||
          seedBio ||
          seedAge ||
          seedGender ||
          seedInterests) {
        state = state.copyWith(
          name: shouldSeedName ? loadedName : null,
          bio: seedBio ? loaded.bio : null,
          age: seedAge ? loaded.age : null,
          gender: seedGender
              ? loaded.gender!.trim().toLowerCase()
              : null,
          interests: seedInterests ? loaded.interests : null,
          profilePicture: shouldSeedPfp ? loaded.profilePicture : null,
          posts: shouldSeedPosts ? loaded.posts : null,
          aboutMe: shouldSeedDeck ? loaded.aboutMe : null,
          promptQuestion: shouldSeedDeck ? loaded.promptQuestion : null,
          promptAnswer: shouldSeedDeck ? loaded.promptAnswer : null,
          favoriteSong: shouldSeedDeck ? loaded.favoriteSong : null,
          favoriteMovie: shouldSeedDeck ? loaded.favoriteMovie : null,
          favoriteFood: shouldSeedDeck ? loaded.favoriteFood : null,
          currently: shouldSeedDeck ? loaded.currently : null,
          lookingFor: shouldSeedDeck ? loaded.lookingFor : null,
          occupation: shouldSeedDeck ? loaded.occupation : null,
        );
      }
    });

    return OnboardingState(
      name: initialName,
      bio: userModel?.bio ?? '',
      age: userModel?.age,
      gender: userModel?.gender?.trim().toLowerCase(),
      interests: userModel?.interests ?? const [],
      profilePicture: initialPfp,
      posts: userModel?.posts ?? const [],
      aboutMe: userModel?.aboutMe ?? '',
      promptQuestion: userModel?.promptQuestion ?? '',
      promptAnswer: userModel?.promptAnswer ?? '',
      favoriteSong: userModel?.favoriteSong ?? '',
      favoriteMovie: userModel?.favoriteMovie ?? '',
      favoriteFood: userModel?.favoriteFood ?? '',
      currently: userModel?.currently ?? '',
      lookingFor: userModel?.lookingFor ?? '',
      occupation: userModel?.occupation ?? '',
    );
  }

  void setPage(int page) {
    if (page >= 0 && page < OnboardingState.pageCount) {
      state = state.copyWith(currentPage: page);
    }
  }

  void nextPage() {
    if (state.currentPage < OnboardingState.pageCount - 1) {
      state = state.copyWith(currentPage: state.currentPage + 1);
    }
  }

  void previousPage() {
    if (state.currentPage > 0) {
      state = state.copyWith(currentPage: state.currentPage - 1);
    }
  }

  void updateName(String name) {
    final trimmed = name.trim();
    final clamped = trimmed.length > 50 ? trimmed.substring(0, 50) : trimmed;
    state = state.copyWith(name: clamped);
  }

  void updateBio(String bio) {
    state = state.copyWith(
      bio: bio.substring(0, bio.length > 150 ? 150 : bio.length),
    );
  }

  void updateAge(int? age) {
    if (age == null) {
      state = state.copyWith(clearAge: true);
    } else {
      state = state.copyWith(age: age);
    }
  }

  void updateGender(String? gender) {
    if (gender == null) {
      state = state.copyWith(clearGender: true);
    } else {
      state = state.copyWith(gender: gender);
    }
  }

  void addInterest(String interest) {
    final trimmed = interest.trim();
    if (trimmed.isNotEmpty &&
        !state.interests.contains(trimmed) &&
        state.interests.length < 10) {
      state = state.copyWith(interests: [...state.interests, trimmed]);
    }
  }

  void removeInterest(String interest) {
    state = state.copyWith(
      interests: state.interests.where((i) => i != interest).toList(),
    );
  }

  // ── Profile-deck extras (Step 2) ────────────────────────────────────
  void updateAboutMe(String value) => state = state.copyWith(aboutMe: value);

  void setPromptQuestion(String? value) =>
      state = state.copyWith(promptQuestion: value?.trim() ?? '');

  void updatePromptAnswer(String value) =>
      state = state.copyWith(promptAnswer: value);

  void updateFavoriteSong(String value) =>
      state = state.copyWith(favoriteSong: value);

  void updateFavoriteMovie(String value) =>
      state = state.copyWith(favoriteMovie: value);

  void updateFavoriteFood(String value) =>
      state = state.copyWith(favoriteFood: value);

  void updateCurrently(String value) =>
      state = state.copyWith(currently: value);

  void setLookingFor(String? value) =>
      state = state.copyWith(lookingFor: value?.trim() ?? '');

  void updateOccupation(String value) =>
      state = state.copyWith(occupation: value);

  void setProfilePicture(String? path) {
    if (path == null) {
      state = state.copyWith(clearProfilePicture: true);
    } else {
      state = state.copyWith(profilePicture: path);
    }
  }

  void addPost(String path) {
    if (state.posts.length < 6) {
      state = state.copyWith(posts: [...state.posts, path]);
    }
  }

  void removePost(int index) {
    if (index >= 0 && index < state.posts.length) {
      final updated = List<String>.from(state.posts)..removeAt(index);
      state = state.copyWith(posts: updated);
    }
  }

  /// Real Supabase profile completion upload.
  Future<void> finishProfile() async {
    if (state.name.trim().isEmpty) {
      throw UserProfileValidationException(
        'Please enter your name before finishing.',
      );
    }
    final ageError = UserRepository.validateAge(state.age);
    if (ageError != null) {
      throw UserProfileValidationException(ageError);
    }

    if ((state.profilePicture?.trim().isNotEmpty ?? false) == false) {
      throw UserProfileValidationException(
        'Please add a profile picture before finishing.',
      );
    }
    if (!state.posts.any((p) => p.trim().isNotEmpty)) {
      throw UserProfileValidationException(
        'Please add at least one photo before finishing.',
      );
    }

    state = state.copyWith(
      isLoading: true,
      loadingMessage: 'Uploading your photos…',
    );
    try {
      final userRepo = ref.read(userRepositoryProvider);
      final authRepo = ref.read(authRepositoryProvider);
      final uid = authRepo.currentUser?.uid;

      if (uid == null) {
        throw UserProfileValidationException(
          'Please sign in to finish setting up your profile.',
        );
      }

      final storageSvc = ref.read(storageServiceProvider);
      final uploadedMedia = await storageSvc.uploadProfileMedia(
        uid: uid,
        profilePicture: state.profilePicture,
        posts: state.posts,
      );
      final slot0Url = uploadedMedia.profilePictureUrl;
      final uploadedPosts = uploadedMedia.postUrls;
      final finalPictures = uploadedMedia.allPictures;

      // Maintain the mandatory-photo rule through the upload: never save a
      // completed profile without a profile picture and at least one photo.
      if ((slot0Url?.trim().isNotEmpty ?? false) == false) {
        throw UserProfileValidationException(
          'Please add a profile picture before finishing.',
        );
      }
      if (!uploadedPosts.any((p) => p.trim().isNotEmpty && p != slot0Url)) {
        throw UserProfileValidationException(
          'Please add at least one photo before finishing.',
        );
      }

      final currentUser = authRepo.currentUser;
      final email = currentUser?.email?.trim().toLowerCase();
      final providerId =
          currentUser?.appMetadata['provider'] as String? ?? 'password';

      state = state.copyWith(loadingMessage: 'Setting up your location…');
      Map<String, dynamic>? locationData;
      try {
        final locService = ref.read(locationServiceProvider);
        final permission = await locService.checkPermission();
        if (permission == LocationPermission.always ||
            permission == LocationPermission.whileInUse) {
          final pos = await locService.getCurrentPosition().timeout(
            kIsWeb ? const Duration(seconds: 25) : const Duration(seconds: 10),
          );
          final fuzzedPoint = DiscoveryRepository.fuzzCoordinates(
            pos.latitude,
            pos.longitude,
          );
          locationData = {
            'latitude': fuzzedPoint.latitude,
            'longitude': fuzzedPoint.longitude,
          };
        }
      } catch (_) {}

      state = state.copyWith(loadingMessage: 'Saving your profile…');
      await userRepo
          .createUserProfile(
            uid: uid,
            name: state.name.trim(),
            bio: state.bio.trim(),
            profilePicture: slot0Url ?? '',
            posts: uploadedPosts,
            profilePictures: finalPictures,
            email: email,
            authProvider: providerId,
            location: locationData,
            age: state.age,
            gender: state.gender,
            interests: state.interests.isNotEmpty ? state.interests : null,
            aboutMe: state.aboutMe.trim(),
            promptQuestion: state.promptQuestion.trim(),
            promptAnswer: state.promptAnswer.trim(),
            favoriteSong: state.favoriteSong.trim(),
            favoriteMovie: state.favoriteMovie.trim(),
            favoriteFood: state.favoriteFood.trim(),
            currently: state.currently.trim(),
            lookingFor: state.lookingFor.trim(),
            occupation: state.occupation.trim(),
          )
          .timeout(
            const Duration(seconds: 20),
            onTimeout: () => throw Exception(
              'Save timed out. Please check your internet connection and try again.',
            ),
          );

      state = state.copyWith(isLoading: false, clearLoadingMessage: true);
    } catch (e) {
      appLog('[OnboardingController] finishProfile error: $e');
      state = state.copyWith(isLoading: false, clearLoadingMessage: true);
      rethrow;
    }
  }

  /// Finalizes onboarding routing after the user acknowledges the success dialog.
  Future<void> completeOnboarding() async {
    try {
      await SupabaseConfig.client.auth.updateUser(
        UserAttributes(data: {'profile_completed': true}),
      );
    } catch (_) {}
    ref.invalidate(currentUserModelProvider);
  }
}

@riverpod
class OnboardingStep extends _$OnboardingStep {
  @override
  int build() => 0;

  void setStep(int step) {
    state = step;
  }
}
