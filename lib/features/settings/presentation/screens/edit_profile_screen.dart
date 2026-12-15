import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:image_picker/image_picker.dart';
import '../../../discovery/data/models/nearby_user.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../discovery/presentation/widgets/profile_deck_form_section.dart';
import '../../../discovery/presentation/widgets/profile_detail_sheet.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../core/widgets/image_helper.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _bioController = TextEditingController();
  final _ageController = TextEditingController();
  final _interestController = TextEditingController();
  // Profile-deck extras (“Make it yours”) controllers.
  final _aboutMeController = TextEditingController();
  final _promptAnswerController = TextEditingController();
  final _favoriteSongController = TextEditingController();
  final _favoriteMovieController = TextEditingController();
  final _favoriteFoodController = TextEditingController();
  final _currentlyController = TextEditingController();
  final _occupationController = TextEditingController();
  String _promptQuestion = '';
  String _lookingFor = '';
  String? _profilePicture;
  List<String> _posts = [];
  int? _age;
  String? _gender;
  List<String> _interests = [];
  bool _isSaving = false;
  bool _isPickingImage = false;
  bool _hasPopulated = false;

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

  String? _normalizeGender(String? raw) {
    final trimmed = raw?.trim().toLowerCase();
    if (trimmed == null || trimmed.isEmpty || trimmed == 'prefer not to say') {
      return null;
    }
    for (final opt in _genderOptions) {
      if (opt.toLowerCase() == trimmed) {
        return opt.toLowerCase();
      }
    }
    return null;
  }

  void _populateFromUser(UserModel user) {
    if (_hasPopulated) return;
    _hasPopulated = true;
    _nameController.text = user.name;
    final rawBio = user.bio.trim();
    final lowerBio = rawBio.toLowerCase();
    final isDefaultBio =
        lowerBio == 'hey there! i am using aroundu.' ||
        lowerBio == 'hey there! i am using aroundu' ||
        lowerBio == 'hey there i am using aroundu.' ||
        lowerBio == 'hey there i am using aroundu';
    _bioController.text = isDefaultBio ? '' : user.bio;
    _profilePicture = user.profilePicture.isNotEmpty
        ? user.profilePicture
        : null;
    _posts = List<String>.from(
      user.posts.where((p) => p.isNotEmpty && p != _profilePicture).take(6),
    );
    _age = user.age;
    _gender = _normalizeGender(user.gender);
    _interests = List<String>.from(user.interests);
    _aboutMeController.text = user.aboutMe;
    _promptAnswerController.text = user.promptAnswer;
    _favoriteSongController.text = user.favoriteSong;
    _favoriteMovieController.text = user.favoriteMovie;
    _favoriteFoodController.text = user.favoriteFood;
    _currentlyController.text = user.currently;
    _occupationController.text = user.occupation;
    _promptQuestion = user.promptQuestion;
    _lookingFor = user.lookingFor;
    if (_age != null) {
      _ageController.text = _age.toString();
    }
  }

  @override
  void initState() {
    super.initState();
    final user = ref.read(currentUserModelProvider).valueOrNull;
    if (user != null) {
      _populateFromUser(user);
    }
  }

  @override
  void dispose() {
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
        setState(() {
          _profilePicture = image.path;
        });
      }
    } catch (e) {
      appLog('[EditProfile] Error picking profile picture: $e');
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

  void _removeProfilePicture() {
    setState(() {
      _profilePicture = null;
    });
  }

  Future<void> _addPost() async {
    if (_isPickingImage) return;
    if (_posts.length >= 6) {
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
        setState(() {
          _posts.add(image.path);
        });
      }
    } catch (e) {
      appLog('[EditProfile] Error adding post image: $e');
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

  void _removePost(int index) {
    if (index >= 0 && index < _posts.length) {
      setState(() {
        _posts.removeAt(index);
      });
    }
  }

  void _movePost(int from, int to) {
    if (to < 0 || to >= _posts.length) return;
    setState(() {
      final item = _posts.removeAt(from);
      _posts.insert(to, item);
    });
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final userRepo = ref.read(userRepositoryProvider);
      final user = ref.read(currentUserModelProvider).valueOrNull;
      if (user == null) {
        throw Exception(
          'Your profile could not be found. Please sign out and sign back in.',
        );
      }

      final storageSvc = ref.read(storageServiceProvider);
      final uploadedMedia = await storageSvc.uploadProfileMedia(
        uid: user.uid,
        profilePicture: _profilePicture,
        posts: _posts,
      );
      final uploadedProfilePic = uploadedMedia.profilePictureUrl;
      final uploadedPosts = uploadedMedia.postUrls;
      final finalPictures = uploadedMedia.allPictures;

      final previousMediaUrls = <String>{
        if (user.profilePicture.trim().isNotEmpty) user.profilePicture.trim(),
        ...user.posts.map((p) => p.trim()).where((p) => p.isNotEmpty),
      };

      await userRepo
          .updateUserProfile(
            uid: user.uid,
            name: _nameController.text.trim(),
            bio: _bioController.text.trim(),
            profilePicture: uploadedProfilePic ?? '',
            posts: uploadedPosts,
            profilePictures: finalPictures,
            age: _age,
            clearAge: _age == null,
            gender: _gender,
            clearGender: _gender == null,
            interests: _interests,
            aboutMe: _aboutMeController.text.trim(),
            promptQuestion: _promptQuestion.trim(),
            promptAnswer: _promptAnswerController.text.trim(),
            favoriteSong: _favoriteSongController.text.trim(),
            favoriteMovie: _favoriteMovieController.text.trim(),
            favoriteFood: _favoriteFoodController.text.trim(),
            currently: _currentlyController.text.trim(),
            lookingFor: _lookingFor.trim(),
            occupation: _occupationController.text.trim(),
          )
          .timeout(
            const Duration(seconds: 10),
            onTimeout: () => throw Exception(
              'Saving is taking too long. Please check your internet connection and try again.',
            ),
          );

      final retainedMediaUrls = finalPictures.map((p) => p.trim()).toSet();
      for (final oldUrl in previousMediaUrls) {
        if (!retainedMediaUrls.contains(oldUrl)) {
          unawaited(storageSvc.deleteImageByUrl(oldUrl));
        }
      }

      ref.invalidate(currentUserModelProvider);

      if (mounted) {
        AppFeedback.showSuccess(context, 'Profile updated successfully.');
        Navigator.pop(context);
      }
    } catch (e, stackTrace) {
      appLog('[EditProfile] Save error: $e\n$stackTrace');
      if (mounted) {
        AppFeedback.showError(
          context,
          UserRepository.friendlySaveErrorMessage(e),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<UserModel?>>(currentUserModelProvider, (prev, next) {
      final user = next.valueOrNull;
      if (user != null && !_hasPopulated && mounted) {
        setState(() {
          _populateFromUser(user);
        });
      }
    });

    final cardBg = AppTheme.darkGray;
    final borderBg = AppTheme.borderGray;

    return AppTheme.ensureForuiTheme(
      context,
      PopScope(
        canPop: !_isSaving,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && _isSaving) {
            AppFeedback.showInfo(
              context,
              'Please wait while your profile is being saved...',
            );
          }
        },
        child: Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent) {
              final isCtrlOrCmd =
                  HardwareKeyboard.instance.isControlPressed ||
                  HardwareKeyboard.instance.isMetaPressed;
              if (isCtrlOrCmd && event.logicalKey == LogicalKeyboardKey.keyS) {
                if (!_isSaving) {
                  _saveProfile();
                }
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: FScaffold(
            scaffoldStyle: .delta(backgroundColor: AppTheme.black),
            childPad: false,
            header: FHeader.nested(
              titleAlignment: Alignment.center,
              prefixes: [
                FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
              ],
              title: Text(
                'Edit Profile',
                style: AppTheme.inter(
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  fontSize: 19,
                ),
              ),
              suffixes: [
                Tooltip(
                  message: 'Preview profile',
                  child: FHeaderAction(
                    icon: const Icon(FLucideIcons.eye),
                    onPress: () {
                      final user = ref
                          .read(currentUserModelProvider)
                          .valueOrNull;
                      if (user == null) return;
                      final previewPfp = (_profilePicture ?? '').trim();
                      final previewUser = user.copyWith(
                        name: _nameController.text.trim().isNotEmpty
                            ? _nameController.text.trim()
                            : user.name,
                        bio: _bioController.text.trim(),
                        age: _age,
                        clearAge: _age == null,
                        gender: _gender,
                        clearGender: _gender == null,
                        interests: List<String>.from(_interests),
                        aboutMe: _aboutMeController.text.trim(),
                        promptQuestion: _promptQuestion.trim(),
                        promptAnswer: _promptAnswerController.text.trim(),
                        favoriteSong: _favoriteSongController.text.trim(),
                        favoriteMovie: _favoriteMovieController.text.trim(),
                        favoriteFood: _favoriteFoodController.text.trim(),
                        currently: _currentlyController.text.trim(),
                        lookingFor: _lookingFor.trim(),
                        occupation: _occupationController.text.trim(),
                        profilePicture: previewPfp,
                        posts: List<String>.from(_posts),
                        profilePictures: previewPfp.isNotEmpty
                            ? [previewPfp, ..._posts]
                            : (_posts.isNotEmpty
                                  ? ['', ..._posts]
                                  : const <String>[]),
                      );
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (ctx) =>
                            ProfileDetailSheet(userModel: previewUser),
                      );
                    },
                  ),
                ),
                if (_isSaving)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12.0),
                    child: Center(child: FCircularProgress(size: .sm)),
                  )
                else
                  Tooltip(
                    message: kIsWeb ? 'Save profile (Ctrl+S)' : 'Save profile',
                    child: AroundUPressScale(
                      enableHaptics: true,
                      child: FButton(
                        variant: .ghost,
                        size: .sm,
                        mainAxisSize: .min,
                        prefix: const Icon(FLucideIcons.check, size: 15),
                        onPress: _saveProfile,
                        child: Text(
                          'Save',
                          style: AppTheme.inter(
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: AbsorbPointer(
                absorbing: _isSaving,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24.0),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // ── 1. Profile Picture ──────────────────────────
                            Center(
                              child: Column(
                                children: [
                                  Text(
                                    'Profile Picture',
                                    style: AppTheme.inter(
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                      fontSize: 16,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Tooltip(
                                    message: 'Click to change profile picture',
                                    child: AroundUPressScale(
                                      enableHaptics: true,
                                      onTap: _pickProfilePicture,
                                      child: SizedBox(
                                        width: 120,
                                        height: 120,
                                        child: Stack(
                                          children: [
                                            Container(
                                              width: 120,
                                              height: 120,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: AppTheme.borderGray,
                                                  width: 1.0,
                                                ),
                                              ),
                                              child: ClipOval(
                                                child: _profilePicture != null
                                                    ? _buildImageWidget(
                                                        _profilePicture!,
                                                      )
                                                    : getUserImageWidget(
                                                        '',
                                                        fit: BoxFit.cover,
                                                      ),
                                              ),
                                            ),
                                            // Camera button
                                            Positioned(
                                              bottom: 2,
                                              right: 2,
                                              child: Container(
                                                width: 34,
                                                height: 34,
                                                decoration: BoxDecoration(
                                                  color: Colors.white,
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: AppTheme.offBlack,
                                                    width: 2.0,
                                                  ),
                                                ),
                                                child: const Icon(
                                                  FLucideIcons.camera,
                                                  color: Colors.black,
                                                  size: 16,
                                                ),
                                              ),
                                            ),
                                            // Remove button
                                            if (_profilePicture != null)
                                              Positioned(
                                                top: 2,
                                                right: 2,
                                                child: Tooltip(
                                                  message: 'Remove photo',
                                                  child: AroundUPressScale(
                                                    onTap:
                                                        _removeProfilePicture,
                                                    child: Container(
                                                      width: 30,
                                                      height: 30,
                                                      decoration: BoxDecoration(
                                                        color: Colors.black
                                                            .withValues(
                                                              alpha: 0.85,
                                                            ),
                                                        shape: BoxShape.circle,
                                                        border: Border.all(
                                                          color: Colors.white
                                                              .withValues(
                                                                alpha: 0.25,
                                                              ),
                                                          width: 1,
                                                        ),
                                                      ),
                                                      child: const Icon(
                                                        FLucideIcons.x,
                                                        color: Colors.white,
                                                        size: 14,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    _profilePicture != null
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
                            const SizedBox(height: 36),

                            // ── 2. Posts ──────────────────────────────────────
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Posts',
                                  style: AppTheme.inter(
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    fontSize: 21,
                                  ),
                                ),
                                FBadge(
                                  variant: .secondary,
                                  child: Text(
                                    '${_posts.length}/6',
                                    style: AppTheme.inter(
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
                              style: AppTheme.inter(
                                color: AppTheme.textSecondary,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 16),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final double totalWidth = constraints.maxWidth;
                                const double gap = 12.0;
                                final double itemSize =
                                    (totalWidth - (2 * gap)) / 3;

                                Widget buildPostCard(int index) {
                                  final path = _posts[index];
                                  return SizedBox(
                                    width: itemSize,
                                    height: itemSize,
                                    child: Stack(
                                      children: [
                                        Positioned.fill(
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: cardBg,
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              border: Border.all(
                                                color: Colors.white.withValues(
                                                  alpha: 0.12,
                                                ),
                                                width: 1.2,
                                              ),
                                            ),
                                            child: ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(15),
                                              child: _buildImageWidget(path),
                                            ),
                                          ),
                                        ),
                                        // Remove photo button
                                        Positioned(
                                          top: 6,
                                          right: 6,
                                          child: Tooltip(
                                            message: 'Remove photo',
                                            child: AroundUPressScale(
                                              onTap: () => _removePost(index),
                                              child: Container(
                                                width: 28,
                                                height: 28,
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.85),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: Colors.white
                                                        .withValues(alpha: 0.3),
                                                    width: 1,
                                                  ),
                                                ),
                                                child: const Icon(
                                                  FLucideIcons.x,
                                                  color: Colors.white,
                                                  size: 14,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        // Reorder arrows
                                        if (_posts.length > 1)
                                          Positioned(
                                            bottom: 6,
                                            left: 6,
                                            right: 6,
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                if (index > 0)
                                                  AroundUPressScale(
                                                    onTap: () => _movePost(
                                                      index,
                                                      index - 1,
                                                    ),
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.all(
                                                            5,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Colors.black
                                                            .withValues(
                                                              alpha: 0.78,
                                                            ),
                                                        shape: BoxShape.circle,
                                                        border: Border.all(
                                                          color: Colors.white
                                                              .withValues(
                                                                alpha: 0.25,
                                                              ),
                                                          width: 0.8,
                                                        ),
                                                      ),
                                                      child: const Icon(
                                                        FLucideIcons.arrowLeft,
                                                        size: 12,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                  )
                                                else
                                                  const SizedBox(width: 20),
                                                if (index < _posts.length - 1)
                                                  AroundUPressScale(
                                                    onTap: () => _movePost(
                                                      index,
                                                      index + 1,
                                                    ),
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.all(
                                                            5,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Colors.black
                                                            .withValues(
                                                              alpha: 0.78,
                                                            ),
                                                        shape: BoxShape.circle,
                                                        border: Border.all(
                                                          color: Colors.white
                                                              .withValues(
                                                                alpha: 0.25,
                                                              ),
                                                          width: 0.8,
                                                        ),
                                                      ),
                                                      child: const Icon(
                                                        FLucideIcons.arrowRight,
                                                        size: 12,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                  )
                                                else
                                                  const SizedBox(width: 20),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                }

                                Widget buildAddPostButton() {
                                  return Tooltip(
                                    message: 'Add photo (up to 6)',
                                    child: AroundUPressScale(
                                      enableHaptics: true,
                                      onTap: _addPost,
                                      child: Container(
                                        width: itemSize,
                                        height: itemSize,
                                        decoration: BoxDecoration(
                                          color: cardBg,
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          border: Border.all(
                                            color: borderBg,
                                            width: 1.2,
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Container(
                                              width: 36,
                                              height: 36,
                                              decoration: BoxDecoration(
                                                color: Colors.white.withValues(
                                                  alpha: 0.08,
                                                ),
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                FLucideIcons.plus,
                                                color: Colors.white,
                                                size: 19,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              'Add Post',
                                              style: AppTheme.inter(
                                                color: Colors.white70,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }

                                return Wrap(
                                  spacing: gap,
                                  runSpacing: gap,
                                  children: [
                                    for (int i = 0; i < _posts.length; i++)
                                      buildPostCard(i),
                                    if (_posts.length < 6) buildAddPostButton(),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 36),

                            // 2. Profile Details Fields
                            Text(
                              'About You',
                              style: AppTheme.inter(
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                fontSize: 16,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 14),
                            FTextFormField(
                              control: .managed(controller: _nameController),
                              textInputAction: .next,
                              label: const Text('Name'),
                              hint: 'Your display name',
                              prefixBuilder: (ctx, style, variants) =>
                                  FTextField.prefixIconBuilder(
                                    ctx,
                                    style,
                                    variants,
                                    const Icon(
                                      FLucideIcons.userRound,
                                      size: 17,
                                    ),
                                  ),
                              validator: (value) {
                                if (value == null || value.trim().isEmpty) {
                                  return 'Please enter your name';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 14),
                            FTextFormField.multiline(
                              control: .managed(controller: _bioController),
                              maxLines: 4,
                              minLines: 2,
                              maxLength: 150,
                              label: const Text('Bio'),
                              hint: 'Tell people nearby what you\'re into...',
                              validator: (value) {
                                if (value != null &&
                                    value.trim().length > 150) {
                                  return 'Bio cannot exceed 150 characters';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),

                            // Age & Gender row
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Age
                                Expanded(
                                  child: FTextFormField(
                                    control: .managed(
                                      controller: _ageController,
                                      onChange: (val) {
                                        setState(() {
                                          _age = int.tryParse(val.text.trim());
                                        });
                                      },
                                    ),
                                    keyboardType: TextInputType.number,
                                    label: const Text('Age'),
                                    hint: '18+',
                                    prefixBuilder: (ctx, style, variants) =>
                                        FTextField.prefixIconBuilder(
                                          ctx,
                                          style,
                                          variants,
                                          const Icon(
                                            FLucideIcons.cake,
                                            size: 17,
                                          ),
                                        ),
                                    validator: (value) {
                                      if (value != null &&
                                          value.trim().isNotEmpty) {
                                        final age = int.tryParse(value.trim());
                                        if (age == null ||
                                            !UserRepository.isValidAge(age)) {
                                          return '${UserRepository.minAge}-${UserRepository.maxAge}';
                                        }
                                      }
                                      return null;
                                    },
                                  ),
                                ),
                                const SizedBox(width: 12),
                                // Gender
                                Expanded(
                                  flex: 2,
                                  child: FSelect<String>(
                                    key: ValueKey('gender_$_hasPopulated'),
                                    label: const Text('Gender'),
                                    hint: 'Prefer not to say',
                                    items: {
                                      'Prefer not to say': '',
                                      for (final g in _genderOptions.where(
                                        (o) => o != 'Prefer not to say',
                                      ))
                                        g: g.toLowerCase(),
                                    },
                                    control: .lifted(
                                      value: _normalizeGender(_gender) ?? '',
                                      onChange: (val) {
                                        setState(() {
                                          _gender = (val == null || val.isEmpty)
                                              ? null
                                              : val;
                                        });
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),

                            // Interests
                            Text(
                              'Interests',
                              style: AppTheme.inter(
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                fontSize: 16,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'What are you into? Pick a few or add your own',
                              style: AppTheme.inter(
                                color: AppTheme.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 12),
                            // Selected interest chips
                            if (_interests.isNotEmpty) ...[
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: _interests
                                    .map(
                                      (interest) => AroundUPressScale(
                                        enableHaptics: true,
                                        onTap: () {
                                          setState(() {
                                            _interests.remove(interest);
                                          });
                                        },
                                        child: FBadge(
                                          variant: .secondary,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                interest,
                                                style: AppTheme.inter(
                                                  color: Colors.white,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              const Icon(
                                                FLucideIcons.x,
                                                size: 12,
                                                color: Colors.white70,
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
                            // Suggestions
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: _interestSuggestions
                                  .where((s) => !_interests.contains(s))
                                  .take(10)
                                  .map(
                                    (suggestion) => AroundUPressScale(
                                      enableHaptics: true,
                                      child: FButton(
                                        variant: .outline,
                                        size: .xs,
                                        mainAxisSize: .min,
                                        prefix: const Icon(
                                          FLucideIcons.plus,
                                          size: 12,
                                        ),
                                        onPress: _interests.length < 10
                                            ? () {
                                                setState(() {
                                                  _interests.add(suggestion);
                                                });
                                              }
                                            : null,
                                        child: Text(suggestion),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                            const SizedBox(height: 12),
                            // Custom interest input
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: FTextFormField(
                                    control: .managed(
                                      controller: _interestController,
                                    ),
                                    hint: 'Add custom interest',
                                    prefixBuilder: (ctx, style, variants) =>
                                        FTextField.prefixIconBuilder(
                                          ctx,
                                          style,
                                          variants,
                                          const Icon(
                                            FLucideIcons.sparkles,
                                            size: 16,
                                          ),
                                        ),
                                    onSubmit: (val) {
                                      if (val.trim().isNotEmpty &&
                                          _interests.length < 10) {
                                        setState(() {
                                          _interests.add(val.trim());
                                        });
                                        _interestController.clear();
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                AroundUPressScale(
                                  enableHaptics: true,
                                  child: FButton.icon(
                                    variant: .secondary,
                                    size: .md,
                                    onPress: () {
                                      final val = _interestController.text;
                                      if (val.trim().isNotEmpty &&
                                          _interests.length < 10) {
                                        setState(() {
                                          _interests.add(val.trim());
                                        });
                                        _interestController.clear();
                                      }
                                    },
                                    child: const Icon(
                                      FLucideIcons.plus,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 36),

                            // ── Make it yours (profile-deck extras) ───────
                            ProfileDeckFormSection(
                              aboutMeController: _aboutMeController,
                              promptAnswerController: _promptAnswerController,
                              favoriteSongController: _favoriteSongController,
                              favoriteMovieController: _favoriteMovieController,
                              favoriteFoodController: _favoriteFoodController,
                              currentlyController: _currentlyController,
                              occupationController: _occupationController,
                              promptQuestion: _promptQuestion,
                              lookingFor: _lookingFor,
                              onPromptQuestionChanged: (value) {
                                setState(() {
                                  _promptQuestion = value?.trim() ?? '';
                                });
                              },
                              onLookingForChanged: (value) {
                                setState(() {
                                  _lookingFor = value?.trim() ?? '';
                                });
                              },
                            ),
                            const SizedBox(height: 36),

                            // 3. Save Button
                            Tooltip(
                              message: kIsWeb
                                  ? 'Save changes (Ctrl+S)'
                                  : 'Save changes',
                              child: AroundUPressScale(
                                enableHaptics: true,
                                child: FButton(
                                  variant: .primary,
                                  size: .lg,
                                  onPress: _isSaving ? null : _saveProfile,
                                  prefix: _isSaving
                                      ? const FCircularProgress(size: .sm)
                                      : const Icon(
                                          FLucideIcons.check,
                                          size: 17,
                                        ),
                                  child: Text(
                                    _isSaving ? 'Saving...' : 'Save Profile',
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildImageWidget(String path) {
    return getUserImageWidget(path, fit: BoxFit.cover);
  }
}
