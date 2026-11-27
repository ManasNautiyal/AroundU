import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../controllers/onboarding_providers.dart';
import '../../../../core/widgets/image_helper.dart';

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
  bool _isPickingImage = false;

  static const _genderOptions = [
    'Male',
    'Female',
    'Non-binary',
    'Other',
    'Prefer not to say',
  ];

  static const _interestSuggestions = [
    'Music', 'Sports', 'Travel', 'Photography', 'Gaming',
    'Cooking', 'Reading', 'Fitness', 'Art', 'Movies',
    'Hiking', 'Dancing', 'Tech', 'Fashion', 'Food',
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
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _nameController.dispose();
    _bioController.dispose();
    _ageController.dispose();
    _interestController.dispose();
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
    } else if (state.currentPage == 1) {
      // Pictures are now optional; default avatar will be used if empty.
    }

    _pageController.nextPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _previousPage() {
    _pageController.previousPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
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

  Future<void> _submitProfile() async {
    try {
      await ref.read(onboardingControllerProvider.notifier).finishProfile();
      if (mounted) {
        _showSuccessDialog();
      }
    } catch (e, stackTrace) {
      appLog('[ProfileSetup] Save error: $e\n$stackTrace');
      if (mounted) {
        String errorMsg;
        if (e is UserProfileValidationException) {
          errorMsg = e.message;
        } else if (e is StorageUploadException) {
          errorMsg = e.message;
        } else if (e is PostgrestException) {
          errorMsg = e.message;
        } else if (e is AuthApiException) {
          errorMsg = e.message;
        } else {
          final raw = e.toString();
          final match = RegExp(r'^\[.*?\]\s*(.+)').firstMatch(raw);
          if (match != null && match.group(1)?.isNotEmpty == true) {
            errorMsg = match.group(1)!.trim();
          } else if (raw.startsWith('Exception:')) {
            errorMsg = raw.replaceFirst('Exception:', '').trim();
          } else {
            errorMsg = raw;
          }
          if (errorMsg.isEmpty || errorMsg.contains('SocketException')) {
            errorMsg =
                'Could not save your profile right now. Please check your connection and try again.';
          }
        }
        AppFeedback.showError(context, errorMsg);
      }
    }
  }

  void _showSuccessDialog() {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.offBlack,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusXl),
          side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        title: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: AppTheme.activeGreen),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Profile Created!',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  fontSize: 17,
                  letterSpacing: -0.2,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Your profile is now set up. Prepare to discover people AroundU!',
          style: GoogleFonts.inter(
            color: AppTheme.textSecondary,
            fontSize: 13.5,
            height: 1.5,
          ),
        ),
        actions: [
          FilledButton(
            style: AppButtons.primary(borderRadius: AppTheme.radiusMd),
            onPressed: () async {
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
            child: const Text('Let\'s Go'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(onboardingControllerProvider);

    ref.listen<OnboardingState>(onboardingControllerProvider, (prev, next) {
      if (next.name.isNotEmpty && _nameController.text.isEmpty) {
        _nameController.text = next.name;
      }
    });

    return PopScope(
      canPop: !state.isLoading && state.currentPage == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !state.isLoading && state.currentPage > 0) {
          _previousPage();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Create Profile'),
          leading: (!state.isLoading && state.currentPage > 0)
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _previousPage,
                )
              : null,
        ),
        body: SafeArea(
          child: state.isLoading
              ? _buildCreatingProfileLoading(state)
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Step Progress indicator
                        _buildProgressIndicator(state.currentPage, theme),

                        Expanded(
                          child: PageView(
                            controller: _pageController,
                            onPageChanged: _onPageChanged,
                            physics: const NeverScrollableScrollPhysics(),
                            children: [
                              _buildStep1BasicInfo(theme, state),
                              _buildStep2Pictures(theme, state),
                            ],
                          ),
                        ),

                        // Bottom Action Buttons
                        Padding(
                          padding: const EdgeInsets.all(24.0),
                          child: FilledButton.icon(
                            onPressed: state.currentPage == 1
                                ? _submitProfile
                                : _nextPage,
                            icon: Icon(
                              state.currentPage == 1
                                  ? Icons.check_rounded
                                  : Icons.arrow_forward_rounded,
                              size: 22,
                            ),
                            label: Text(
                              state.currentPage == 1 ? 'Finish Profile' : 'Next Step',
                              style: GoogleFonts.inter(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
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
        padding: const EdgeInsets.symmetric(horizontal: 32.0, vertical: 24.0),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 32.0),
            decoration: AppDecorations.card(borderRadius: AppTheme.radiusXl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.mediumGray,
                    border: Border.all(
                      color: AppTheme.borderGray,
                      width: 0.8,
                    ),
                  ),
                  child: const CircularProgressIndicator(
                    strokeWidth: 2.4,
                    valueColor: AlwaysStoppedAnimation(Colors.white),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Creating your profile…',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 20,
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
                    style: GoogleFonts.inter(
                      color: AppTheme.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Please wait a moment while we set up your account. This can take a few seconds — please don\'t close or refresh.',
                  style: GoogleFonts.inter(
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

  Widget _buildProgressIndicator(int currentPage, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Step ${currentPage + 1} of 2',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  currentPage == 0 ? 'Basic Info' : 'Profile Pictures',
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: List.generate(2, (index) {
              final active = index <= currentPage;
              return Expanded(
                child: Container(
                  height: 4,
                  margin: EdgeInsets.only(right: index < 1 ? 8.0 : 0.0),
                  decoration: BoxDecoration(
                    color: active ? Colors.white : AppTheme.darkGray,
                    borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                    border: Border.all(color: AppTheme.borderGray, width: 0.5),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  InputDecoration buildInputDecoration(String label, String hint, IconData icon) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: GoogleFonts.inter(
        color: AppTheme.textSecondary,
        fontSize: 13.5,
      ),
      hintStyle: GoogleFonts.inter(
        color: AppTheme.textTertiary,
        fontSize: 13.5,
      ),
      prefixIcon: Icon(icon, color: AppTheme.textSecondary, size: 20),
      filled: true,
      fillColor: AppTheme.darkGray,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        borderSide: const BorderSide(color: AppTheme.borderGray, width: 0.8),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        borderSide: const BorderSide(color: AppTheme.borderGray, width: 0.8),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        borderSide: const BorderSide(color: Colors.white, width: 1.0),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        borderSide: const BorderSide(color: AppTheme.errorRed, width: 1.0),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        borderSide: const BorderSide(color: AppTheme.errorRed, width: 1.2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    );
  }

  Widget _buildStep1BasicInfo(ThemeData theme, OnboardingState state) {
    final validGenders = _genderOptions.map((g) => g.toLowerCase()).toSet();
    final selectedGender =
        validGenders.contains(state.gender) ? state.gender : null;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Form(
        key: _step1FormKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          Text(
            'Tell us about yourself',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w700,
              color: Colors.white,
              fontSize: 22,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'This is the first thing people in range will see when you cross paths.',
            style: GoogleFonts.inter(
              color: AppTheme.textSecondary,
              fontSize: 14,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 32),
          // Name (required)
          TextFormField(
            controller: _nameController,
            style: GoogleFonts.inter(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
            decoration: buildInputDecoration(
              'Name *',
              'What should we call you?',
              Icons.person_outline_rounded,
            ),
            validator: (val) =>
                (val == null || val.trim().isEmpty) ? 'Name is required' : null,
            onChanged: (val) =>
                ref.read(onboardingControllerProvider.notifier).updateName(val),
          ),
          const SizedBox(height: 16),
          // Bio (optional)
          TextFormField(
            controller: _bioController,
            maxLines: 3,
            maxLength: 150,
            style: GoogleFonts.inter(color: Colors.white, height: 1.4),
            decoration: buildInputDecoration(
              'Bio',
              'Share a little about yourself (optional)',
              Icons.edit_note_rounded,
            ).copyWith(alignLabelWithHint: true),
            onChanged: (val) =>
                ref.read(onboardingControllerProvider.notifier).updateBio(val),
          ),
          const SizedBox(height: 16),
          // Age & Gender row
          Row(
            children: [
              // Age
              Expanded(
                child: TextFormField(
                  controller: _ageController,
                  keyboardType: TextInputType.number,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: buildInputDecoration(
                    'Age',
                    '${UserRepository.minAge}-${UserRepository.maxAge}',
                    Icons.cake_outlined,
                  ),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) return null;
                    final age = int.tryParse(val.trim());
                    if (age == null) return 'Invalid age';
                    if (age < UserRepository.minAge) {
                      return 'Must be ${UserRepository.minAge}+';
                    }
                    if (age > UserRepository.maxAge) return 'Invalid age';
                    return null;
                  },
                  onChanged: (val) {
                    final age = int.tryParse(val.trim());
                    ref.read(onboardingControllerProvider.notifier).updateAge(age);
                  },
                ),
              ),
              const SizedBox(width: 12),
              // Gender
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  initialValue: selectedGender,
                  isExpanded: true,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                  ),
                  decoration: buildInputDecoration(
                    'Gender',
                    '',
                    Icons.person_search_outlined,
                  ),
                  items: [
                    const DropdownMenuItem<String>(
                      value: null,
                      child: Text('Prefer not to say', style: TextStyle(color: Colors.white70)),
                    ),
                    ..._genderOptions.map(
                      (g) => DropdownMenuItem(value: g.toLowerCase(), child: Text(g)),
                    ),
                  ],
                  onChanged: (val) {
                    ref.read(onboardingControllerProvider.notifier).updateGender(val);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          // Interests
          Text(
            'Interests',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w600,
              color: Colors.white,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'What are you into? Pick a few or add your own (optional)',
            style: GoogleFonts.inter(
              color: AppTheme.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
          // Interest chips (selected)
          if (state.interests.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: state.interests
                  .map(
                    (interest) => InputChip(
                      label: Text(
                        interest,
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      backgroundColor: Colors.white.withValues(alpha: 0.1),
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                      deleteIconColor: Colors.white70,
                      onDeleted: () {
                        ref.read(onboardingControllerProvider.notifier).removeInterest(interest);
                      },
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
          ],
          // Interest suggestions
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _interestSuggestions
                .where((s) => !state.interests.contains(s))
                .take(10)
                .map(
                  (suggestion) => ActionChip(
                    label: Text(
                      suggestion,
                      style: GoogleFonts.inter(
                        color: AppTheme.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    backgroundColor: AppTheme.darkGray,
                    side: const BorderSide(color: AppTheme.borderGray),
                    onPressed: state.interests.length < 10
                        ? () {
                            ref.read(onboardingControllerProvider.notifier).addInterest(suggestion);
                          }
                        : null,
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 10),
          // Custom interest input
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _interestController,
                  style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
                  decoration: buildInputDecoration(
                    'Add custom interest',
                    'e.g. Skateboarding',
                    Icons.add_circle_outline,
                  ),
                  onFieldSubmitted: (val) {
                    if (val.trim().isNotEmpty) {
                      ref.read(onboardingControllerProvider.notifier).addInterest(val);
                      _interestController.clear();
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: () {
                  final val = _interestController.text;
                  if (val.trim().isNotEmpty) {
                    ref.read(onboardingControllerProvider.notifier).addInterest(val);
                    _interestController.clear();
                  }
                },
                icon: const Icon(Icons.add_rounded, color: Colors.white),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
      ),
    );
  }

  Widget _buildImageWidget(String path) {
    return getUserImageWidget(path, fit: BoxFit.cover);
  }

  Widget _buildStep2Pictures(ThemeData theme, OnboardingState state) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Add your best photos',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w800,
              color: Colors.white,
              fontSize: 26,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Clear faces help build real connections.',
            style: GoogleFonts.inter(
              color: AppTheme.textSecondary,
              fontSize: 15,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 32),

          // ── Profile Picture ─────────────────────────────
          Center(
            child: Column(
              children: [
                Text(
                  'Profile Picture',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 16),
                GestureDetector(
                  onTap: _pickProfilePicture,
                  child: SizedBox(
                    width: 148,
                    height: 148,
                    child: Stack(
                      children: [
                        Container(
                          width: 148,
                          height: 148,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: state.profilePicture != null
                                  ? Colors.white.withValues(alpha: 0.15)
                                  : AppTheme.borderGray,
                              width: 2.5,
                            ),
                            boxShadow: state.profilePicture != null
                                ? [
                                    BoxShadow(
                                      color: Colors.white
                                          .withValues(alpha: 0.08),
                                      blurRadius: 24,
                                      spreadRadius: 2,
                                    ),
                                  ]
                                : [],
                          ),
                          child: ClipOval(
                            child: state.profilePicture != null
                                ? _buildImageWidget(
                                    state.profilePicture!,
                                  )
                                : getUserImageWidget(
                                    '',
                                    fit: BoxFit.cover,
                                  ),
                          ),
                        ),
                        // Camera button
                        Positioned(
                          bottom: 4,
                          right: 4,
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.black,
                                width: 2.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black
                                      .withValues(alpha: 0.3),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.camera_alt_rounded,
                              color: Colors.black,
                              size: 20,
                            ),
                          ),
                        ),
                        // Remove button
                        if (state.profilePicture != null)
                          Positioned(
                            top: 2,
                            right: 2,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                ref
                                    .read(
                                      onboardingControllerProvider.notifier,
                                    )
                                    .setProfilePicture(null);
                              },
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: Colors.black
                                      .withValues(alpha: 0.8),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white
                                        .withValues(alpha: 0.25),
                                    width: 1,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.close_rounded,
                                  color: Colors.white,
                                  size: 15,
                                ),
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
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 36),

          // ── Posts ────────────────────────────────────────
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Posts',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  fontSize: 18,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.darkGray,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.borderGray),
                ),
                child: Text(
                  '${state.posts.length}/6',
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Add up to 6 photos to showcase on your profile',
            style: GoogleFonts.inter(
              color: AppTheme.textSecondary,
              fontSize: 14,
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
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.1),
                              width: 1.5,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(15),
                            child: _buildImageWidget(path),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            ref
                                .read(
                                  onboardingControllerProvider.notifier,
                                )
                                .removePost(index);
                          },
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.8),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.3),
                                width: 1,
                              ),
                            ),
                            child: const Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                              size: 15,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }

              Widget buildAddPostButton() {
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _addPost,
                  child: Container(
                    width: itemSize,
                    height: itemSize,
                    decoration: BoxDecoration(
                      color: AppTheme.darkGray,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppTheme.borderGray,
                        width: 1.5,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.add_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Add Post',
                          style: GoogleFonts.inter(
                            color: Colors.white70,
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
