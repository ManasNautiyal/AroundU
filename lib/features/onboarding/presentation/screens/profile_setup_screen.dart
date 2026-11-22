import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/theme/app_theme.dart';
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
  final _nameController = TextEditingController();
  final _bioController = TextEditingController();
  bool _isPickingImage = false;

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
    super.dispose();
  }

  void _onPageChanged(int index) {
    ref.read(onboardingControllerProvider.notifier).setPage(index);
  }

  void _nextPage() {
    final state = ref.read(onboardingControllerProvider);
    if (state.currentPage == 0) {
      if (!state.isBasicInfoValid) {
        AppFeedback.showInfo(
          context,
          'Please fill in your name and a short bio.',
        );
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
        maxWidth: kIsWeb ? null : 1080,
        maxHeight: kIsWeb ? null : 1080,
        imageQuality: kIsWeb ? null : 80,
      );
      if (mounted && image != null) {
        final bytes = await image.readAsBytes();
        XFileCache.set(image.path, bytes);
        ref
            .read(onboardingControllerProvider.notifier)
            .setProfilePicture(image.path);
      }
    } catch (e) {
      debugPrint('[ProfileSetup] Error picking profile picture: $e');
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
        maxWidth: kIsWeb ? null : 1080,
        maxHeight: kIsWeb ? null : 1080,
        imageQuality: kIsWeb ? null : 80,
      );
      if (mounted && image != null) {
        final bytes = await image.readAsBytes();
        XFileCache.set(image.path, bytes);
        ref.read(onboardingControllerProvider.notifier).addPost(image.path);
      }
    } catch (e) {
      debugPrint('[ProfileSetup] Error adding post image: $e');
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
    } catch (e) {
      if (mounted) {
        String errorMsg;
        if (e is UserProfileValidationException) {
          errorMsg = e.message;
        } else {
          errorMsg = e.toString();
          if (errorMsg.contains(']')) {
            errorMsg = errorMsg.substring(errorMsg.indexOf(']') + 1).trim();
          } else if (errorMsg.startsWith('Exception:')) {
            errorMsg = errorMsg.replaceFirst('Exception:', '').trim();
          }
          if (errorMsg.isEmpty ||
              errorMsg.contains('PlatformException') ||
              errorMsg.contains('FirebaseException') ||
              errorMsg.contains('SocketException')) {
            errorMsg =
                'Could not save your profile right now. Please check your connection and try again.';
          }
        }
        AppFeedback.showError(context, errorMsg);
      }
    }
  }

  void _showSuccessDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.darkGray,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        title: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: Color(0xFF6BCB77)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Profile Created!',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  fontSize: 18,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Your profile is now set up. Prepare to discover people AroundU!',
          style: GoogleFonts.inter(color: AppTheme.textSecondary, height: 1.5),
        ),
        actions: [
          FilledButton(
            style: AppButtons.primary(borderRadius: 14),
            onPressed: () {
              Navigator.pop(dialogContext);
              ref.read(onboardingStepProvider.notifier).setStep(2);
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

    return PopScope(
      canPop: state.currentPage == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && state.currentPage > 0) {
          _previousPage();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Create Profile'),
          leading: state.currentPage > 0
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _previousPage,
                )
              : null,
        ),
        body: SafeArea(
          child: state.isLoading
              ? const Center(child: CircularProgressIndicator())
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
              Text(
                currentPage == 0 ? 'Basic Info' : 'Profile Pictures',
                style: GoogleFonts.inter(
                  color: AppTheme.textSecondary,
                  fontSize: 13,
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
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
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
          TextFormField(
            controller: _nameController,
            style: GoogleFonts.inter(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
            decoration: buildInputDecoration(
              'Name',
              'What should we call you?',
              Icons.person_outline_rounded,
            ),
            onChanged: (val) =>
                ref.read(onboardingControllerProvider.notifier).updateName(val),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _bioController,
            maxLines: 4,
            maxLength: 150,
            style: GoogleFonts.inter(color: Colors.white, height: 1.4),
            decoration: buildInputDecoration(
              'Bio',
              'Share a little about yourself',
              Icons.edit_note_rounded,
            ).copyWith(alignLabelWithHint: true),
            onChanged: (val) =>
                ref.read(onboardingControllerProvider.notifier).updateBio(val),
          ),
        ],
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
