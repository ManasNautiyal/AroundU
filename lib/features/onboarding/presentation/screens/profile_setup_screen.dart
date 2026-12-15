import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/services/storage_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../discovery/presentation/widgets/profile_deck_form_section.dart';
import '../controllers/onboarding_providers.dart';

class ProfileSetupScreen extends ConsumerStatefulWidget {
  const ProfileSetupScreen({super.key});

  @override
  ConsumerState<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends ConsumerState<ProfileSetupScreen> {
  late PageController _pageController;
  final _step1FormKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _bioController = TextEditingController();
  final _ageController = TextEditingController();
  final _interestController = TextEditingController();
  // Step 2 “Make it yours” (profile-deck extras) controllers.
  final _aboutMeController = TextEditingController();
  final _promptAnswerController = TextEditingController();
  final _favoriteSongController = TextEditingController();
  final _favoriteMovieController = TextEditingController();
  final _favoriteFoodController = TextEditingController();
  final _currentlyController = TextEditingController();
  final _occupationController = TextEditingController();
  bool _isPickingImage = false;

  static const _genderOptions = [
    'Male',
    'Female',
    'Non-binary',
    'Other',
    'Prefer not to say',
  ];

  static const _interestSuggestions = [
    'Music',
    'Sports',
    'Travel',
    'Photography',
    'Gaming',
    'Cooking',
    'Reading',
    'Fitness',
    'Art',
    'Movies',
    'Hiking',
    'Dancing',
    'Tech',
    'Fashion',
    'Food',
  ];

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(onboardingControllerProvider);
      if (state.name.isNotEmpty && _nameController.text.isEmpty) {
        _nameController.text = state.name;
      }
      // Seed saved basic info for existing accounts so the form does not
      // look like a blank create-account flow.
      if (state.bio.isNotEmpty && _bioController.text.isEmpty) {
        _bioController.text = state.bio;
      }
      if (state.age != null && _ageController.text.isEmpty) {
        _ageController.text = '${state.age}';
      }
      _seedDeckControllers(state);
    });
  }

  /// Copy any deck values already in state (seeded from an existing
  /// profile) into the Step 2 controllers without overwriting typing.
  void _seedDeckControllers(OnboardingState state) {
    if (state.aboutMe.isNotEmpty && _aboutMeController.text.isEmpty) {
      _aboutMeController.text = state.aboutMe;
    }
    if (state.promptAnswer.isNotEmpty && _promptAnswerController.text.isEmpty) {
      _promptAnswerController.text = state.promptAnswer;
    }
    if (state.favoriteSong.isNotEmpty && _favoriteSongController.text.isEmpty) {
      _favoriteSongController.text = state.favoriteSong;
    }
    if (state.favoriteMovie.isNotEmpty &&
        _favoriteMovieController.text.isEmpty) {
      _favoriteMovieController.text = state.favoriteMovie;
    }
    if (state.favoriteFood.isNotEmpty && _favoriteFoodController.text.isEmpty) {
      _favoriteFoodController.text = state.favoriteFood;
    }
    if (state.currently.isNotEmpty && _currentlyController.text.isEmpty) {
      _currentlyController.text = state.currently;
    }
    if (state.occupation.isNotEmpty && _occupationController.text.isEmpty) {
      _occupationController.text = state.occupation;
    }
  }

  /// Mirror the Step 2 controller text into onboarding state.
  void _syncDeckFields() {
    final notifier = ref.read(onboardingControllerProvider.notifier);
    notifier.updateAboutMe(_aboutMeController.text);
    notifier.updatePromptAnswer(_promptAnswerController.text);
    notifier.updateFavoriteSong(_favoriteSongController.text);
    notifier.updateFavoriteMovie(_favoriteMovieController.text);
    notifier.updateFavoriteFood(_favoriteFoodController.text);
    notifier.updateCurrently(_currentlyController.text);
    notifier.updateOccupation(_occupationController.text);
  }

  @override
  void dispose() {
    _pageController.dispose();
    _nameController.dispose();
    _bioController.dispose();
    _ageController.dispose();
    _interestController.dispose();
    _aboutMeController.dispose();
    _promptAnswerController.dispose();
    _favoriteSongController.dispose();
    _favoriteMovieController.dispose();
    _favoriteFoodController.dispose();
    _currentlyController.dispose();
    _occupationController.dispose();
    super.dispose();
  }

  void _onPageChanged(int index) {
    ref.read(onboardingControllerProvider.notifier).setPage(index);
  }

  void _nextPage() {
    final state = ref.read(onboardingControllerProvider);
    if (state.currentPage == 0) {
      final isFormValid = _step1FormKey.currentState?.validate() ?? true;
      if (!isFormValid || !state.isBasicInfoValid) {
        final msg = state.name.trim().isEmpty
            ? 'Please fill in your name to continue.'
            : 'Please enter a valid age between ${UserRepository.minAge} and ${UserRepository.maxAge} (or leave it blank).';
        AppFeedback.showInfo(context, msg);
        return;
      }
    }

    _pageController.nextPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void _previousPage() {
    _pageController.previousPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _pickProfilePicture() async {
    if (_isPickingImage) return;
    _isPickingImage = true;
    final picker = ImagePicker();
    try {
      final image = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: StorageService.profileImageMaxDim,
        maxHeight: StorageService.profileImageMaxDim,
        imageQuality: StorageService.uploadImageQuality,
      );
      if (mounted && image != null) {
        final bytes = await image.readAsBytes();
        XFileCache.set(image.path, bytes);
        ref
            .read(onboardingControllerProvider.notifier)
            .setProfilePicture(image.path);
      }
    } catch (e) {
      appLog('[ProfileSetup] Error picking profile picture: $e');
      if (e.toString().contains('already_active')) return;
      if (mounted) {
        AppFeedback.showError(
          context,
          kIsWeb
              ? 'Unable to load selected photo. Please try again.'
              : 'Unable to open your photo gallery. Please check app permissions in Settings.',
        );
      }
    } finally {
      _isPickingImage = false;
    }
  }

  Future<void> _addPost() async {
    if (_isPickingImage) return;
    final currentPosts = ref.read(onboardingControllerProvider).posts;
    if (currentPosts.length >= 6) {
      AppFeedback.showInfo(context, 'You can add up to 6 photos.');
      return;
    }
    _isPickingImage = true;
    final picker = ImagePicker();
    try {
      final image = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: StorageService.profileImageMaxDim,
        maxHeight: StorageService.profileImageMaxDim,
        imageQuality: StorageService.uploadImageQuality,
      );
      if (mounted && image != null) {
        final bytes = await image.readAsBytes();
        XFileCache.set(image.path, bytes);
        ref.read(onboardingControllerProvider.notifier).addPost(image.path);
      }
    } catch (e) {
      appLog('[ProfileSetup] Error adding post image: $e');
      if (e.toString().contains('already_active')) return;
      if (mounted) {
        AppFeedback.showError(
          context,
          kIsWeb
              ? 'Unable to load selected photo. Please try again.'
              : 'Unable to open your photo gallery. Please check app permissions in Settings.',
        );
      }
    } finally {
      _isPickingImage = false;
    }
  }

  /// At least one photo is mandatory, so the last photo cannot be removed —
  /// it can only be replaced by tapping Add Post / picking another photo.
  void _removePostAt(int index) {
    final posts = ref.read(onboardingControllerProvider).posts;
    if (posts.length <= 1) {
      AppFeedback.showInfo(
        context,
        'At least one photo is required. Add another photo to replace this one.',
      );
      return;
    }
    ref.read(onboardingControllerProvider.notifier).removePost(index);
  }

  Future<void> _submitProfile() async {
    try {
      // Mandatory pictures: a profile picture and at least one photo are
      // required to create a profile. There is no default picture.
      final state = ref.read(onboardingControllerProvider);
      if (!state.isPicturesValid) {
        if (mounted) {
          AppFeedback.showError(
            context,
            (state.profilePicture?.trim().isNotEmpty ?? false) == false
                ? 'Please add a profile picture to continue.'
                : 'Please add at least one photo to continue.',
          );
        }
        return;
      }
      _syncDeckFields();
      await ref.read(onboardingControllerProvider.notifier).finishProfile();
      if (mounted) {
        _showSuccessDialog();
      }
    } catch (e, stackTrace) {
      appLog('[ProfileSetup] Save error: $e\n$stackTrace');
      if (mounted) {
        AppFeedback.showError(
          context,
          UserRepository.friendlySaveErrorMessage(e),
        );
      }
    }
  }

  void _showSuccessDialog() {
    AppDialogs.showAppDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext, style, animation) => FDialog(
        animation: animation,
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 420),
        builder: (innerCtx, dialogStyle) => Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.activeGreen.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      FLucideIcons.circleCheck,
                      color: AppTheme.activeGreen,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Profile Created!',
                      style: dialogStyle.titleTextStyle,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Your profile is now set up. Prepare to discover people AroundU!',
                style: dialogStyle.bodyTextStyle,
              ),
              const SizedBox(height: 22),
              FButton(
                onPress: () async {
                  Navigator.pop(dialogContext);
                  await ref
                      .read(onboardingControllerProvider.notifier)
                      .completeOnboarding();
                  if (!mounted) return;
                  ref.read(onboardingStepProvider.notifier).setStep(2);
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                },
                child: const Text("Let's Go"),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(onboardingControllerProvider);

    ref.listen<OnboardingState>(onboardingControllerProvider, (prev, next) {
      if (next.name.isNotEmpty && _nameController.text.isEmpty) {
        _nameController.text = next.name;
      }
      if (next.bio.isNotEmpty && _bioController.text.isEmpty) {
        _bioController.text = next.bio;
      }
      if (next.age != null && _ageController.text.isEmpty) {
        _ageController.text = '${next.age}';
      }
      // Async-seeded deck values (existing profile loaded late).
      _seedDeckControllers(next);
    });

    return AppTheme.ensureForuiTheme(
      context,
      PopScope(
        canPop: !state.isLoading && state.currentPage == 0,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && !state.isLoading && state.currentPage > 0) {
            _previousPage();
          }
        },
        child: FScaffold(
          childPad: false,
          header: FHeader.nested(
            title: const Text('Create Profile'),
            prefixes: [
              if (!state.isLoading && state.currentPage > 0)
                FHeaderAction.back(onPress: _previousPage),
            ],
          ),
          child: SafeArea(
            top: false,
            child: state.isLoading
                ? _buildCreatingProfileLoading(state)
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildProgressIndicator(state.currentPage),
                          Expanded(
                            child: PageView(
                              controller: _pageController,
                              onPageChanged: _onPageChanged,
                              physics: const NeverScrollableScrollPhysics(),
                              children: [
                                _buildStep1BasicInfo(state),
                                _buildStep2DeckExtras(state),
                                _buildStep3Pictures(state),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                            child: FButton(
                              onPress:
                                  state.currentPage ==
                                      OnboardingState.pageCount - 1
                                  ? _submitProfile
                                  : _nextPage,
                              suffix: Icon(
                                state.currentPage ==
                                        OnboardingState.pageCount - 1
                                    ? FLucideIcons.check
                                    : FLucideIcons.arrowRight,
                                size: 18,
                              ),
                              child: Text(
                                state.currentPage ==
                                        OnboardingState.pageCount - 1
                                    ? 'Finish Profile'
                                    : 'Next Step',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildCreatingProfileLoading(OnboardingState state) {
    final statusText = state.loadingMessage ?? 'Saving your profile details…';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 24.0),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 24.0,
              vertical: 32.0,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.darkGray,
                    border: Border.all(color: AppTheme.borderGray, width: 0.9),
                  ),
                  child: const Center(child: FCircularProgress(size: .lg)),
                ),
                const SizedBox(height: 22),
                Text(
                  'Creating your profile…',
                  style: AppTheme.inter(
                    color: AppTheme.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    statusText,
                    key: ValueKey<String>(statusText),
                    style: AppTheme.inter(
                      color: AppTheme.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  "Setting up your account. Don't close this screen.",
                  style: AppTheme.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 13.5,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProgressIndicator(int currentPage) {
    const labels = ['Basic Info', 'Make it yours', 'Profile Pictures'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24.0, 12.0, 24.0, 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Step ${currentPage + 1} of ${OnboardingState.pageCount}',
                style: AppTheme.inter(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  labels[currentPage.clamp(0, labels.length - 1)],
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: List.generate(OnboardingState.pageCount, (index) {
              final active = index <= currentPage;
              return Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  height: 4,
                  margin: EdgeInsets.only(
                    right: index < OnboardingState.pageCount - 1 ? 8.0 : 0.0,
                  ),
                  decoration: BoxDecoration(
                    color: active ? AppTheme.white : AppTheme.darkGray,
                    borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                    border: Border.all(
                      color: active ? AppTheme.white : AppTheme.borderGray,
                      width: 0.5,
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildStep1BasicInfo(OnboardingState state) {
    final validGenders = _genderOptions.map((g) => g.toLowerCase()).toSet();
    final selectedGender = validGenders.contains(state.gender)
        ? state.gender!
        : '';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
      child: Form(
        key: _step1FormKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Tell us about yourself',
              style: AppTheme.inter(
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
                fontSize: 22,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'This is the first thing people nearby see.',
              style: AppTheme.inter(
                color: AppTheme.textSecondary,
                fontSize: 14,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 22),

            FCard(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FTextFormField(
                      control: .managed(
                        controller: _nameController,
                        onChange: (val) => ref
                            .read(onboardingControllerProvider.notifier)
                            .updateName(val.text),
                      ),
                      label: const Text('Name *'),
                      hint: 'What should we call you?',
                      textCapitalization: TextCapitalization.words,
                      prefixBuilder: (ctx, style, variants) =>
                          FTextField.prefixIconBuilder(
                            ctx,
                            style,
                            variants,
                            const Icon(FLucideIcons.userRound, size: 17),
                          ),
                      validator: (val) => (val == null || val.trim().isEmpty)
                          ? 'Name is required'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    FTextFormField.multiline(
                      control: .managed(
                        controller: _bioController,
                        onChange: (val) => ref
                            .read(onboardingControllerProvider.notifier)
                            .updateBio(val.text),
                      ),
                      label: const Text('Bio'),
                      hint: 'Share a little about yourself (optional)',
                      textCapitalization: TextCapitalization.sentences,
                      minLines: 3,
                      maxLines: 4,
                      maxLength: 150,
                    ),
                    const SizedBox(height: 16),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: FTextFormField(
                            control: .managed(
                              controller: _ageController,
                              onChange: (val) {
                                final age = int.tryParse(val.text.trim());
                                ref
                                    .read(onboardingControllerProvider.notifier)
                                    .updateAge(age);
                              },
                            ),
                            label: const Text('Age'),
                            hint:
                                '${UserRepository.minAge}-${UserRepository.maxAge}',
                            keyboardType: TextInputType.number,
                            prefixBuilder: (ctx, style, variants) =>
                                FTextField.prefixIconBuilder(
                                  ctx,
                                  style,
                                  variants,
                                  const Icon(FLucideIcons.cake, size: 16),
                                ),
                            validator: (val) {
                              if (val == null || val.trim().isEmpty) {
                                return null;
                              }
                              final age = int.tryParse(val.trim());
                              if (age == null) return 'Invalid age';
                              if (age < UserRepository.minAge) {
                                return 'Must be ${UserRepository.minAge}+';
                              }
                              if (age > UserRepository.maxAge) {
                                return 'Invalid age';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: FSelect<String>(
                            label: const Text('Gender'),
                            hint: 'Prefer not to say',
                            control: .lifted(
                              value: selectedGender,
                              onChange: (val) {
                                final normalized = (val == null || val.isEmpty)
                                    ? null
                                    : val;
                                ref
                                    .read(onboardingControllerProvider.notifier)
                                    .updateGender(normalized);
                              },
                            ),
                            items: {
                              for (final g in _genderOptions)
                                g: g == 'Prefer not to say'
                                    ? ''
                                    : g.toLowerCase(),
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 22),
            Text(
              'Interests',
              style: AppTheme.inter(
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'What are you into? Pick a few or add your own (optional)',
              style: AppTheme.inter(
                color: AppTheme.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 12),

            if (state.interests.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: state.interests
                    .map(
                      (interest) => AroundUPressScale(
                        onTap: () => ref
                            .read(onboardingControllerProvider.notifier)
                            .removeInterest(interest),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.white,
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusFull,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                interest,
                                style: AppTheme.inter(
                                  color: AppTheme.black,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(
                                FLucideIcons.x,
                                size: 13,
                                color: AppTheme.black,
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
            ],

            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _interestSuggestions
                  .where((s) => !state.interests.contains(s))
                  .take(10)
                  .map(
                    (suggestion) => AroundUPressScale(
                      onTap: state.interests.length < 10
                          ? () => ref
                                .read(onboardingControllerProvider.notifier)
                                .addInterest(suggestion)
                          : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.darkGray,
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusFull,
                          ),
                          border: Border.all(
                            color: AppTheme.borderGray,
                            width: 0.9,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              FLucideIcons.plus,
                              size: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              suggestion,
                              style: AppTheme.inter(
                                color: AppTheme.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: FTextFormField(
                    control: .managed(controller: _interestController),
                    label: const Text('Add custom interest'),
                    hint: 'e.g. Skateboarding',
                    textCapitalization: TextCapitalization.sentences,
                    onSubmit: (val) {
                      if (val.trim().isNotEmpty) {
                        ref
                            .read(onboardingControllerProvider.notifier)
                            .addInterest(val);
                        _interestController.clear();
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                FButton.icon(
                  variant: .outline,
                  semanticsLabel: 'Add Interest',
                  onPress: () {
                    final val = _interestController.text;
                    if (val.trim().isNotEmpty) {
                      ref
                          .read(onboardingControllerProvider.notifier)
                          .addInterest(val);
                      _interestController.clear();
                    }
                  },
                  child: const Icon(FLucideIcons.plus, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _buildImageWidget(String path) {
    return getUserImageWidget(path, fit: BoxFit.cover);
  }

  Widget _buildStep2DeckExtras(OnboardingState state) {
    final notifier = ref.read(onboardingControllerProvider.notifier);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
      child: ProfileDeckFormSection(
        aboutMeController: _aboutMeController,
        promptAnswerController: _promptAnswerController,
        favoriteSongController: _favoriteSongController,
        favoriteMovieController: _favoriteMovieController,
        favoriteFoodController: _favoriteFoodController,
        currentlyController: _currentlyController,
        occupationController: _occupationController,
        promptQuestion: state.promptQuestion,
        lookingFor: state.lookingFor,
        onPromptQuestionChanged: notifier.setPromptQuestion,
        onLookingForChanged: notifier.setLookingFor,
        onAnyFieldChanged: _syncDeckFields,
      ),
    );
  }

  Widget _buildStep3Pictures(OnboardingState state) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Add your best photos',
            style: AppTheme.inter(
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
              fontSize: 23,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'You must add a profile picture and at least one photo.',
            style: AppTheme.inter(
              color: AppTheme.textSecondary,
              fontSize: 14,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 26),

          // Profile Picture
          Center(
            child: Column(
              children: [
                Text(
                  'Profile Picture *',
                  style: AppTheme.inter(
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 14),
                AroundUPressScale(
                  onTap: _pickProfilePicture,
                  enableHaptics: true,
                  child: SizedBox(
                    width: 144,
                    height: 144,
                    child: Stack(
                      children: [
                        Container(
                          width: 144,
                          height: 144,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: state.profilePicture != null
                                  ? AppTheme.borderLight
                                  : AppTheme.borderGray,
                              width: 2.0,
                            ),
                            boxShadow: state.profilePicture != null
                                ? [
                                    BoxShadow(
                                      color: Colors.white.withValues(
                                        alpha: 0.08,
                                      ),
                                      blurRadius: 24,
                                      spreadRadius: 2,
                                    ),
                                  ]
                                : [],
                          ),
                          child: ClipOval(
                            child: state.profilePicture != null
                                ? _buildImageWidget(state.profilePicture!)
                                : Container(
                                    color: AppTheme.darkGray,
                                    child: const Icon(
                                      FLucideIcons.camera,
                                      color: AppTheme.textSecondary,
                                      size: 40,
                                    ),
                                  ),
                          ),
                        ),
                        Positioned(
                          bottom: 4,
                          right: 4,
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: AppTheme.white,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppTheme.black,
                                width: 2.5,
                              ),
                            ),
                            child: const Icon(
                              FLucideIcons.camera,
                              color: AppTheme.black,
                              size: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  state.profilePicture != null
                      ? 'Tap to change'
                      : 'Tap to add a photo',
                  style: AppTheme.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),

          // Posts
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Posts',
                style: AppTheme.inter(
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                  fontSize: 17,
                ),
              ),
              AroundUStatusPill(label: '${state.posts.length}/6'),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            state.posts.isEmpty
                ? 'Add at least one photo — it is required'
                : 'Add at least one photo to showcase on your profile',
            style: AppTheme.inter(
              color: state.posts.isEmpty
                  ? AppTheme.errorRed
                  : AppTheme.textSecondary,
              fontSize: 13.5,
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final double totalWidth = constraints.maxWidth;
              const double gap = 12.0;
              final double itemSize = (totalWidth - (2 * gap)) / 3;

              Widget buildPostCard(int index) {
                final path = state.posts[index];
                return SizedBox(
                  width: itemSize,
                  height: itemSize,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppTheme.darkGray,
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusLg,
                            ),
                            border: Border.all(
                              color: AppTheme.borderLight,
                              width: 1.0,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusLg - 1,
                            ),
                            child: _buildImageWidget(path),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: AroundUPressScale(
                          onTap: () => _removePostAt(index),
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: AppTheme.black.withValues(alpha: 0.85),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppTheme.borderLight,
                                width: 1,
                              ),
                            ),
                            child: const Icon(
                              FLucideIcons.x,
                              color: AppTheme.white,
                              size: 14,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }

              Widget buildAddPostButton() {
                return AroundUPressScale(
                  onTap: _addPost,
                  enableHaptics: true,
                  child: Container(
                    width: itemSize,
                    height: itemSize,
                    decoration: BoxDecoration(
                      color: AppTheme.offBlack,
                      borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                      border: Border.all(
                        color: AppTheme.borderGray,
                        width: 1.2,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: AppTheme.darkGray,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppTheme.borderGray,
                              width: 0.8,
                            ),
                          ),
                          child: const Icon(
                            FLucideIcons.plus,
                            color: AppTheme.white,
                            size: 18,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Add Post',
                          style: AppTheme.inter(
                            color: AppTheme.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (int i = 0; i < state.posts.length; i++) buildPostCard(i),
                  if (state.posts.length < 6) buildAddPostButton(),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
