import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:image_picker/image_picker.dart';
import '../../../discovery/data/models/nearby_user.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../discovery/presentation/widgets/profile_detail_sheet.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../core/widgets/date_of_birth_field.dart';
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
  String? _profilePicture;
  List<String> _posts = [];
  int? _age;
  String? _gender;
  DateTime? _dateOfBirth;
  bool _showGenderError = false;
  bool _isSaving = false;
  bool _isPickingImage = false;
  bool _hasPopulated = false;

  static const _genderOptions = UserRepository.genderOptions;

  String? _normalizeGender(String? raw) => UserRepository.normalizeGender(raw);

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
    _dateOfBirth = user.dateOfBirth;
    // Age is always calculated from the date of birth (stored in whole years).
    _age = _dateOfBirth != null
        ? UserRepository.calculateAge(_dateOfBirth!)
        : user.age;
    _gender = _normalizeGender(user.gender);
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
    if (index < 0 || index >= _posts.length) return;
    // At least one photo is mandatory: the last photo can be replaced
    // (add another first) but never removed without a replacement.
    if (_posts.length <= 1) {
      AppFeedback.showInfo(
        context,
        'At least one photo is required. Add another photo to replace this one.',
      );
      return;
    }
    setState(() {
      _posts.removeAt(index);
    });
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

    // Age is calculated from date of birth, never edited by the user.
    final calculatedAge = _dateOfBirth != null
        ? UserRepository.calculateAge(_dateOfBirth!)
        : _age;
    if (_gender == null) {
      setState(() => _showGenderError = true);
      AppFeedback.showError(context, 'Please select Male or Female.');
      return;
    }

    // Mandatory pictures must be maintained: a profile picture (changeable
    // anytime by tapping it) and at least one photo are always required.
    if ((_profilePicture?.trim().isNotEmpty ?? false) == false) {
      AppFeedback.showError(
        context,
        'Please add a profile picture. Tap it to choose one.',
      );
      return;
    }
    if (!_posts.any((p) => p.trim().isNotEmpty)) {
      AppFeedback.showError(
        context,
        'Please add at least one photo before saving.',
      );
      return;
    }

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

      if ((uploadedProfilePic?.trim().isNotEmpty ?? false) == false ||
          !uploadedPosts.any((p) => p.trim().isNotEmpty)) {
        throw UserProfileValidationException(
          'A profile picture and at least one photo are required.',
        );
      }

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
            age: calculatedAge,
            clearAge: calculatedAge == null,
            gender: _gender,
            clearGender: _gender == null,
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

    final cardBg = AppTheme.componentSurfaceColor(context);
    final borderBg = AppTheme.borderColor(context);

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
            scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
            childPad: false,
            header: FHeader.nested(
              titleAlignment: Alignment.center,
              prefixes: [
                FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
              ],
              title: Text(
                'Edit Profile',
                style: AppTheme.sora(
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimaryColor(context),
                  fontSize: 19,
                ),
              ),
              suffixes: [
                Tooltip(
                  message: 'Preview profile',
                  child: FHeaderAction(
                    icon: Icon(FLucideIcons.eye),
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
                        profilePicture: previewPfp,
                        posts: List<String>.from(_posts),
                        profilePictures: [
                          if (previewPfp.isNotEmpty) previewPfp,
                          ..._posts,
                        ],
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
                        prefix: Icon(FLucideIcons.check, size: 15),
                        onPress: _saveProfile,
                        child: Text(
                          'Save',
                          style: AppTheme.sora(
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimaryColor(context),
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
                            // 1. Profile Picture
                            Center(
                              child: Column(
                                children: [
                                  Text(
                                    'Profile Picture *',
                                    style: AppTheme.sora(
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimaryColor(context),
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
                                                  color: AppTheme.borderColor(context),
                                                  width: 1.0,
                                                ),
                                              ),
                                              child: ClipOval(
                                                child: _profilePicture != null
                                                    ? _buildImageWidget(
                                                        _profilePicture!,
                                                      )
                                                    : Container(
                                                        color: AppTheme.componentSurfaceColor(context),
                                                        child: Icon(
                                                          FLucideIcons.camera,
                                                          color: AppTheme.textSecondaryColor(context),
                                                          size: 34,
                                                        ),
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
                                                  color: AppTheme.surfaceColor(context),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: AppTheme.borderColor(context),
                                                    width: 2.0,
                                                  ),
                                                ),
                                                child: Icon(
                                                  FLucideIcons.camera,
                                                  color: AppTheme.textPrimaryColor(context),
                                                  size: 16,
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
                                    style: AppTheme.sora(
                                      color: AppTheme.textSecondaryColor(context),
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 36),

                            // 2. Posts
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Posts',
                                  style: AppTheme.sora(
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.textPrimaryColor(context),
                                    fontSize: 21,
                                  ),
                                ),
                                FBadge(
                                  variant: .secondary,
                                  child: Text(
                                    '${_posts.length}/6',
                                    style: AppTheme.sora(
                                      color: AppTheme.textSecondaryColor(context),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _posts.isEmpty
                                  ? 'Add up to 6 photos -- at least one is required'
                                  : 'Add up to 6 photos to showcase on your profile',
                              style: AppTheme.sora(
                                color: _posts.isEmpty
                                    ? AppTheme.errorRed
                                    : AppTheme.textSecondaryColor(context),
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
                                                color: AppTheme.borderColor(context).withValues(
                                                  alpha: 0.5,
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
                                                  color: AppTheme.textPrimaryColor(context)
                                                      .withValues(alpha: 0.8),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: AppTheme.borderColor(context)
                                                        .withValues(alpha: 0.5),
                                                    width: 1,
                                                  ),
                                                ),
                                                child: Icon(
                                                  FLucideIcons.x,
                                                  color: AppTheme.scaffoldBackgroundColor(context),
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
                                                        color: AppTheme.textPrimaryColor(context)
                                                            .withValues(
                                                              alpha: 0.75,
                                                            ),
                                                        shape: BoxShape.circle,
                                                        border: Border.all(
                                                          color: AppTheme.borderColor(context)
                                                              .withValues(
                                                                alpha: 0.35,
                                                              ),
                                                          width: 0.8,
                                                        ),
                                                      ),
                                                      child: Icon(
                                                        FLucideIcons.arrowLeft,
                                                        size: 12,
                                                        color: AppTheme.scaffoldBackgroundColor(context),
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
                                                        color: AppTheme.textPrimaryColor(context)
                                                            .withValues(
                                                              alpha: 0.75,
                                                            ),
                                                        shape: BoxShape.circle,
                                                        border: Border.all(
                                                          color: AppTheme.borderColor(context)
                                                              .withValues(
                                                                alpha: 0.35,
                                                              ),
                                                          width: 0.8,
                                                        ),
                                                      ),
                                                      child: Icon(
                                                        FLucideIcons.arrowRight,
                                                        size: 12,
                                                        color: AppTheme.scaffoldBackgroundColor(context),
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
                                                color: AppTheme.textPrimaryColor(context)
                                                    .withValues(alpha: 0.1),
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(
                                                FLucideIcons.plus,
                                                color: AppTheme.textPrimaryColor(context),
                                                size: 19,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              'Add Post',
                                              style: AppTheme.sora(
                                                color: AppTheme.textSecondaryColor(context),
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

                            // 3. Profile Details Fields
                            Text(
                              'About You',
                              style: AppTheme.sora(
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimaryColor(context),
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
                              textCapitalization: TextCapitalization.words,
                              prefixBuilder: (ctx, style, variants) =>
                                  FTextField.prefixIconBuilder(
                                    ctx,
                                    style,
                                    variants,
                                    Icon(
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
                              textCapitalization: TextCapitalization.sentences,
                              validator: (value) {
                                if (value != null &&
                                    value.trim().length > 150) {
                                  return 'Bio cannot exceed 150 characters';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),

                            // Date of Birth (entered at profile creation, read-only here)
                            DateOfBirthField(
                              value: _dateOfBirth,
                              locked: true,
                              hint: 'Not set',
                              helperText:
                                  'Your date of birth was entered when you created your profile and cannot be changed.',
                            ),
                            const SizedBox(height: 16),

                            // Age (calculated from date of birth, read-only)
                            Text(
                              'Age',
                              style: AppTheme.sora(
                                color: AppTheme.textSecondaryColor(context),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 15,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.componentSurfaceColor(context),
                                borderRadius:
                                    BorderRadius.circular(AppTheme.radiusMd),
                                border: Border.all(
                                  color: AppTheme.borderColor(context),
                                  width: 1.0,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    FLucideIcons.cake,
                                    size: 17,
                                    color: AppTheme.textSecondaryColor(context),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _age != null ? '$_age years' : 'Not set',
                                      style: AppTheme.sora(
                                        color: AppTheme.textPrimaryColor(context),
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    FLucideIcons.lock,
                                    size: 16,
                                    color: AppTheme.textSecondaryColor(context),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Your age is calculated automatically from your date of birth.',
                              style: AppTheme.sora(
                                color: AppTheme.textSecondaryColor(context),
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Gender (Male or Female only)
                            FSelect<String>(
                              key: ValueKey('gender_$_hasPopulated'),
                              label: const Text('Gender'),
                              hint: 'Select gender',
                              items: {
                                for (final g in _genderOptions)
                                  g: g.toLowerCase(),
                              },
                              control: .lifted(
                                value: _normalizeGender(_gender),
                                onChange: (val) {
                                  setState(() {
                                    _gender = (val == null || val.isEmpty)
                                        ? null
                                        : val;
                                    _showGenderError = false;
                                  });
                                },
                              ),
                            ),
                            if (_showGenderError && _gender == null) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Please select Male or Female',
                                style: AppTheme.sora(
                                  color: AppTheme.errorRed,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                            const SizedBox(height: 20),

                            // 4. Save Button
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
                                      : Icon(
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

