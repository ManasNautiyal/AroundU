import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../discovery/data/repositories/discovery_repository.dart';
import '../../../discovery/data/repositories/user_repository.dart';

part 'onboarding_providers.g.dart';

/// State representation for the multi-step onboarding profile setup.
class OnboardingState {
  final int currentPage;
  final String name;
  final String bio;
  final int? age;
  final String? gender;
  final List<String> interests;
  final String? profilePicture;
  final List<String> posts; // Maximum 6 posts
  final bool isLoading;

  OnboardingState({
    this.currentPage = 0,
    this.name = '',
    this.bio = '',
    this.age,
    this.gender,
    this.interests = const [],
    this.profilePicture,
    this.posts = const [],
    this.isLoading = false,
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
    String? profilePicture,
    bool clearProfilePicture = false,
    List<String>? posts,
    bool? isLoading,
  }) {
    return OnboardingState(
      currentPage: currentPage ?? this.currentPage,
      name: name ?? this.name,
      bio: bio ?? this.bio,
      age: clearAge ? null : (age ?? this.age),
      gender: clearGender ? null : (gender ?? this.gender),
      interests: interests ?? this.interests,
      profilePicture: clearProfilePicture
          ? null
          : (profilePicture ?? this.profilePicture),
      posts: posts ?? this.posts,
      isLoading: isLoading ?? this.isLoading,
    );
  }

  /// Helper to check if step 1 (Basic Info) is valid and complete.
  /// Only name is required; bio, age, gender, interests are optional.
  /// If age is provided, user must be at least 18.
  bool get isBasicInfoValid =>
      name.trim().isNotEmpty && (age == null || (age! >= 18 && age! <= 100));

  /// Helper to check if a profile picture is set.
  bool get isPicturesValid => profilePicture != null;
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

    if (userModel != null && userModel.profilePicture.isNotEmpty) {
      initialPfp = userModel.profilePicture;
    } else if (user?.photoURL != null && user!.photoURL!.isNotEmpty) {
      initialPfp = user.photoURL;
    }

    // Seed name / avatar asynchronously if currentUserModelProvider resolves later,
    // without clobbering any form fields the user has already edited.
    ref.listen(currentUserModelProvider, (prev, next) {
      final loaded = next.valueOrNull;
      if (loaded == null) return;
      final loadedName = loaded.name.trim();
      final shouldSeedName = state.name.trim().isEmpty &&
          loadedName.isNotEmpty &&
          loadedName != 'AroundU User' &&
          loadedName != 'Deleted User';
      final shouldSeedPfp =
          state.profilePicture == null && loaded.profilePicture.isNotEmpty;
      if (shouldSeedName || shouldSeedPfp) {
        state = state.copyWith(
          name: shouldSeedName ? loadedName : null,
          profilePicture: shouldSeedPfp ? loaded.profilePicture : null,
        );
      }
    });

    return OnboardingState(name: initialName, profilePicture: initialPfp);
  }

  void setPage(int page) {
    if (page >= 0 && page <= 1) {
      state = state.copyWith(currentPage: page);
    }
  }

  void nextPage() {
    if (state.currentPage < 1) {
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
    if (trimmed.isNotEmpty && !state.interests.contains(trimmed) && state.interests.length < 10) {
      state = state.copyWith(interests: [...state.interests, trimmed]);
    }
  }

  void removeInterest(String interest) {
    state = state.copyWith(
      interests: state.interests.where((i) => i != interest).toList(),
    );
  }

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
    if (state.age != null && state.age! < 18) {
      throw UserProfileValidationException(
        'You must be at least 18 years old to join AroundU.',
      );
    }

    state = state.copyWith(isLoading: true);
    try {
      final userRepo = ref.read(userRepositoryProvider);
      final authRepo = ref.read(authRepositoryProvider);
      final uid = authRepo.currentUser?.uid;

      if (uid == null) {
        throw UserProfileValidationException('Please sign in to finish setting up your profile.');
      }

      final storageSvc = ref.read(storageServiceProvider);

      // Process image upload via StorageService (Cloudflare R2 direct SigV4 -> Firebase Storage)
      Future<String> uploadOrEncode(String path, String slot) async {
        final cached = XFileCache.get(path) ?? XFileCache.get(path.trim());
        return await storageSvc.uploadImage(
          filePath: path,
          fileBytes: cached,
          folder: 'profiles',
          fileName: '${uid}_${slot}_${DateTime.now().millisecondsSinceEpoch}.jpg',
        );
      }

      // Profile Picture
      String? slot0Url;
      if (state.profilePicture != null) {
        slot0Url = await uploadOrEncode(state.profilePicture!, 'pfp');
      }

      // Posts (up to 6) processed concurrently
      final List<String> uploadedPosts = await Future.wait(
        state.posts.asMap().entries.map(
          (entry) => uploadOrEncode(entry.value, 'post_${entry.key}'),
        ),
      );

      // Assemble final profilePictures:
      // - Index 0: Profile Picture (or '' if none set)
      // - Indices 1..: Posts
      final List<String> finalPictures = [];
      if (slot0Url != null && slot0Url.isNotEmpty) {
        finalPictures.add(slot0Url);
        finalPictures.addAll(uploadedPosts);
      } else if (uploadedPosts.isNotEmpty) {
        finalPictures.add('');
        finalPictures.addAll(uploadedPosts);
      }

      final currentUser = authRepo.currentUser;
      final email = currentUser?.email?.trim().toLowerCase();
      final providerId = currentUser?.appMetadata['provider'] as String? ?? 'password';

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
          )
          .timeout(
            const Duration(seconds: 20),
            onTimeout: () => throw Exception(
              'Save timed out. Please check your internet connection and try again.',
            ),
          );

      state = state.copyWith(isLoading: false);
    } catch (e) {
      debugPrint('[OnboardingController] finishProfile error: $e');
      state = state.copyWith(isLoading: false);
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
