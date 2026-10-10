import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../../core/theme/app_theme.dart';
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
  final List<String?> _profilePictures = List.filled(6, null);
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final user = ref.read(currentUserModelProvider).valueOrNull;
    if (user != null) {
      _nameController.text = user.name;
      _bioController.text = user.bio;
      for (int i = 0; i < user.profilePictures.length && i < 6; i++) {
        _profilePictures[i] = user.profilePictures[i];
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  Future<void> _pickImage(int index) async {
    final picker = ImagePicker();
    try {
      final image = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 70,
      );
      if (image != null) {
        setState(() {
          _profilePictures[index] = image.path;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not access gallery: $e')));
      }
    }
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;
    // We now allow empty profile pictures; the default avatar will be used.

    setState(() => _isSaving = true);

    try {
      final userRepo = ref.read(userRepositoryProvider);
      final user = ref.read(currentUserModelProvider).valueOrNull;
      if (user == null) throw Exception('No authenticated profile found');

      final List<String> uploadedUrls = [];
      for (int i = 0; i < _profilePictures.length; i++) {
        final path = _profilePictures[i];
        if (path != null) {
          if (path.startsWith('http://') ||
              path.startsWith('https://') ||
              path.startsWith('base64:')) {
            uploadedUrls.add(path);
          } else {
            final base64String = await compressAndEncodeImage(path);
            uploadedUrls.add(base64String);
          }
        }
      }

      await userRepo.updateUserProfile(
        uid: user.uid,
        name: _nameController.text.trim(),
        bio: _bioController.text.trim(),
        profilePictures: uploadedUrls,
      );

      ref.invalidate(currentUserModelProvider);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Profile updated successfully!'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: Theme.of(context).colorScheme.error,
            behavior: SnackBarBehavior.floating,
          ),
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
    final cardBg = AppTheme.darkGray;
    final borderBg = AppTheme.borderGray;
    final subTextColor = AppTheme.textSecondary;
    final iconColor = AppTheme.textTertiary;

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

    return Scaffold(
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
            TextButton(
              onPressed: _saveProfile,
              child: Text(
                'Save',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  fontSize: 16,
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Pictures Selection Layout (1 large + 2 small slots)
                Text(
                  'Profile Pictures',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    fontSize: 22,
                  ),
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final double totalWidth = constraints.maxWidth;
                    final double gap = 12.0;
                    final double itemWidth = (totalWidth - (2 * gap)) / 3;

                    Widget buildBox(int index, double w, double h) {
                      final hasImage = _profilePictures[index] != null;
                      return GestureDetector(
                        onTap: () => _pickImage(index),
                        child: Stack(
                          children: [
                            Container(
                              width: w,
                              height: h,
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: hasImage
                                      ? Colors.transparent
                                      : borderBg,
                                  width: 1.5,
                                ),
                                boxShadow: hasImage
                                    ? [
                                        BoxShadow(
                                          color: Colors.white.withValues(
                                            alpha: 0.1,
                                          ),
                                          blurRadius: 10,
                                          offset: const Offset(0, 4),
                                        ),
                                      ]
                                    : [],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(19),
                                child: hasImage
                                    ? _buildImageWidget(
                                        _profilePictures[index]!,
                                      )
                                    : (index == 0
                                          ? Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                getUserImageWidget(
                                                  '',
                                                  fit: BoxFit.cover,
                                                ),
                                                Container(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.3),
                                                  child: const Center(
                                                    child: Icon(
                                                      Icons.add_a_photo_rounded,
                                                      color: Colors.white,
                                                      size: 28,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            )
                                          : Center(
                                              child: Icon(
                                                Icons.add_rounded,
                                                color: iconColor,
                                                size: 32,
                                              ),
                                            )),
                              ),
                            ),
                            if (hasImage)
                              Positioned(
                                top: 8,
                                right: 8,
                                child: GestureDetector(
                                  onTap: () {
                                    setState(() {
                                      _profilePictures[index] = null;
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.6,
                                      ),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.close_rounded,
                                      color: Colors.white,
                                      size: 16,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    }

                    return Column(
                      children: [
                        Row(
                          children: [
                            // Large Primary (2 columns, 2 rows)
                            buildBox(
                              0,
                              itemWidth * 2 + gap,
                              itemWidth * 2 + gap,
                            ),
                            SizedBox(width: gap),
                            // Right column (2 small photos)
                            Column(
                              children: [
                                buildBox(1, itemWidth, itemWidth),
                                SizedBox(height: gap),
                                buildBox(2, itemWidth, itemWidth),
                              ],
                            ),
                          ],
                        ),
                        SizedBox(height: gap),
                        Row(
                          children: [
                            buildBox(3, itemWidth, itemWidth),
                            SizedBox(width: gap),
                            buildBox(4, itemWidth, itemWidth),
                            SizedBox(width: gap),
                            buildBox(5, itemWidth, itemWidth),
                          ],
                        ),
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
                FilledButton.icon(
                  onPressed: _isSaving ? null : _saveProfile,
                  icon: const Icon(Icons.check_rounded, size: 22),
                  label: const Text('Save Profile'),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildImageWidget(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return Image.network(path, fit: BoxFit.cover);
    }
    if (path.startsWith('base64:') || path.startsWith('data:image/')) {
      return getUserImageWidget(path, fit: BoxFit.cover);
    }
    try {
      final file = File(path);
      if (file.existsSync()) {
        return Image.file(file, fit: BoxFit.cover);
      }
    } catch (_) {}
    return getUserImageWidget(path, fit: BoxFit.cover);
  }
}
