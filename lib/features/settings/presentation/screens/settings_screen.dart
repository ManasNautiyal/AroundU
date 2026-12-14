import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:geolocator/geolocator.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../discovery/presentation/controllers/discovery_providers.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../connections/data/repositories/interaction_repository.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/aroundu_ui.dart';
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
      AppDialogs.showAppDialog<void>(
        context: context,
        builder: (modalContext, style, animation) => FDialog(
            animation: animation,
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 720),
            builder: (innerCtx, _) => Material(
              color: Colors.transparent,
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
                            FLucideIcons.slidersHorizontal,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Settings & Preferences',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.inter(
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        Tooltip(
                          message: 'Close (Esc)',
                          child: FButton.icon(
                            variant: .ghost,
                            size: .sm,
                            onPress: () => Navigator.pop(modalContext),
                            child: const Icon(
                              FLucideIcons.x,
                              color: AppTheme.textSecondary,
                              size: 18,
                            ),
                          ),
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
        );
    } else {
      showAroundUModalSheet<void>(
        context: context,
        maxWidth: 520,
        builder: (modalContext) {
          return Material(
            color: AppTheme.offBlack,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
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
                            style: AppTheme.inter(
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              fontSize: 18,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Tooltip(
                          message: 'Close',
                          child: FButton.icon(
                            variant: .ghost,
                            size: .sm,
                            onPress: () => Navigator.pop(modalContext),
                            child: const Icon(
                              FLucideIcons.x,
                              color: AppTheme.textSecondary,
                              size: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUserAsync = ref.watch(currentUserModelProvider);
    final isGhostMode = ref.watch(ghostModeControllerProvider);

    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        scaffoldStyle: .delta(backgroundColor: AppTheme.black),
        childPad: false,
        child: Stack(
          children: [
            currentUserAsync.when(
              data: (user) {
                if (user == null) {
                  return const AroundUEmptyState(
                    icon: FLucideIcons.userX,
                    title: 'No Profile Found',
                    description: 'Please sign in again.',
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
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        MediaQuery.paddingOf(context).top + 56,
                        20,
                        48,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Clean rounded hero portrait (no overlaid text)
                          Container(
                            decoration: BoxDecoration(
                              color: AppTheme.darkGray,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: AppTheme.borderGray,
                                width: 0.9,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(23.5),
                              child: AspectRatio(
                                aspectRatio: 1 / 1.04,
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
                            ),
                          ),
                          const SizedBox(height: 22),

                          // Name & status directly on canvas
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Flexible(
                                child: RichText(
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  text: TextSpan(
                                    children: [
                                      TextSpan(
                                        text: user.name,
                                        style: AppTheme.inter(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 22,
                                          color: AppTheme.textPrimary,
                                          letterSpacing: -0.5,
                                        ),
                                      ),
                                      if (user.age != null)
                                        TextSpan(
                                          text: ', ${user.age}',
                                          style: AppTheme.inter(
                                            fontWeight: FontWeight.w400,
                                            fontSize: 20,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              if (isGhostMode) ...[
                                const SizedBox(width: 10),
                                const AroundUStatusPill(
                                  label: 'Undercover',
                                  icon: FLucideIcons.eyeOff,
                                  accentColor: AppTheme.warningAmber,
                                ),
                              ],
                            ],
                          ),

                          if (user.bio.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              user.bio,
                              maxLines: 5,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.inter(
                                fontSize: 14.5,
                                color: AppTheme.textSecondary,
                                height: 1.48,
                              ),
                            ),
                          ],

                          const SizedBox(height: 18),

                          // Inline minimalist stats row
                          Wrap(
                            spacing: 24,
                            runSpacing: 8,
                            children: [
                              AroundUProfileStat(
                                value: likesCount,
                                label: likesCount == 1 ? 'Like' : 'Likes',
                                tooltip: 'See who liked your profile',
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => const InboxScreen(
                                        selectedTabOverride: 1,
                                      ),
                                    ),
                                  );
                                },
                              ),
                              AroundUProfileStat(
                                value: sentLikesCount,
                                label: 'Liked',
                                tooltip: 'Profiles you liked',
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => const InboxScreen(
                                        selectedTabOverride: 1,
                                      ),
                                    ),
                                  );
                                },
                              ),
                              AroundUProfileStat(
                                value: totalPhotosCount,
                                label: totalPhotosCount == 1 ? 'Post' : 'Posts',
                                tooltip: 'View and edit profile photos',
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) =>
                                          const EditProfileScreen(),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),

                          const SizedBox(height: 20),

                          // Pill Action Button (Edit Profile)
                          AroundUProfilePillButton(
                            icon: const Icon(
                              FLucideIcons.pencil,
                              size: 16,
                              color: AppTheme.textPrimary,
                            ),
                            label: 'Edit Profile',
                            tooltip: 'Edit name, bio, and profile photos',
                            onPress: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const EditProfileScreen(),
                                ),
                              );
                            },
                          ),

                          // Interests
                          if (user.interests.isNotEmpty) ...[
                            const SizedBox(height: 28),
                            Text(
                              'Interests',
                              style: AppTheme.inter(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                                letterSpacing: -0.2,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: user.interests
                                  .map(
                                    (interest) => FBadge(
                                      variant: .secondary,
                                      child: Text(
                                        interest,
                                        style: AppTheme.inter(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                          color: Colors.white.withValues(
                                            alpha: 0.92,
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],

                          // Posts Section
                          if (posts.isNotEmpty) ...[
                            const SizedBox(height: 30),
                            Text(
                              'Posts',
                              style: AppTheme.inter(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                                letterSpacing: -0.2,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 14),
                            for (int i = 0; i < posts.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: AroundUPressScale(
                                  enableHaptics: true,
                                  pressedScale: 0.985,
                                  onTap: () => showFullScreenPhotoViewer(
                                    context,
                                    posts,
                                    initialIndex: i,
                                  ),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: AppTheme.darkGray,
                                      borderRadius: BorderRadius.circular(24),
                                      border: Border.all(
                                        color: AppTheme.borderGray,
                                        width: 0.9,
                                      ),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(23.5),
                                      child: AspectRatio(
                                        aspectRatio: 4 / 5,
                                        child: Tooltip(
                                          message: 'Click to view photo',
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
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
              loading: () => const AroundULoadingView(),
              error: (err, _) => const AroundUEmptyState(
                icon: FLucideIcons.wifiOff,
                title: 'Couldn\'t Load Profile',
                description:
                    'We couldn\'t load your profile. Pull down to try again.',
              ),
            ),
            Positioned(
              top: 0,
              right: 20,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Tooltip(
                    message: 'Settings & Privacy',
                    child: AroundUPressScale(
                      enableHaptics: true,
                      child: FButton.icon(
                        variant: .ghost,
                        size: .sm,
                        onPress: () => _showSettings(context, ref),
                        child: const Icon(
                          FLucideIcons.settings,
                          size: 20,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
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
        FCard(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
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
                          ? AppTheme.warningAmber.withValues(alpha: 0.35)
                          : AppTheme.borderGray,
                      width: 0.8,
                    ),
                  ),
                  child: Icon(
                    FLucideIcons.eyeOff,
                    color: isGhostMode
                        ? AppTheme.warningAmber
                        : AppTheme.textSecondary,
                    size: 17,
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
                            style: AppTheme.inter(
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(width: 8),
                          FBadge(
                            variant: isGhostMode ? .primary : .secondary,
                            child: Text(
                              isGhostMode ? 'Hidden' : 'Visible',
                              style: AppTheme.inter(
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
                        style: AppTheme.inter(
                          fontSize: 11,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FSwitch(
                  value: isGhostMode,
                  onChange: (val) {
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
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Settings menu items (push onto modal Navigator so Back returns to Settings)
        _SettingsMenuItem(
          icon: FLucideIcons.userRound,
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
          icon: FLucideIcons.mapPin,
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
          icon: FLucideIcons.bell,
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
          icon: FLucideIcons.ban,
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
            icon: FLucideIcons.shieldCheck,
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
          icon: FLucideIcons.shield,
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
          icon: FLucideIcons.fileText,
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
        Container(height: 0.8, color: AppTheme.borderGray),
        const SizedBox(height: 16),

        // Change Password Button (hidden for Google / Apple OAuth accounts)
        if (!ref.read(authRepositoryProvider).isGoogleUser &&
            !ref.read(authRepositoryProvider).isAppleUser) ...[
          AroundUPressScale(
            enableHaptics: true,
            child: FButton(
              variant: .outline,
              size: .lg,
              prefix: const Icon(FLucideIcons.keyRound, size: 16),
              onPress: () {
                Navigator.of(parentContext).push(
                  MaterialPageRoute(
                    builder: (_) => const ResetPasswordScreen(),
                  ),
                );
              },
              child: const Text('Change Password'),
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Log Out Button
        AroundUPressScale(
          enableHaptics: true,
          child: FButton(
            variant: .primary,
            size: .lg,
            prefix: const Icon(FLucideIcons.logOut, size: 16),
            onPress: () async {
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
                  rootNavigatorKey.currentState
                      ?.popUntil((route) => route.isFirst);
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
            child: const Text('Log Out'),
          ),
        ),
        const SizedBox(height: 10),

        // Delete Account Button
        FButton(
          variant: .ghost,
          size: .lg,
          prefix: const Icon(
            FLucideIcons.trash2,
            size: 16,
            color: AppTheme.errorRed,
          ),
          onPress: () async {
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

            final confirmed = await AppDialogs.showAppDialog<bool>(
              context: modalContext,
              builder: (ctx, style, animation) => _DeleteAccountDialog(
                authRepo: authRepo,
                animation: animation,
              ),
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
              AppDialogs.showAppDialog<void>(
                context: hostContext,
                barrierDismissible: false,
                builder: (dialogCtx, style, animation) {
                  loadingDialogContext = dialogCtx;
                  return FDialog(
                    animation: animation,
                    constraints: const BoxConstraints(
                      minWidth: 240,
                      maxWidth: 320,
                    ),
                    builder: (_, _) => const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 22,
                      ),
                      child: AroundULoadingView(
                        message: 'Deleting your account...',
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
          child: Text(
            'Delete Account',
            style: AppTheme.inter(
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
  final Animation<double> animation;

  const _DeleteAccountDialog({
    required this.authRepo,
    required this.animation,
  });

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
              style: AppTheme.inter(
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

    return FDialog(
      animation: widget.animation,
      constraints: const BoxConstraints(minWidth: 300, maxWidth: 440),
      builder: (dialogCtx, style) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
                      FLucideIcons.triangleAlert,
                      color: AppTheme.errorRed,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stepTitles[_step],
                          style: AppTheme.inter(
                            fontWeight: FontWeight.w700,
                            color: AppTheme.errorRed,
                            fontSize: 17,
                            letterSpacing: -0.2,
                          ),
                        ),
                        Text(
                          'Step ${_step + 1} of 3',
                          style: AppTheme.inter(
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
              const SizedBox(height: 16),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_step == 0) ...[
                        Text(
                          'Are you sure you want to delete your account? The following will be permanently erased:',
                          style: AppTheme.inter(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 14),
                        _buildConsequenceRow(
                          FLucideIcons.userX,
                          'Your profile, bio, interests, and uploaded photos',
                        ),
                        _buildConsequenceRow(
                          FLucideIcons.heartOff,
                          'All matches, likes, and pending connection requests',
                        ),
                        _buildConsequenceRow(
                          FLucideIcons.messageSquareOff,
                          'All your direct messages and room chats',
                        ),
                        const SizedBox(height: 8),
                        FCard(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                const Icon(
                                  FLucideIcons.eyeOff,
                                  color: Colors.white70,
                                  size: 17,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Taking a break? Turn on Go Undercover in Settings to stay hidden without losing your chats.',
                                    style: AppTheme.inter(
                                      color: AppTheme.textSecondary,
                                      fontSize: 12,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else if (_step == 1) ...[
                        Text(
                          'Tell us why you\'re leaving (optional):',
                          style: AppTheme.inter(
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
                            return AroundUPressScale(
                              enableHaptics: true,
                              onTap: () => setState(() {
                                _selectedReason = selected ? null : reason;
                              }),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? Colors.white
                                      : AppTheme.darkGray,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: selected
                                        ? Colors.white
                                        : AppTheme.borderGray,
                                    width: 0.8,
                                  ),
                                ),
                                child: Text(
                                  reason,
                                  style: AppTheme.inter(
                                    fontSize: 12.5,
                                    color: selected
                                        ? Colors.black
                                        : Colors.white,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 16),
                        AroundUPressScale(
                          enableHaptics: true,
                          onTap: () => setState(() {
                            _acknowledgedPermanent = !_acknowledgedPermanent;
                          }),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppTheme.darkGray,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _acknowledgedPermanent
                                    ? AppTheme.errorRed.withValues(alpha: 0.65)
                                    : AppTheme.borderGray,
                                width: 0.9,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 20,
                                  height: 20,
                                  margin: const EdgeInsets.only(top: 1),
                                  decoration: BoxDecoration(
                                    color: _acknowledgedPermanent
                                        ? AppTheme.errorRed
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: _acknowledgedPermanent
                                          ? AppTheme.errorRed
                                          : AppTheme.textTertiary,
                                      width: 1.4,
                                    ),
                                  ),
                                  child: _acknowledgedPermanent
                                      ? const Icon(
                                          FLucideIcons.check,
                                          size: 13,
                                          color: Colors.white,
                                        )
                                      : null,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'I understand this action is permanent and my account cannot be recovered.',
                                    style: AppTheme.inter(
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
                          style: AppTheme.inter(
                            color: AppTheme.textSecondary,
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (isPasswordUser) ...[
                          FTextField.password(
                            key: const ValueKey('delete_account_password'),
                            control: .managed(controller: _passwordController),
                            label: const Text('Enter your account password'),
                            hint: 'Enter password',
                            textInputAction: .done,
                            prefixBuilder: (ctx, style, _, variants) =>
                                FTextField.prefixIconBuilder(
                              ctx,
                              style,
                              variants,
                              const Icon(FLucideIcons.lock, size: 17),
                            ),
                            onSubmit: (_) {
                              if (!_isLoading) _handleConfirm();
                            },
                          ),
                        ] else ...[
                          FCard(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  Icon(
                                    isAppleUser
                                        ? Icons.apple
                                        : FLucideIcons.circleUserRound,
                                    color: Colors.white,
                                    size: 19,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      isAppleUser
                                          ? 'Signed in with Apple (${widget.authRepo.currentUser?.email ?? "account"}).'
                                          : 'Signed in with Google (${widget.authRepo.currentUser?.email ?? "account"}).',
                                      style: AppTheme.inter(
                                        color: AppTheme.textSecondary,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          FTextField(
                            key: const ValueKey(
                              'delete_account_confirm_phrase',
                            ),
                            control: .managed(
                              controller: _confirmDeleteTextController,
                            ),
                            label: const Text('Type DELETE below to confirm'),
                            hint: 'Type DELETE',
                            textCapitalization: .characters,
                            textInputAction: .done,
                            onSubmit: (_) {
                              if (!_isLoading) _handleConfirm();
                            },
                          ),
                        ],
                      ],
                      if (_errorMessage != null) ...[
                        const SizedBox(height: 12),
                        FAlert(
                          variant: .destructive,
                          icon: const Icon(FLucideIcons.triangleAlert, size: 15),
                          title: Text(_errorMessage!),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 10,
                children: [
                  if (_step == 0) ...[
                    FButton(
                      variant: .outline,
                      mainAxisSize: .min,
                      onPress: () => Navigator.pop(context, false),
                      child: const Text('Keep Account'),
                    ),
                    FButton(
                      variant: .secondary,
                      mainAxisSize: .min,
                      onPress: () => setState(() {
                        _errorMessage = null;
                        _step = 1;
                      }),
                      child: const Text('Continue'),
                    ),
                  ] else if (_step == 1) ...[
                    FButton(
                      variant: .outline,
                      mainAxisSize: .min,
                      onPress: () => setState(() {
                        _errorMessage = null;
                        _step = 0;
                      }),
                      child: const Text('Back'),
                    ),
                    FButton(
                      variant: .destructive,
                      mainAxisSize: .min,
                      onPress: _acknowledgedPermanent
                          ? () => setState(() {
                                _errorMessage = null;
                                _step = 2;
                              })
                          : null,
                      child: const Text('Continue'),
                    ),
                  ] else ...[
                    FButton(
                      variant: .outline,
                      mainAxisSize: .min,
                      onPress: _isLoading
                          ? null
                          : () => setState(() {
                                _errorMessage = null;
                                _step = 1;
                              }),
                      child: const Text('Back'),
                    ),
                    FButton(
                      variant: .destructive,
                      mainAxisSize: .min,
                      prefix: _isLoading
                          ? const FCircularProgress(size: .sm)
                          : null,
                      onPress: _isLoading ? null : _handleConfirm,
                      child: const Text('Delete Forever'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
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
        child: AroundUPressScale(
          enableHaptics: true,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: _isHovered
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _isHovered
                    ? Colors.white.withValues(alpha: 0.14)
                    : Colors.transparent,
                width: 0.9,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  widget.icon,
                  color: _isHovered ? Colors.white : AppTheme.textSecondary,
                  size: 18,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    widget.label,
                    style: AppTheme.inter(
                      color: Colors.white,
                      fontWeight: FontWeight.w500,
                      fontSize: 14,
                    ),
                  ),
                ),
                Icon(
                  FLucideIcons.chevronRight,
                  color: _isHovered ? Colors.white70 : AppTheme.subtleGray,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
