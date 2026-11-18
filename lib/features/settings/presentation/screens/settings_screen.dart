import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:geolocator/geolocator.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../discovery/presentation/controllers/discovery_providers.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../connections/data/repositories/interaction_repository.dart';
import '../../../../core/widgets/image_helper.dart';
import 'edit_profile_screen.dart';
import 'legal_screens.dart';
import '../../../safety/presentation/screens/blocked_users_screen.dart';
import '../../../admin/presentation/screens/admin_portal_screen.dart';
import '../../../admin/presentation/controllers/admin_controller.dart';
import '../../../../main.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  void _showSettings(BuildContext context, WidgetRef ref) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktop = screenWidth >= 700;

    if (isDesktop) {
      showDialog(
        context: context,
        builder: (modalContext) {
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Center(
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: 480, maxHeight: 720),
                child: Container(
                  decoration: BoxDecoration(
                    color: AppTheme.darkGray,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppTheme.borderGray, width: 1.2),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black54,
                        blurRadius: 24,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Dialog Header
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 16,
                          ),
                          decoration: const BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: AppTheme.borderGray,
                                width: 0.8,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.tune_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'Settings & Preferences',
                                style: GoogleFonts.inter(
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                  fontSize: 16,
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: AppTheme.textSecondary,
                                  size: 20,
                                ),
                                tooltip: 'Close (Esc)',
                                onPressed: () => Navigator.pop(modalContext),
                              ),
                            ],
                          ),
                        ),
                        Flexible(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(20),
                            child: _SettingsBody(
                              parentContext: context,
                              modalContext: modalContext,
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
        },
      );
    } else {
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (modalContext) {
          return Container(
            decoration: AppDecorations.bottomSheet(),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppDecorations.dragHandle(),
                  Text(
                    'Settings & Preferences',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      fontSize: 18,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  _SettingsBody(
                    parentContext: context,
                    modalContext: modalContext,
                  ),
                ],
              ),
            ),
          );
        },
      );
    }
  }

  Widget _buildFunStatCard(
    String label,
    int value,
    IconData icon,
    Color iconColor, {
    String? tooltip,
  }) {
    return Expanded(
      child: Tooltip(
        message: tooltip ?? label,
        child: MouseRegion(
          cursor: SystemMouseCursors.basic,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              color: AppTheme.darkGray,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppTheme.borderGray, width: 1),
              boxShadow: [
                BoxShadow(
                  color: iconColor.withValues(alpha: 0.15),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: iconColor, size: 28),
                const SizedBox(height: 12),
                Text(
                  '$value',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w800,
                    fontSize: 22,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUserAsync = ref.watch(currentUserModelProvider);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: null,
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 16),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.5),
              shape: BoxShape.circle,
            ),
            child: IconButton(
              icon: const Icon(
                Icons.settings_outlined,
                size: 22,
                color: Colors.white,
              ),
              tooltip: 'Settings & Privacy',
              onPressed: () => _showSettings(context, ref),
            ),
          ),
        ],
      ),
      body: currentUserAsync.when(
        data: (user) {
          if (user == null) {
            return Center(
              child: Text(
                'No profile found. Please sign in again.',
                style: GoogleFonts.inter(color: AppTheme.textSecondary),
              ),
            );
          }

          final profilePic = user.profilePicture;
          final posts = user.posts;
          final totalPhotosCount =
              (profilePic.isNotEmpty ? 1 : 0) + posts.length;
          final likesAsync = ref.watch(
            receivedLikesStreamProvider(currentUserId: user.uid),
          );
          final sentLikesAsync = ref.watch(
            sentLikesStreamProvider(currentUserId: user.uid),
          );

          final likesCount = likesAsync.valueOrNull?.length ?? 0;
          final sentLikesCount = sentLikesAsync.valueOrNull?.length ?? 0;

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 40),
                child: Column(
                  children: [
                    // Primary Photo with Gradient Overlay
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: Colors.white, width: 1.5),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black26,
                              blurRadius: 10,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(22.5),
                          child: Stack(
                            alignment: Alignment.bottomLeft,
                            children: [
                              AspectRatio(
                                aspectRatio: 4 / 5,
                                child: Tooltip(
                                  message: profilePic.isNotEmpty
                                      ? 'Click to view photo'
                                      : '',
                                  child: MouseRegion(
                                    cursor: profilePic.isNotEmpty
                                        ? SystemMouseCursors.click
                                        : MouseCursor.defer,
                                    child: GestureDetector(
                                      onTap: () {
                                        if (profilePic.isNotEmpty) {
                                          showFullScreenPhotoViewer(
                                            context,
                                            [profilePic],
                                            initialIndex: 0,
                                          );
                                        }
                                      },
                                      child: getUserImageWidget(
                                        profilePic,
                                        fit: BoxFit.cover,
                                        width: double.infinity,
                                        height: double.infinity,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              // Gradient Overlay for Text
                              Positioned(
                                bottom: 0,
                                left: 0,
                                right: 0,
                                height: 200,
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.transparent,
                                        Colors.black.withValues(alpha: 0.8),
                                        Colors.black,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              // User Info
                              Positioned(
                                bottom: 24,
                                left: 20,
                                right: 20,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            user.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 32,
                                              color: Colors.white,
                                              height: 1.1,
                                              shadows: [
                                                Shadow(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.5),
                                                  blurRadius: 10,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      user.bio,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 15,
                                        color:
                                            Colors.white.withValues(alpha: 0.9),
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 32),

                    // Stats Section
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20.0),
                      child: Row(
                        children: [
                          _buildFunStatCard(
                            'Photos',
                            totalPhotosCount,
                            Icons.photo_library_rounded,
                            const Color(0xFFC77DFF),
                            tooltip: 'Photos on your profile',
                          ),
                          const SizedBox(width: 12),
                          _buildFunStatCard(
                            'Likes',
                            likesCount,
                            Icons.favorite_rounded,
                            const Color(0xFFFF6B6B),
                            tooltip: 'People who liked your profile',
                          ),
                          const SizedBox(width: 12),
                          _buildFunStatCard(
                            'Liked',
                            sentLikesCount,
                            Icons.send_rounded,
                            const Color(0xFF4ECDC4),
                            tooltip: 'Profiles you expressed interest in',
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 28),

                    // Action Buttons (Edit Profile + Settings & Privacy)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20.0),
                      child: Row(
                        children: [
                          Expanded(
                            child: Tooltip(
                              message: 'Edit name, bio, and profile photos',
                              child: FilledButton.icon(
                                style: AppButtons.primary(borderRadius: 16),
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) =>
                                          const EditProfileScreen(),
                                    ),
                                  );
                                },
                                icon: const Icon(
                                  Icons.edit_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  'Edit Profile',
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Tooltip(
                              message: 'Configure privacy, ghost mode, and account',
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(
                                    color: AppTheme.borderGray,
                                    width: 1.2,
                                  ),
                                  backgroundColor: AppTheme.darkGray,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                ),
                                onPressed: () => _showSettings(context, ref),
                                icon: const Icon(
                                  Icons.tune_rounded,
                                  size: 18,
                                  color: Colors.white,
                                ),
                                label: Text(
                                  'Settings',
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 32),

                    // Posts Section
                    if (posts.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20.0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Posts',
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w700,
                              fontSize: 20,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      for (int i = 0; i < posts.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: 24,
                            left: 16,
                            right: 16,
                          ),
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(24),
                              border:
                                  Border.all(color: Colors.white, width: 1.5),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 10,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(22.5),
                              child: AspectRatio(
                                aspectRatio: 4 / 5,
                                child: Tooltip(
                                  message: 'Click to view photo',
                                  child: MouseRegion(
                                    cursor: SystemMouseCursors.click,
                                    child: GestureDetector(
                                      onTap: () => showFullScreenPhotoViewer(
                                        context,
                                        posts,
                                        initialIndex: i,
                                      ),
                                      child: getUserImageWidget(
                                        posts[i],
                                        fit: BoxFit.cover,
                                        width: double.infinity,
                                        height: double.infinity,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28.0),
            child: Text(
              'We couldn\'t load your profile. Pull down to try again.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(color: const Color(0xFFFF6B6B)),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────
// Settings Body Component
// ─────────────────────────────────────────────
class _SettingsBody extends ConsumerWidget {
  final BuildContext parentContext;
  final BuildContext modalContext;

  const _SettingsBody({
    required this.parentContext,
    required this.modalContext,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGhostMode = ref.watch(ghostModeControllerProvider);
    final isAdmin = ref.watch(isAdminProvider).value ?? false;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Ghost Mode Toggle
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
          decoration: AppDecorations.card(borderRadius: 16),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isGhostMode
                      ? Colors.amber.withValues(alpha: 0.15)
                      : AppTheme.subtleGray,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.visibility_off_outlined,
                  color: isGhostMode ? Colors.amber : AppTheme.textSecondary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Ghost Mode',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isGhostMode
                                ? Colors.amber.withValues(alpha: 0.2)
                                : Colors.green.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            isGhostMode ? 'Hidden' : 'Visible',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isGhostMode
                                  ? Colors.amber
                                  : Colors.greenAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Disappear from radars while keeping chats',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 28,
                child: Switch(
                  value: isGhostMode,
                  onChanged: (val) {
                    ref
                        .read(ghostModeControllerProvider.notifier)
                        .setGhostMode(val);
                    if (val) {
                      AppFeedback.showInfo(
                        parentContext,
                        'Ghost Mode enabled. Your profile is hidden from nearby radars.',
                      );
                    } else {
                      AppFeedback.showSuccess(
                        parentContext,
                        'Ghost Mode disabled. Your profile is now visible nearby.',
                      );
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Settings menu items
        _SettingsMenuItem(
          icon: Icons.person_outline_rounded,
          label: 'Edit Profile',
          onTap: () {
            Navigator.pop(modalContext);
            Navigator.push(
              parentContext,
              MaterialPageRoute(
                builder: (context) => const EditProfileScreen(),
              ),
            );
          },
        ),
        _SettingsMenuItem(
          icon: Icons.location_on_outlined,
          label: 'Location Settings',
          onTap: () async {
            Navigator.pop(modalContext);
            if (kIsWeb) {
              AppDialogs.showInfoDialog(
                parentContext,
                title: 'Browser Location Permissions',
                message:
                    'To manage location permissions on the web, click the tune/lock icon in your browser address bar and adjust Location permissions.',
              );
            } else {
              await Geolocator.openLocationSettings();
            }
          },
        ),
        _SettingsMenuItem(
          icon: Icons.notifications_none_rounded,
          label: 'Notifications',
          onTap: () async {
            Navigator.pop(modalContext);
            if (kIsWeb) {
              AppDialogs.showInfoDialog(
                parentContext,
                title: 'Browser Notifications',
                message:
                    'To manage notifications on the web, click the tune/lock icon in your browser address bar and adjust Notification permissions.',
              );
            } else {
              await Geolocator.openAppSettings();
            }
          },
        ),
        _SettingsMenuItem(
          icon: Icons.block_outlined,
          label: 'Blocked Users',
          onTap: () {
            Navigator.pop(modalContext);
            Navigator.push(
              parentContext,
              MaterialPageRoute(
                builder: (context) => const BlockedUsersScreen(),
              ),
            );
          },
        ),
        if (isAdmin)
          _SettingsMenuItem(
            icon: Icons.admin_panel_settings_outlined,
            label: 'Admin Portal',
            onTap: () {
              Navigator.pop(modalContext);
              Navigator.push(
                parentContext,
                MaterialPageRoute(
                  builder: (context) => const AdminPortalScreen(),
                ),
              );
            },
          ),
        _SettingsMenuItem(
          icon: Icons.privacy_tip_outlined,
          label: 'Privacy Policy',
          onTap: () {
            Navigator.pop(modalContext);
            Navigator.push(
              parentContext,
              MaterialPageRoute(
                builder: (context) => const PrivacyPolicyScreen(),
              ),
            );
          },
        ),
        _SettingsMenuItem(
          icon: Icons.description_outlined,
          label: 'Terms of Service',
          onTap: () {
            Navigator.pop(modalContext);
            Navigator.push(
              parentContext,
              MaterialPageRoute(
                builder: (context) => const TermsOfServiceScreen(),
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        Container(height: 0.5, color: AppTheme.borderGray),
        const SizedBox(height: 16),

        // Log Out Button
        FilledButton.icon(
          style: AppButtons.primary(borderRadius: 14),
          onPressed: () async {
            final confirm = await AppDialogs.showConfirmDialog(
              context: modalContext,
              title: 'Log Out',
              content: 'Are you sure you want to log out of AroundU?',
              cancelText: 'Cancel',
              confirmText: 'Log Out',
            );

            if (confirm == true) {
              if (modalContext.mounted) {
                Navigator.pop(modalContext);
              }
              try {
                await ref.read(authRepositoryProvider).signOut();
                rootNavigatorKey.currentState?.pushAndRemoveUntil(
                  MaterialPageRoute(
                    builder: (context) => const OnboardingRouter(),
                  ),
                  (route) => false,
                );
              } catch (e) {
                debugPrint('[SettingsScreen] Logout error: $e');
                final navCtx = rootNavigatorKey.currentContext ?? parentContext;
                if (navCtx.mounted) {
                  AppFeedback.showError(
                    navCtx,
                    'Unable to log out: $e',
                  );
                }
              }
            }
          },
          icon: const Icon(Icons.logout_rounded, size: 18),
          label: Text(
            'Log Out',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 12),

        // Delete Account Button
        TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFFF6B6B),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          onPressed: () async {
            final confirm = await AppDialogs.showConfirmDialog(
              context: modalContext,
              title: 'Delete Account?',
              content:
                  'This will permanently delete your profile, matches, chat history, and all associated data. This action cannot be undone.',
              cancelText: 'Cancel',
              confirmText: 'Delete Permanently',
              isDestructive: true,
            );

            if (confirm == true) {
              if (modalContext.mounted) {
                Navigator.pop(modalContext);
              }

              final navCtx = rootNavigatorKey.currentContext ?? parentContext;
              if (navCtx.mounted) {
                showDialog(
                  context: navCtx,
                  barrierDismissible: false,
                  builder: (context) => Center(
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: AppDecorations.card(borderRadius: 20),
                      child: const CircularProgressIndicator(
                        strokeWidth: 3,
                        valueColor: AlwaysStoppedAnimation(Colors.white),
                      ),
                    ),
                  ),
                );
              }

              try {
                final currentUid =
                    ref.read(authRepositoryProvider).currentUser?.uid;
                if (currentUid != null) {
                  await ref
                      .read(interactionRepositoryProvider)
                      .removeAllUserLikesAndLiked(currentUid)
                      .catchError((_) {});

                  await ref
                      .read(userRepositoryProvider)
                      .scrubAndDeactivateAccount(currentUid)
                      .catchError((_) {});
                }

                await ref.read(authRepositoryProvider).deleteCurrentUser();

                rootNavigatorKey.currentState?.pushAndRemoveUntil(
                  MaterialPageRoute(
                    builder: (context) => const OnboardingRouter(),
                  ),
                  (route) => false,
                );
              } catch (e) {
                final activeCtx = rootNavigatorKey.currentContext ?? parentContext;
                if (activeCtx.mounted) {
                  Navigator.of(activeCtx, rootNavigator: true).maybePop();
                  AppFeedback.showError(
                    activeCtx,
                    'Something went wrong while deleting your account. Please try again later.',
                  );
                }
              }
            }
          },
          icon: const Icon(Icons.delete_forever_outlined, size: 18),
          label: Text(
            'Delete Account',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w600,
              color: Colors.redAccent,
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────
// Settings menu item — consistent style with hover
// ─────────────────────────────────────────────
class _SettingsMenuItem extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SettingsMenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  State<_SettingsMenuItem> createState() => _SettingsMenuItemState();
}

class _SettingsMenuItemState extends State<_SettingsMenuItem> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: _isHovered
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _isHovered
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.transparent,
              width: 1,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: widget.onTap,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Icon(
                      widget.icon,
                      color:
                          _isHovered ? Colors.white : AppTheme.textSecondary,
                      size: 20,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        widget.label,
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color:
                          _isHovered ? Colors.white70 : AppTheme.subtleGray,
                      size: 20,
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
}
