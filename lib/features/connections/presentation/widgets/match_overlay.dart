import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import '../../../discovery/data/models/nearby_user.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';

class MatchOverlay extends ConsumerStatefulWidget {
  final UserModel matchedUser;
  final VoidCallback onSendMessage;
  final VoidCallback onKeepLooking;

  const MatchOverlay({
    super.key,
    required this.matchedUser,
    required this.onSendMessage,
    required this.onKeepLooking,
  });

    /// Static helper to launch the celebration modal
    static void show({
      required BuildContext context,
      required UserModel matchedUser,
      required VoidCallback onSendMessage,
      required VoidCallback onKeepLooking,
    }) {
      showGeneralDialog(
        context: context,
        barrierDismissible: false,
        barrierColor: AppTheme.scrimColor(context),
        transitionDuration: const Duration(milliseconds: 250),
        pageBuilder: (context, anim1, anim2) {
          return MatchOverlay(
            matchedUser: matchedUser,
            onSendMessage: onSendMessage,
            onKeepLooking: onKeepLooking,
          );
        },
        transitionBuilder: (context, anim1, anim2, child) {
          final scale = Tween<double>(
            begin: 0.95,
            end: 1.0,
          ).animate(CurvedAnimation(parent: anim1, curve: Curves.easeOutCubic));
          final opacity = Tween<double>(
            begin: 0.0,
            end: 1.0,
          ).animate(CurvedAnimation(parent: anim1, curve: Curves.easeOut));
          return Opacity(
            opacity: opacity.value,
            child: Transform.scale(scale: scale.value, child: child),
          );
        },
      );
    }

  @override
  ConsumerState<MatchOverlay> createState() => _MatchOverlayState();
}

class _MatchOverlayState extends ConsumerState<MatchOverlay> {
  @override
  Widget build(BuildContext context) {
    final matchedUser = widget.matchedUser;
    final currentUserAsync = ref.watch(currentUserModelProvider);
    final currentUser = currentUserAsync.valueOrNull;
    final currentUserImageUrl = currentUser?.profilePicture ?? '';
    final matchedUserImageUrl = matchedUser.profilePicture;

    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        scaffoldStyle: .delta(backgroundColor: Colors.transparent),
        childPad: false,
        child: Stack(
          fit: StackFit.expand,
          children: [
             // Subtle blurred backdrop
             Positioned.fill(
               child: BackdropFilter(
                 filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                 child: Container(color: AppTheme.scrimColor(context)),
               ),
             ),

            // Content
            SafeArea(
              child: Stack(
                children: [
                  Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24.0,
                        vertical: 24.0,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // Heart badge
                            Container(
                              width: 58,
                              height: 58,
                              decoration: BoxDecoration(
                                color: AppTheme.darkGray,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppTheme.heartRed.withValues(alpha: 0.45),
                                  width: 1.0,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppTheme.heartRed.withValues(alpha: 0.25),
                                    blurRadius: 22,
                                  ),
                                ],
                              ),
                              child: const Icon(
                                FLucideIcons.heart,
                                color: AppTheme.heartRed,
                                size: 24,
                              ),
                            ),
                            const SizedBox(height: 22),

                             // Celebration Header
                             Text(
                               'You\'re Connected',
                               textAlign: TextAlign.center,
                               style: AppTheme.sora(
                                 color: AppTheme.textPrimaryColor(context),
                                 fontWeight: FontWeight.w700,
                                 fontSize: 27,
                                 letterSpacing: -0.6,
                               ),
                             ),
                             const SizedBox(height: 8),
                             Text(
                               'You and ${matchedUser.name} liked each other nearby.',
                               textAlign: TextAlign.center,
                               style: AppTheme.sora(
                                 color: AppTheme.textSecondaryColor(context),
                                 fontWeight: FontWeight.w400,
                                 fontSize: 14,
                                 height: 1.45,
                               ),
                             ),

                            const SizedBox(height: 36),

                            // Interlocking Circle Avatars
                            SizedBox(
                              height: 112,
                              width: 176,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Positioned(
                                    left: 0,
                                    child: AroundUAvatar(
                                      imageUrl: currentUserImageUrl,
                                      size: 98,
                                      ringColor: AppTheme.black,
                                      borderWidth: 3,
                                    ),
                                  ),
                                  Positioned(
                                    right: 0,
                                    child: AroundUAvatar(
                                      imageUrl: matchedUserImageUrl,
                                      size: 98,
                                      ringColor: AppTheme.black,
                                      borderWidth: 3,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 40),

                            // Action Button 1: Send Message (Primary)
                            AroundUPressScale(
                              enableHaptics: true,
                              child: FButton(
                                variant: .primary,
                                size: .lg,
                                prefix: const Icon(
                                  FLucideIcons.messageCircle,
                                  size: 17,
                                ),
                                onPress: () {
                                  Navigator.pop(context);
                                  widget.onSendMessage();
                                },
                                child: const Text('Send a Message'),
                              ),
                            ),

                            const SizedBox(height: 10),

                            // Action Button 2: Keep Looking (Secondary)
                            AroundUPressScale(
                              enableHaptics: true,
                              child: FButton(
                                variant: .outline,
                                size: .lg,
                                onPress: () {
                                  Navigator.pop(context);
                                  widget.onKeepLooking();
                                },
                                child: const Text('Keep Exploring'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 10,
                    right: 12,
                    child: Tooltip(
                      message: 'Dismiss',
                      child: FButton.icon(
                        variant: .ghost,
                        size: .sm,
                        onPress: () {
                          Navigator.pop(context);
                          widget.onKeepLooking();
                        },
                        child: const Icon(
                          FLucideIcons.x,
                          color: AppTheme.textSecondary,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


