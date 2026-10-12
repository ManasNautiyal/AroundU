import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../data/models/nearby_user.dart';
import '../../../connections/data/repositories/interaction_repository.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../connections/data/models/message_request_model.dart';

// ─────────────────────────────────────────────
// Profile Detail Sheet — Hinge-inspired
// ─────────────────────────────────────────────
class ProfileDetailSheet extends ConsumerStatefulWidget {
  final UserModel userModel;

  const ProfileDetailSheet({super.key, required this.userModel});

  @override
  ConsumerState<ProfileDetailSheet> createState() => _ProfileDetailSheetState();
}

class _ProfileDetailSheetState extends ConsumerState<ProfileDetailSheet> {
  void _openPhotoViewer(List<String> images, int index) {
    showFullScreenPhotoViewer(context, images, initialIndex: index);
  }

  Widget _buildFunStatCard(
    String label,
    int value,
    IconData icon,
    Color iconColor,
  ) {
    return Expanded(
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
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showConnectDialog() {
    final textController = TextEditingController();
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    final user = widget.userModel;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(modalContext).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Container(
              decoration: AppDecorations.bottomSheet(),
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppDecorations.dragHandle(),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: const BoxDecoration(
                          color: AppTheme.darkGray,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.chat_bubble_outline_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Text ${user.name}',
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 17,
                              ),
                            ),
                            Text(
                              'Send a friendly intro!',
                              style: GoogleFonts.inter(
                                color: AppTheme.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: textController,
                    maxLines: 4,
                    minLines: 2,
                    textCapitalization: TextCapitalization.sentences,
                    style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
                    decoration: const InputDecoration(
                      labelText: 'Intro Message',
                      hintText: 'e.g. Hey! I noticed you nearby...',
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: () async {
                      final message = textController.text.trim();
                      if (message.isEmpty) {
                        ScaffoldMessenger.of(modalContext).showSnackBar(
                          const SnackBar(
                            content: Text('Please type a message to connect.'),
                          ),
                        );
                        return;
                      }
                      Navigator.pop(modalContext);
                      final repo = ref.read(interactionRepositoryProvider);
                      await repo.sendConnectionRequest(
                        currentUserId: currentUserId,
                        targetUserId: user.uid,
                        introMessage: message,
                      );
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Text request sent to ${user.name}!'),
                        ),
                      );
                      Navigator.pop(context);
                    },
                    child: const Text('Send Request'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.userModel;

    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';
    final sentLikesAsync = ref.watch(
      sentLikesStreamProvider(currentUserId: currentUserId),
    );
    final hasLiked =
        sentLikesAsync.valueOrNull?.any(
          (like) => like.receiverId == user.uid,
        ) ??
        false;

    final matchesAsync = ref.watch(
      matchesStreamProvider(currentUserId: currentUserId),
    );
    final matches = matchesAsync.valueOrNull ?? [];
    final isMatched = matches.any(
      (m) => m.user1Id == user.uid || m.user2Id == user.uid,
    );

    final requestsAsync = ref.watch(
      connectionRequestsStreamProvider(currentUserId: currentUserId),
    );
    final pendingRequests = requestsAsync.valueOrNull ?? [];
    final pendingRequest = pendingRequests
        .cast<MessageRequestModel?>()
        .firstWhere(
          (r) =>
              (r?.senderId == user.uid && r?.receiverId == currentUserId) ||
              (r?.senderId == currentUserId && r?.receiverId == user.uid),
          orElse: () => null,
        );

    final profilePic = user.profilePicture;
    final posts = user.posts;
    final totalPhotosCount = (profilePic.isNotEmpty ? 1 : 0) + posts.length;

    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return Container(
          decoration: AppDecorations.bottomSheet(),
          child: Stack(
            children: [
              // ── Scrollable body ──
              ListView(
                controller: scrollController,
                padding: const EdgeInsets.only(bottom: 110),
                children: [
                  AppDecorations.dragHandle(),

                  // Primary Photo with Gradient Overlay
                  Stack(
                    alignment: Alignment.bottomLeft,
                    children: [
                      AspectRatio(
                        aspectRatio: 4 / 5,
                        child: GestureDetector(
                          onTap: () {
                            if (profilePic.isNotEmpty) {
                              _openPhotoViewer([profilePic], 0);
                            }
                          },
                          child: getUserImageWidget(
                            profilePic,
                            fit: BoxFit.cover,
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
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  user.name,
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 32,
                                    color: Colors.white,
                                    height: 1.1,
                                    shadows: [
                                      Shadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.5,
                                        ),
                                        blurRadius: 10,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              user.bio,
                              style: GoogleFonts.inter(
                                fontSize: 15,
                                color: Colors.white.withValues(alpha: 0.9),
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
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
                        ),
                        const SizedBox(width: 12),
                        _buildFunStatCard(
                          'Likes',
                          user.likesCount,
                          Icons.favorite_rounded,
                          const Color(0xFFFF6B6B),
                        ),
                      ],
                    ),
                  ),

                  if (posts.isNotEmpty) ...[
                    const SizedBox(height: 32),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20.0),
                      child: Text(
                        'Posts',
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w700,
                          fontSize: 20,
                          color: Colors.white,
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
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: AspectRatio(
                            aspectRatio: 4 / 5,
                            child: GestureDetector(
                              onTap: () => _openPhotoViewer(posts, i),
                              child: getUserImageWidget(
                                posts[i],
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
              ),

              // ── Sticky action buttons ──
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        AppTheme.offBlack.withValues(alpha: 0.0),
                        AppTheme.offBlack.withValues(alpha: 0.9),
                        AppTheme.offBlack,
                      ],
                      stops: const [0.0, 0.35, 1.0],
                    ),
                  ),
                  child: Row(
                    children: [
                      // Like / Unlike
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final repo = ref.read(
                              interactionRepositoryProvider,
                            );
                            if (hasLiked) {
                              await repo.unlikeUser(
                                currentUserId: currentUserId,
                                targetUserId: user.uid,
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Unliked ${user.name}'),
                                  ),
                                );
                              }
                            } else {
                              final mutual = await repo.sendLike(
                                currentUserId: currentUserId,
                                targetUserId: user.uid,
                              );
                              if (context.mounted) {
                                if (mutual) {
                                  // Global listener in MainLayout will show the MatchOverlay.
                                  // We can pop the detail sheet here so the overlay displays cleanly on the main screen.
                                  Navigator.of(context).pop();
                                } else {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Liked ${user.name}! ❤️'),
                                    ),
                                  );
                                }
                              }
                            }
                          },
                          icon: Icon(
                            hasLiked
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: hasLiked
                                ? const Color(0xFFFF6B6B)
                                : Colors.white,
                            size: 20,
                          ),
                          label: Text(
                            hasLiked ? 'Liked' : 'Like',
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Connect / Chat Button
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            if (isMatched) {
                              final matchId =
                                  currentUserId.compareTo(user.uid) < 0
                                  ? '${currentUserId}_${user.uid}'
                                  : '${user.uid}_$currentUserId';
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ChatScreen(
                                    matchId: matchId,
                                    targetUser: user,
                                  ),
                                ),
                              );
                            } else if (pendingRequest != null) {
                              if (pendingRequest.senderId == currentUserId) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Text request sent to ${user.name}. Waiting for response.',
                                    ),
                                  ),
                                );
                              } else {
                                _showConnectDialog();
                              }
                            } else {
                              _showConnectDialog();
                            }
                          },
                          icon: Icon(
                            isMatched
                                ? Icons.chat_rounded
                                : (pendingRequest != null &&
                                          pendingRequest.senderId ==
                                              currentUserId
                                      ? Icons.mark_chat_read_rounded
                                      : Icons.send_rounded),
                            size: 20,
                          ),
                          label: Text(
                            isMatched
                                ? 'Chat'
                                : (pendingRequest != null &&
                                          pendingRequest.senderId ==
                                              currentUserId
                                      ? 'Pending'
                                      : 'Text'),
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
