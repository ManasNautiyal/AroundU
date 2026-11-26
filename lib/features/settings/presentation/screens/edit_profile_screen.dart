import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../discovery/data/models/nearby_user.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../discovery/presentation/widgets/profile_detail_sheet.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/services/storage_service.dart';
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
    'Music', 'Sports', 'Travel', 'Photography', 'Gaming',
    'Cooking', 'Reading', 'Fitness', 'Art', 'Movies',
    'Hiking', 'Dancing', 'Tech', 'Fashion', 'Food',
  ];

  String? _normalizeGender(String? raw) {
    final trimmed = raw?.trim().toLowerCase();
    if (trimmed == null || trimmed.isEmpty) return null;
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
    final isDefaultBio = lowerBio == 'hey there! i am using aroundu.' ||
        lowerBio == 'hey there! i am using aroundu' ||
        lowerBio == 'hey there i am using aroundu.' ||
        lowerBio == 'hey there i am using aroundu';
    _bioController.text = isDefaultBio ? '' : user.bio;
    _profilePicture =
        user.profilePicture.isNotEmpty ? user.profilePicture : null;
    _posts = List<String>.from(
      user.posts.where((p) => p.isNotEmpty && p != _profilePicture).take(6),
    );
    _age = user.age;
    _gender = _normalizeGender(user.gender);
    _interests = List<String>.from(user.interests);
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
      debugPrint('[EditProfile] Error picking profile picture: $e');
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
      debugPrint('[EditProfile] Error adding post image: $e');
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
      if (user == null) throw Exception('Your profile could not be found. Please sign out and sign back in.');

      final storageSvc = ref.read(storageServiceProvider);

      // Process image upload via StorageService (Cloudflare R2 direct SigV4 -> Firebase Storage)
      Future<String> uploadOrEncode(String path, String slot) async {
        final cached = XFileCache.get(path) ?? XFileCache.get(path.trim());
        return await storageSvc.uploadImage(
          filePath: path,
          fileBytes: cached,
          folder: 'profiles',
          fileName: '${user.uid}_${slot}_${DateTime.now().millisecondsSinceEpoch}.jpg',
        );
      }

      // Profile Picture
      String? uploadedProfilePic;
      if (_profilePicture != null) {
        uploadedProfilePic = await uploadOrEncode(_profilePicture!, 'pfp');
      }

      // Posts (up to 6) processed concurrently
      final List<String> rawUploadedPosts = await Future.wait(
        _posts.asMap().entries.map(
          (entry) => uploadOrEncode(entry.value, 'post_${entry.key}'),
        ),
      );

      // Prevent secondary photos from duplicating the profile picture
      final List<String> uploadedPosts = rawUploadedPosts
          .where((p) => p.isNotEmpty && p != uploadedProfilePic)
          .toList();

      // Assemble final profilePictures:
      // - Index 0: Profile Picture (or '' if none set, provided posts exist)
      // - Indices 1..: Posts
      final List<String> finalPictures = [];
      if (uploadedProfilePic != null && uploadedProfilePic.isNotEmpty) {
        finalPictures.add(uploadedProfilePic);
        finalPictures.addAll(uploadedPosts);
      } else if (uploadedPosts.isNotEmpty) {
        finalPictures.add('');
        finalPictures.addAll(uploadedPosts);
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
            age: _age,
            clearAge: _age == null,
            gender: _gender,
            clearGender: _gender == null,
            interests: _interests,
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
      debugPrint('[EditProfile] Save error: $e\n$stackTrace');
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
                'Could not save your changes. Please check your connection and try again.';
          }
        }
        AppFeedback.showError(context, errorMsg);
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

    // Clean standardized input decoration
    InputDecoration buildInputDecoration(String label, IconData icon) {
      return InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.inter(
          color: AppTheme.textSecondary,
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
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      );
    }

    return PopScope(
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
            final isCtrlOrCmd = HardwareKeyboard.instance.isControlPressed ||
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
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            centerTitle: true,
            title: Text(
              'Edit Profile',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w800,
                color: Colors.white,
                fontSize: 20,
              ),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.visibility_outlined, size: 20, color: Colors.white),
                tooltip: 'Preview profile',
                onPressed: () {
                  final user = ref.read(currentUserModelProvider).valueOrNull;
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
                    builder: (ctx) => ProfileDetailSheet(userModel: previewUser),
                  );
                },
              ),
              if (_isSaving)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20.0),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                  ),
                )
              else
                Tooltip(
                  message: kIsWeb ? 'Save profile (Ctrl+S)' : 'Save profile',
                  child: TextButton.icon(
                    onPressed: _saveProfile,
                    icon: const Icon(Icons.check_rounded,
                        size: 18, color: Colors.white),
                    label: Text(
                      'Save',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          body: SafeArea(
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
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                    fontSize: 16,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Tooltip(
                                  message: 'Click to change profile picture',
                                  child: MouseRegion(
                                    cursor: SystemMouseCursors.click,
                                    child: GestureDetector(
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
                                                  Icons.camera_alt_rounded,
                                                  color: Colors.black,
                                                  size: 17,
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
                                                  child: MouseRegion(
                                                    cursor: SystemMouseCursors
                                                        .click,
                                                    child: GestureDetector(
                                                      behavior:
                                                          HitTestBehavior.opaque,
                                                      onTap:
                                                          _removeProfilePicture,
                                                      child: Container(
                                                        width: 30,
                                                        height: 30,
                                                        decoration:
                                                            BoxDecoration(
                                                          color: Colors.black
                                                              .withValues(
                                                                  alpha: 0.8),
                                                          shape:
                                                              BoxShape.circle,
                                                          border: Border.all(
                                                            color: Colors.white
                                                                .withValues(
                                                                    alpha:
                                                                        0.25),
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
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  _profilePicture != null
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

                // ── 2. Posts ──────────────────────────────────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Posts',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        fontSize: 22,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderBg),
                      ),
                      child: Text(
                        '${_posts.length}/6',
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
                            // Position index tag
                            Positioned(
                              top: 6,
                              left: 6,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.75),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.2), width: 0.6),
                                ),
                                child: Text(
                                  '#${index + 1}',
                                  style: GoogleFonts.inter(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            // Remove photo button
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Tooltip(
                                message: 'Remove photo',
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _removePost(index),
                                    child: Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.8),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white.withValues(
                                            alpha: 0.3,
                                          ),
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
                              ),
                            ),
                            // Reorder arrows
                            if (_posts.length > 1)
                              Positioned(
                                bottom: 6,
                                left: 6,
                                right: 6,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    if (index > 0)
                                      GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _movePost(index, index - 1),
                                        child: Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(alpha: 0.75),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: Colors.white.withValues(alpha: 0.25),
                                              width: 0.8,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.arrow_back_rounded,
                                            size: 12,
                                            color: Colors.white,
                                          ),
                                        ),
                                      )
                                    else
                                      const SizedBox(width: 20),
                                    if (index < _posts.length - 1)
                                      GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _movePost(index, index + 1),
                                        child: Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(alpha: 0.75),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: Colors.white.withValues(alpha: 0.25),
                                              width: 0.8,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.arrow_forward_rounded,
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
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _addPost,
                            child: Container(
                              width: itemSize,
                              height: itemSize,
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: borderBg,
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
                const SizedBox(height: 40),

                // 2. Profile Details Fields
                Text(
                  'About You',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    fontSize: 16,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _nameController,
                  textInputAction: TextInputAction.next,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                  ),
                  decoration: buildInputDecoration('Name', Icons.person_outline_rounded),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter your name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _bioController,
                  maxLines: 4,
                  maxLength: 150,
                  buildCounter: (context, {required currentLength, required isFocused, maxLength}) {
                    return Text(
                      '$currentLength / $maxLength',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: currentLength >= (maxLength ?? 150)
                            ? AppTheme.errorRed
                            : AppTheme.textTertiary,
                        fontWeight: FontWeight.w500,
                      ),
                    );
                  },
                  textInputAction: TextInputAction.newline,
                  style: GoogleFonts.inter(color: Colors.white, height: 1.4, fontSize: 14),
                  decoration: buildInputDecoration(
                    'Bio',
                    Icons.edit_note_rounded,
                  ).copyWith(alignLabelWithHint: true),
                  validator: (value) {
                    // Bio is optional
                    if (value != null && value.trim().length > 150) {
                      return 'Bio cannot exceed 150 characters';
                    }
                    return null;
                  },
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
                          fontSize: 14,
                        ),
                        decoration: buildInputDecoration('Age', Icons.cake_outlined),
                        onChanged: (val) {
                          setState(() {
                            _age = int.tryParse(val.trim());
                          });
                        },
                        validator: (value) {
                          if (value != null && value.trim().isNotEmpty) {
                            final age = int.tryParse(value.trim());
                            if (age == null || age < 18 || age > 100) {
                              return '18-100';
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
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('gender_$_hasPopulated'),
                        initialValue: _normalizeGender(_gender),
                        isExpanded: true,
                        dropdownColor: AppTheme.darkGray,
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                          fontSize: 14,
                        ),
                        decoration: buildInputDecoration('Gender', Icons.person_search_outlined),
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
                          setState(() {
                            _gender = val;
                          });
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
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    fontSize: 16,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'What are you into? Pick a few or add your own',
                  style: GoogleFonts.inter(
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
                              setState(() {
                                _interests.remove(interest);
                              });
                            },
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
                          onPressed: _interests.length < 10
                              ? () {
                                  setState(() {
                                    _interests.add(suggestion);
                                  });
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
                        decoration: buildInputDecoration('Add custom interest', Icons.add_circle_outline),
                        onFieldSubmitted: (val) {
                          if (val.trim().isNotEmpty && _interests.length < 10) {
                            setState(() {
                              _interests.add(val.trim());
                            });
                            _interestController.clear();
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: () {
                        final val = _interestController.text;
                        if (val.trim().isNotEmpty && _interests.length < 10) {
                          setState(() {
                            _interests.add(val.trim());
                          });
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
                const SizedBox(height: 40),

                // 3. Save Button
                Tooltip(
                  message: kIsWeb ? 'Save changes (Ctrl+S)' : 'Save changes',
                  child: SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      style: AppButtons.primary(borderRadius: 16),
                      onPressed: _isSaving ? null : _saveProfile,
                      child: _isSaving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: AppTheme.black,
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.check_rounded,
                                    size: 20, color: AppTheme.black),
                                const SizedBox(width: 8),
                                Text(
                                  'Save Profile',
                                  style: GoogleFonts.inter(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.black,
                                  ),
                                ),
                              ],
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
);
  }

  Widget _buildImageWidget(String path) {
    return getUserImageWidget(path, fit: BoxFit.cover);
  }
}
