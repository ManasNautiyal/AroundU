import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../discovery/data/models/nearby_user.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/image_helper.dart';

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
      barrierColor: Colors.black.withValues(alpha: 0.8),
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

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Subtle blurred backdrop
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: Container(color: AppTheme.black.withValues(alpha: 0.85)),
            ),
          ),

          // Content
          SafeArea(
            child: Stack(
              children: [
                Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 24.0),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                      // Heart badge
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppTheme.darkGray,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppTheme.borderGray, width: 0.8),
                        ),
                        child: const Icon(
                          Icons.favorite_rounded,
                          color: AppTheme.heartRed,
                          size: 26,
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Celebration Header
                      Text(
                        'You\'re Connected',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 26,
                          letterSpacing: -0.6,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'You and ${matchedUser.name} liked each other nearby.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          color: AppTheme.textSecondary,
                          fontWeight: FontWeight.w400,
                          fontSize: 14,
                          height: 1.45,
                        ),
                      ),

                      const SizedBox(height: 40),

                      // Interlocking Circle Avatars
                      SizedBox(
                        height: 120,
                        width: 190,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            // Left Avatar (Current User)
                            Positioned(
                              left: 0,
                              child: Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppTheme.black,
                                    width: 3,
                                  ),
                                ),
                                child: CircleAvatar(
                                  radius: 48,
                                  backgroundColor: AppTheme.darkGray,
                                  backgroundImage: getUserImageProvider(
                                    currentUserImageUrl,
                                  ),
                                ),
                              ),
                            ),

                            // Right Avatar (Matched User)
                            Positioned(
                              right: 0,
                              child: Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppTheme.black,
                                    width: 3,
                                  ),
                                ),
                                child: CircleAvatar(
                                  radius: 48,
                                  backgroundColor: AppTheme.darkGray,
                                  backgroundImage: getUserImageProvider(
                                    matchedUserImageUrl,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 44),

                      // Action Button 1: Send Message (Primary)
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton.icon(
                          style: AppButtons.primary(borderRadius: AppTheme.radiusMd),
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onSendMessage();
                          },
                          icon: const Icon(Icons.chat_bubble_rounded, size: 18),
                          label: const Text('Send a Message'),
                        ),
                      ),

                      const SizedBox(height: 10),

                      // Action Button 2: Keep Looking (Secondary)
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton(
                          style: AppButtons.secondary(borderRadius: AppTheme.radiusMd),
                          onPressed: () {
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
                  top: 8,
                  right: 12,
                  child: IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppTheme.textSecondary,
                      size: 22,
                    ),
                    tooltip: 'Dismiss',
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onKeepLooking();
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
