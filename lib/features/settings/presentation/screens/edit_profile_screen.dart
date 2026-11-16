import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../../../discovery/data/repositories/user_repository.dart';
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
  String? _profilePicture;
  List<String> _posts = [];
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final user = ref.read(currentUserModelProvider).valueOrNull;
    if (user != null) {
      _nameController.text = user.name;
      _bioController.text = user.bio;
      _profilePicture =
          user.profilePicture.isNotEmpty ? user.profilePicture : null;
      _posts = List<String>.from(user.posts.take(6));
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _pickProfilePicture() async {
    final picker = ImagePicker();
    try {
      final image = await picker.pickImage(
        source: ImageSource.gallery,
      );
      if (mounted && image != null) {
        final bytes = await image.readAsBytes();
        XFileCache.set(image.path, bytes);
        setState(() {
          _profilePicture = image.path;
        });
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showError(
          context,
          'Unable to open your photo gallery. Please check app permissions in Settings.',
        );
      }
    }
  }

  void _removeProfilePicture() {
    setState(() {
      _profilePicture = null;
    });
  }

  Future<void> _addPost() async {
    if (_posts.length >= 6) {
      AppFeedback.showInfo(context, 'You can add up to 6 photos.');
      return;
    }
    final picker = ImagePicker();
    try {
      final image = await picker.pickImage(
        source: ImageSource.gallery,
      );
      if (mounted && image != null) {
        final bytes = await image.readAsBytes();
        XFileCache.set(image.path, bytes);
        setState(() {
          _posts.add(image.path);
        });
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showError(
          context,
          'Unable to open your photo gallery. Please check app permissions in Settings.',
        );
      }
    }
  }

  void _removePost(int index) {
    if (index >= 0 && index < _posts.length) {
      setState(() {
        _posts.removeAt(index);
      });
    }
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final userRepo = ref.read(userRepositoryProvider);
      final user = ref.read(currentUserModelProvider).valueOrNull;
      if (user == null) throw Exception('Your profile could not be found. Please sign out and sign back in.');

      final storageSvc = ref.read(storageServiceProvider);

      // Process image upload via StorageService (Cloudflare R2 -> Firebase Storage -> Base64 fallback)
      Future<String> uploadOrEncode(String path, String slot) async {
        return await storageSvc.uploadImage(
          filePath: path,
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
      final List<String> uploadedPosts = await Future.wait(
        _posts.asMap().entries.map(
          (entry) => uploadOrEncode(entry.value, 'post_${entry.key}'),
        ),
      );

      // Assemble final profilePictures:
      // - Index 0: Profile Picture (or '' if none set, provided posts exist)
      // - Indices 1..: Posts
      final List<String> finalPictures = [];
      if (uploadedProfilePic != null) {
        finalPictures.add(uploadedProfilePic);
        finalPictures.addAll(uploadedPosts);
      } else if (uploadedPosts.isNotEmpty) {
        finalPictures.add('');
        finalPictures.addAll(uploadedPosts);
      }

      await userRepo
          .updateUserProfile(
            uid: user.uid,
            name: _nameController.text.trim(),
            bio: _bioController.text.trim(),
            profilePictures: finalPictures,
          )
          .timeout(
            const Duration(seconds: 10),
            onTimeout: () => throw Exception(
              'Saving is taking too long. Please check your internet connection and try again.',
            ),
          );

      ref.invalidate(currentUserModelProvider);

      if (mounted) {
        AppFeedback.showSuccess(context, 'Profile updated successfully.');
        Navigator.pop(context);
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
    final cardBg = AppTheme.darkGray;
    final borderBg = AppTheme.borderGray;

    // Reusable input decoration for the fun theme
    InputDecoration funInputDecoration(String label, IconData icon) {
      return InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.inter(
          color: AppTheme.textSecondary,
          fontSize: 14,
        ),
        prefixIcon: Icon(icon, color: AppTheme.textSecondary, size: 22),
        filled: true,
        fillColor: AppTheme.darkGray,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: Colors.transparent),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: Colors.white, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: Color(0xFFFF6B6B), width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: Color(0xFFFF6B6B), width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 20,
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
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    fontSize: 22,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Tooltip(
                                  message: 'Click to change profile picture',
                                  child: MouseRegion(
                                    cursor: SystemMouseCursors.click,
                                    child: GestureDetector(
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
                                                  color: _profilePicture != null
                                                      ? Colors.white.withValues(
                                                          alpha: 0.15)
                                                      : borderBg,
                                                  width: 2.5,
                                                ),
                                                boxShadow:
                                                    _profilePicture != null
                                                        ? [
                                                            BoxShadow(
                                                              color: Colors.white
                                                                  .withValues(
                                                                      alpha:
                                                                          0.08),
                                                              blurRadius: 24,
                                                              spreadRadius: 2,
                                                            ),
                                                          ]
                                                        : [],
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
                                                          .withValues(
                                                              alpha: 0.3),
                                                      blurRadius: 8,
                                                      offset:
                                                          const Offset(0, 2),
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
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    fontSize: 22,
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameController,
                  textInputAction: TextInputAction.next,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: funInputDecoration('Name', Icons.person_rounded),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter your name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _bioController,
                  maxLines: 4,
                  maxLength: 150,
                  textInputAction: TextInputAction.newline,
                  style: GoogleFonts.inter(color: Colors.white, height: 1.4),
                  decoration: funInputDecoration(
                    'Bio',
                    Icons.edit_note_rounded,
                  ).copyWith(alignLabelWithHint: true),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please write a short bio';
                    }
                    return null;
                  },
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
