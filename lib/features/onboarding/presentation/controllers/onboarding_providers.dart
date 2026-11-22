import 'package:flutter/foundation.dart';
import 'package:geoflutterfire_plus/geoflutterfire_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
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
  final String? profilePicture;
  final List<String> posts; // Maximum 6 posts
  final bool isLoading;

  OnboardingState({
    this.currentPage = 0,
    this.name = '',
    this.bio = '',
    this.profilePicture,
    this.posts = const [],
    this.isLoading = false,
  });

  OnboardingState copyWith({
    int? currentPage,
    String? name,
    String? bio,
    String? profilePicture,
    bool clearProfilePicture = false,
    List<String>? posts,
    bool? isLoading,
  }) {
    return OnboardingState(
      currentPage: currentPage ?? this.currentPage,
      name: name ?? this.name,
      bio: bio ?? this.bio,
      profilePicture: clearProfilePicture
          ? null
          : (profilePicture ?? this.profilePicture),
      posts: posts ?? this.posts,
      isLoading: isLoading ?? this.isLoading,
    );
  }

  /// Helper to check if step 1 (Basic Info) is valid and complete.
  bool get isBasicInfoValid => name.trim().isNotEmpty && bio.trim().isNotEmpty;

  /// Helper to check if a profile picture is set.
  bool get isPicturesValid => profilePicture != null;
}

@riverpod
class OnboardingController extends _$OnboardingController {
  @override
  OnboardingState build() {
    final user = ref.watch(authRepositoryProvider).currentUser;
    String initialName = '';
    String? initialPfp;

    if (user != null) {
      if (user.displayName != null && user.displayName!.trim().isNotEmpty) {
        initialName = user.displayName!.trim();
      } else if (user.email != null && user.email!.contains('@')) {
        initialName = user.email!.split('@').first;
      }
      if (user.photoURL != null && user.photoURL!.isNotEmpty) {
        initialPfp = user.photoURL;
      }
    }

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

  /// Real Firebase profile completion upload.
  Future<void> finishProfile() async {
    if (!state.isBasicInfoValid) {
      throw UserProfileValidationException(
        'Please complete all steps before finishing.',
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
      final providerId = currentUser?.providerData.isNotEmpty == true
          ? currentUser!.providerData.first.providerId
          : 'password';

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
          final geoFirePoint = GeoFirePoint(fuzzedPoint);
          locationData = geoFirePoint.data;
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
          )
          .timeout(
            const Duration(seconds: 10),
            onTimeout: () => throw Exception(
              'Save timed out. Please check your internet connection and try again.',
            ),
          );

      ref.invalidate(currentUserModelProvider);
      state = state.copyWith(isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false);
      rethrow;
    }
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
