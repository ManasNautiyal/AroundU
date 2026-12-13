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
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/image_helper.dart';
import 'edit_profile_screen.dart';
import 'legal_screens.dart';
import '../../../safety/presentation/screens/blocked_users_screen.dart';
import '../../../connections/presentation/screens/inbox_screen.dart';
import '../../../admin/presentation/screens/admin_portal_screen.dart';
import '../../../admin/presentation/controllers/admin_controller.dart';
import '../../../onboarding/presentation/controllers/onboarding_providers.dart';
import '../../../auth/presentation/screens/reset_password_screen.dart';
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
            elevation: 0,
            shadowColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            shape: const RoundedRectangleBorder(side: BorderSide.none),
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(maxWidth: 480, maxHeight: 720),
              child: Container(
                decoration: BoxDecoration(
                  color: AppTheme.offBlack,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSheet),
                  border: Border.all(color: AppTheme.borderGray, width: 0.8),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black54,
                      blurRadius: 24,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSheet),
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
                              Expanded(
                                child: Text(
                                  'Settings & Preferences',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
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
            );
          },
        );
      } else {
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (modalContext) {
          return SafeArea(
            top: true,
            bottom: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(modalContext).height * 0.88,
              ),
              child: Container(
                decoration: AppDecorations.bottomSheet(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppDecorations.dragHandle(),
                    Row(
                      children: [
                        const SizedBox(width: 40),
                        Expanded(
                          child: Text(
                            'Settings & Preferences',
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              fontSize: 18,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.close_rounded,
                            color: AppTheme.textSecondary,
                            size: 20,
                          ),
                          tooltip: 'Close',
                          onPressed: () => Navigator.pop(modalContext),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Flexible(
                      child: SingleChildScrollView(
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
          );
        },
      );
    }
  }

  Widget _buildStatCard(
    String label,
    int value,
    IconData icon, {
    String? tooltip,
    VoidCallback? onTap,
  }) {
    final cardContent = Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
      decoration: BoxDecoration(
        color: AppTheme.darkGray,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: AppTheme.borderGray, width: 0.8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: AppTheme.textSecondary, size: 20),
          const SizedBox(height: 8),
          Text(
            '$value',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w700,
              fontSize: 18,
              color: Colors.white,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w400,
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );

    return Expanded(
      child: Tooltip(
        message: tooltip ?? label,
        child: onTap != null
            ? Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  onTap: onTap,
                  child: cardContent,
                ),
              )
            : cardContent,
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
                          color: AppTheme.darkGray,
                          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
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
                                height: 180,
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.transparent,
                                        Colors.black.withValues(alpha: 0.65),
                                        Colors.black.withValues(alpha: 0.95),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              // User Info
                              Positioned(
                                bottom: 20,
                                left: 18,
                                right: 18,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    RichText(
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      text: TextSpan(
                                        children: [
                                          TextSpan(
                                            text: user.name,
                                            style: GoogleFonts.inter(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 24,
                                              color: Colors.white,
                                              letterSpacing: -0.4,
                                            ),
                                          ),
                                          if (user.age != null)
                                            TextSpan(
                                              text: ', ${user.age}',
                                              style: GoogleFonts.inter(
                                                fontWeight: FontWeight.w400,
                                                fontSize: 22,
                                                color: Colors.white.withValues(alpha: 0.9),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (user.gender != null &&
                                        user.gender!.trim().isNotEmpty &&
                                        user.gender!.toLowerCase() != 'other' &&
                                        user.gender!.toLowerCase() != 'prefer not to say') ...[
                                      const SizedBox(height: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          user.gender![0].toUpperCase() + user.gender!.substring(1),
                                          style: GoogleFonts.inter(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w500,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (user.bio.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        user.bio,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.inter(
                                          fontSize: 14,
                                          color: Colors.white.withValues(alpha: 0.85),
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Stats Section
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                      child: Row(
                        children: [
                          _buildStatCard(
                            'Photos',
                            totalPhotosCount,
                            Icons.photo_library_outlined,
                            tooltip: 'View and edit profile photos',
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => const EditProfileScreen(),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 10),
                          _buildStatCard(
                            'Likes',
                            likesCount,
                            Icons.favorite_outline_rounded,
                            tooltip: 'See who liked your profile',
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const InboxScreen(selectedTabOverride: 1),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 10),
                          _buildStatCard(
                            'Liked',
                            sentLikesCount,
                            Icons.send_outlined,
                            tooltip: 'Profiles you liked',
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const InboxScreen(selectedTabOverride: 1),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Action Buttons (Edit Profile + Settings & Privacy)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                      child: Row(
                        children: [
                          Expanded(
                            child: Tooltip(
                              message: 'Edit name, bio, and profile photos',
                              child: FilledButton.icon(
                                style: AppButtons.primary(borderRadius: AppTheme.radiusMd),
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
                                  Icons.edit_outlined,
                                  size: 16,
                                ),
                                label: const Text('Edit Profile'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Tooltip(
                              message: 'Configure privacy, Go Undercover, and account',
                              child: OutlinedButton.icon(
                                style: AppButtons.secondary(borderRadius: AppTheme.radiusMd),
                                onPressed: () => _showSettings(context, ref),
                                icon: const Icon(
                                  Icons.tune_rounded,
                                  size: 16,
                                  color: Colors.white,
                                ),
                                label: const Text('Settings'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Interests Section
                    if (user.interests.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18.0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Interests',
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              letterSpacing: -0.2,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18.0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: user.interests
                                .map(
                                  (interest) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.darkGray,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: AppTheme.borderGray,
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Text(
                                      interest,
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.white.withValues(alpha: 0.9),
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ),
                    ],

                    if (posts.isNotEmpty) ...[
                      const SizedBox(height: 28),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18.0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Posts',
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              letterSpacing: -0.2,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      for (int i = 0; i < posts.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: 16,
                            left: 16,
                            right: 16,
                          ),
                          child: Container(
                            decoration: BoxDecoration(
                              color: AppTheme.darkGray,
                              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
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
    final isAdmin = ref.watch(isAdminProvider).valueOrNull ?? false;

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
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: isGhostMode
                      ? AppTheme.warningAmber.withValues(alpha: 0.12)
                      : AppTheme.darkGray,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  border: Border.all(
                    color: isGhostMode
                        ? AppTheme.warningAmber.withValues(alpha: 0.3)
                        : AppTheme.borderGray,
                    width: 0.8,
                  ),
                ),
                child: Icon(
                  Icons.visibility_off_outlined,
                  color: isGhostMode ? AppTheme.warningAmber : AppTheme.textSecondary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Go Undercover',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            fontSize: 13.5,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: isGhostMode
                                ? AppTheme.warningAmber.withValues(alpha: 0.12)
                                : Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(4),
                            border: isGhostMode
                                ? null
                                : Border.all(
                                    color: AppTheme.borderGray,
                                    width: 0.6,
                                  ),
                          ),
                          child: Text(
                            isGhostMode ? 'Hidden' : 'Visible',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isGhostMode
                                  ? AppTheme.warningAmber
                                  : AppTheme.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Disappear from nearby radars while keeping chats',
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
                        'Undercover on. Your profile is hidden nearby.',
                      );
                    } else {
                      AppFeedback.showSuccess(
                        parentContext,
                        'Undercover off. Your profile is now visible nearby.',
                      );
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Settings menu items (push onto modal Navigator so Back returns to Settings)
        _SettingsMenuItem(
          icon: Icons.person_outline_rounded,
          label: 'Edit Profile',
          onTap: () {
            Navigator.of(modalContext).push(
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
            if (kIsWeb) {
              AppDialogs.showInfoDialog(
                modalContext,
                title: 'Browser Location Permissions',
                message:
                    'Click the icon next to the address bar to allow Location.',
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
            if (kIsWeb) {
              AppDialogs.showInfoDialog(
                modalContext,
                title: 'Browser Notifications',
                message:
                    'Click the icon next to the address bar to allow Notifications.',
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
            Navigator.of(modalContext).push(
              MaterialPageRoute(
                builder: (context) => const BlockedUsersScreen(),
              ),
            );
          },
        ),
        if (isAdmin)
          _SettingsMenuItem(
            icon: Icons.admin_panel_settings_outlined,
            label: 'Admin',
            onTap: () {
              Navigator.of(modalContext).push(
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
            Navigator.of(modalContext).push(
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
            Navigator.of(modalContext).push(
              MaterialPageRoute(
                builder: (context) => const TermsOfServiceScreen(),
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        Container(height: 0.5, color: AppTheme.borderGray),
        const SizedBox(height: 16),

        // Change Password Button (hidden for Google / Apple OAuth accounts)
        if (!ref.read(authRepositoryProvider).isGoogleUser &&
            !ref.read(authRepositoryProvider).isAppleUser) ...[
          OutlinedButton.icon(
            style: AppButtons.secondary(borderRadius: 14),
            onPressed: () {
              Navigator.of(parentContext).push(
                MaterialPageRoute(
                  builder: (_) => const ResetPasswordScreen(),
                ),
              );
            },
            icon: const Icon(Icons.lock_reset_rounded, size: 18),
            label: Text(
              'Change Password',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Log Out Button
        FilledButton.icon(
          style: AppButtons.primary(borderRadius: 14),
          onPressed: () async {
            final authRepo = ref.read(authRepositoryProvider);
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
                await authRepo.signOut();
                rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
              } catch (e) {
                appLog('[SettingsScreen] Logout error: $e');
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
            final authRepo = ref.read(authRepositoryProvider);
            final userRepo = ref.read(userRepositoryProvider);
            final container = ProviderScope.containerOf(
              rootNavigatorKey.currentContext ?? parentContext,
              listen: false,
            );
            final currentUid = authRepo.currentUser?.uid;

            if (currentUid == null) {
              AppFeedback.showError(
                parentContext,
                'No signed-in account found.',
              );
              return;
            }

            final confirmed = await showDialog<bool>(
              context: modalContext,
              builder: (ctx) => _DeleteAccountDialog(authRepo: authRepo),
            );

            if (confirmed != true) return;

            final hostContext = rootNavigatorKey.currentContext ??
                (parentContext.mounted ? parentContext : null);

            // Close the settings bottom sheet/dialog
            if (modalContext.mounted) {
              Navigator.pop(modalContext);
            }

            BuildContext? loadingDialogContext;
            var isLoadingDialogClosed = false;
            void dismissLoadingDialog() {
              if (isLoadingDialogClosed) return;
              isLoadingDialogClosed = true;
              final ctx = loadingDialogContext;
              if (ctx != null && ctx.mounted) {
                Navigator.of(ctx).pop();
              }
            }

            // Show full-screen loading dialog
            if (hostContext != null && hostContext.mounted) {
              showDialog<void>(
                context: hostContext,
                barrierDismissible: false,
                useRootNavigator: true,
                builder: (dialogCtx) {
                  loadingDialogContext = dialogCtx;
                  return Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 22,
                      ),
                      decoration: AppDecorations.card(borderRadius: 20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(
                            strokeWidth: 3,
                            valueColor: AlwaysStoppedAnimation(Colors.white),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Deleting your account...',
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            }

            var accountDeleted = false;
            try {
              // 1. Clean up user's profile pictures from storage while session is active (best effort)
              await userRepo
                  .deleteUserStorageData(currentUid)
                  .catchError((_) {});

              // 2. Atomically delete user account, profile, and all relational rows
              await authRepo.deleteCurrentUser();
              accountDeleted = true;
            } catch (e) {
              appLog('[SettingsScreen] Account deletion error: $e');
              dismissLoadingDialog();
              final activeCtx = rootNavigatorKey.currentContext ??
                  (parentContext.mounted ? parentContext : null);
              if (activeCtx != null && activeCtx.mounted) {
                final errorMsg = e is RequiresRecentLoginException
                    ? 'For security reasons, please log out and sign in again before deleting your account.'
                    : (e is AuthException
                        ? e.message
                        : 'Something went wrong while deleting your account. Please try again.');
                AppFeedback.showError(activeCtx, errorMsg);
              }
            }

            if (!accountDeleted) return;

            dismissLoadingDialog();

            // Use root ProviderContainer rather than SettingsScreen's ref, which
            // may already be disposed once signOut switches OnboardingRouter.
            try {
              container.invalidate(currentUserModelProvider);
              container.invalidate(onboardingStepProvider);
              container.invalidate(onboardingControllerProvider);
              container.invalidate(isAdminProvider);
            } catch (_) {}

            rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);

            final finalCtx =
                rootNavigatorKey.currentContext ?? parentContext;
            if (finalCtx.mounted) {
              AppFeedback.showSuccess(
                finalCtx,
                'Your account has been permanently deleted.',
              );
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
// Multi-step Delete Account Confirmation & Re-auth Dialog
// ─────────────────────────────────────────────
class _DeleteAccountDialog extends StatefulWidget {
  final AuthRepository authRepo;

  const _DeleteAccountDialog({required this.authRepo});

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  static const List<String> _reasons = [
    'Taking a break',
    'Privacy concerns',
    'Found someone',
    'App issues',
    'Other',
  ];

  final _passwordController = TextEditingController();
  final _confirmDeleteTextController = TextEditingController();
  int _step = 0; // 0 = Warning, 1 = Reason & Acknowledgment, 2 = Final Verification
  String? _selectedReason;
  bool _acknowledgedPermanent = false;
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmDeleteTextController.dispose();
    super.dispose();
  }

  Future<void> _handleConfirm() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final isGoogle = widget.authRepo.isGoogleUser;
      final isApple = widget.authRepo.isAppleUser;
      final isPassword = !isGoogle && !isApple;

      if (isPassword) {
        final password = _passwordController.text;
        if (password.isEmpty) {
          setState(() {
            _errorMessage = 'Please enter your password';
            _isLoading = false;
          });
          return;
        }
        await widget.authRepo.reauthenticateWithPassword(password);
      } else {
        if (_confirmDeleteTextController.text.trim().toUpperCase() != 'DELETE') {
          setState(() {
            _errorMessage = 'Please type DELETE to confirm permanent deletion.';
            _isLoading = false;
          });
          return;
        }
      }

      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          if (e is AuthException) {
            _errorMessage = e.message;
          } else {
            _errorMessage = 'Verification failed. Please try again.';
          }
        });
      }
    }
  }

  Widget _buildStepProgress() {
    return Row(
      children: List.generate(3, (index) {
        final isActive = index <= _step;
        return Expanded(
          child: Container(
            height: 4,
            margin: EdgeInsets.only(right: index < 2 ? 6 : 0),
            decoration: BoxDecoration(
              color: isActive
                  ? AppTheme.errorRed
                  : Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildConsequenceRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: AppTheme.errorRed),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isGoogleUser = widget.authRepo.isGoogleUser;
    final isAppleUser = widget.authRepo.isAppleUser;
    final isPasswordUser = !isGoogleUser && !isAppleUser;

    final stepTitles = [
      'Delete Account?',
      'Before You Go',
      'Final Verification',
    ];

    return AlertDialog(
      backgroundColor: AppTheme.offBlack,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusXl),
        side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.errorRed.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.warning_amber_rounded,
                  color: AppTheme.errorRed,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stepTitles[_step],
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        color: AppTheme.errorRed,
                        fontSize: 17,
                        letterSpacing: -0.2,
                      ),
                    ),
                    Text(
                      'Step ${_step + 1} of 3',
                      style: GoogleFonts.inter(
                        color: AppTheme.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildStepProgress(),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_step == 0) ...[
              Text(
                'Are you sure you want to delete your account? The following will be permanently erased:',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 14),
              _buildConsequenceRow(
                Icons.person_off_outlined,
                'Your profile, bio, interests, and uploaded photos',
              ),
              _buildConsequenceRow(
                Icons.heart_broken_outlined,
                'All matches, likes, and pending connection requests',
              ),
              _buildConsequenceRow(
                Icons.chat_bubble_outline_rounded,
                'All your direct messages and room chats',
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.borderGray, width: 0.8),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.visibility_off_outlined,
                      color: Colors.white70,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Taking a break? Turn on Go Undercover in Settings to stay hidden without losing your chats.',
                        style: GoogleFonts.inter(
                          color: AppTheme.textSecondary,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (_step == 1) ...[
              Text(
                'Tell us why you\'re leaving (optional):',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _reasons.map((reason) {
                  final selected = _selectedReason == reason;
                  return ChoiceChip(
                    label: Text(
                      reason,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: selected ? Colors.black : Colors.white,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                    selected: selected,
                    selectedColor: Colors.white,
                    backgroundColor: AppTheme.darkGray,
                    side: const BorderSide(
                      color: AppTheme.borderGray,
                      width: 0.8,
                    ),
                    onSelected: (_) => setState(() {
                      _selectedReason = selected ? null : reason;
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() {
                  _acknowledgedPermanent = !_acknowledgedPermanent;
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.darkGray,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _acknowledgedPermanent
                          ? AppTheme.errorRed.withValues(alpha: 0.6)
                          : AppTheme.borderGray,
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Checkbox(
                        value: _acknowledgedPermanent,
                        activeColor: AppTheme.errorRed,
                        checkColor: Colors.white,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        onChanged: (v) => setState(() {
                          _acknowledgedPermanent = v ?? false;
                        }),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'I understand this action is permanent and my account cannot be recovered.',
                          style: GoogleFonts.inter(
                            color: Colors.white,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else ...[
              Text(
                'Confirm your identity to permanently delete your AroundU account:',
                style: GoogleFonts.inter(
                  color: AppTheme.textSecondary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 14),
              if (isPasswordUser) ...[
                Text(
                  'Enter your account password:',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('delete_account_password'),
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _isLoading ? null : _handleConfirm(),
                  style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Enter password',
                    hintStyle: GoogleFonts.inter(
                      color: AppTheme.textSecondary,
                      fontSize: 13,
                    ),
                    filled: true,
                    fillColor: AppTheme.darkGray,
                    prefixIcon: const Icon(
                      Icons.lock_outline_rounded,
                      size: 20,
                      color: AppTheme.textSecondary,
                    ),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 20,
                        color: AppTheme.textSecondary,
                      ),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      borderSide: const BorderSide(
                        color: AppTheme.borderGray,
                        width: 0.8,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      borderSide: const BorderSide(
                        color: AppTheme.borderGray,
                        width: 0.8,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      borderSide:
                          const BorderSide(color: Colors.white, width: 1.0),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.borderGray, width: 0.8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isAppleUser ? Icons.apple : Icons.account_circle_outlined,
                        color: Colors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isAppleUser
                              ? 'Signed in with Apple (${widget.authRepo.currentUser?.email ?? "account"}).'
                              : 'Signed in with Google (${widget.authRepo.currentUser?.email ?? "account"}).',
                          style: GoogleFonts.inter(
                            color: AppTheme.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Type DELETE below to confirm:',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('delete_account_confirm_phrase'),
                  controller: _confirmDeleteTextController,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _isLoading ? null : _handleConfirm(),
                  style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Type DELETE',
                    hintStyle: GoogleFonts.inter(
                      color: AppTheme.textSecondary,
                      fontSize: 13,
                    ),
                    filled: true,
                    fillColor: AppTheme.darkGray,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      borderSide: const BorderSide(
                        color: AppTheme.borderGray,
                        width: 0.8,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      borderSide: const BorderSide(
                        color: AppTheme.borderGray,
                        width: 0.8,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      borderSide:
                          const BorderSide(color: AppTheme.errorRed, width: 1.0),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
              ],
            ],
            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                style: GoogleFonts.inter(
                  color: AppTheme.errorRed,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (_step == 0) ...[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(
              'Keep Account',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
                fontSize: 13.5,
              ),
            ),
          ),
          FilledButton(
            style: AppButtons.secondary(borderRadius: AppTheme.radiusMd)
                .copyWith(
              foregroundColor: const WidgetStatePropertyAll(Colors.white),
            ),
            onPressed: () => setState(() {
              _errorMessage = null;
              _step = 1;
            }),
            child: Text(
              'Continue',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ),
        ] else if (_step == 1) ...[
          TextButton(
            onPressed: () => setState(() {
              _errorMessage = null;
              _step = 0;
            }),
            child: Text(
              'Back',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
                fontSize: 13.5,
              ),
            ),
          ),
          FilledButton(
            style: AppButtons.destructive(borderRadius: AppTheme.radiusMd),
            onPressed: _acknowledgedPermanent
                ? () => setState(() {
                      _errorMessage = null;
                      _step = 2;
                    })
                : null,
            child: Text(
              'Continue',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ),
        ] else ...[
          TextButton(
            onPressed: _isLoading
                ? null
                : () => setState(() {
                      _errorMessage = null;
                      _step = 1;
                    }),
            child: Text(
              'Back',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
                fontSize: 13.5,
              ),
            ),
          ),
          FilledButton(
            style: AppButtons.destructive(borderRadius: AppTheme.radiusMd),
            onPressed: _isLoading ? null : _handleConfirm,
            child: _isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(Colors.white),
                    ),
                  )
                : Text(
                    'Delete Forever',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
          ),
        ],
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
