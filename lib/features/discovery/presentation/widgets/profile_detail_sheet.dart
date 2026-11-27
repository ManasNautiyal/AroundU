import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../data/models/nearby_user.dart';
import '../../../connections/data/repositories/interaction_repository.dart';
import '../../../connections/presentation/widgets/connection_intro_sheet.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../connections/data/models/interaction_model.dart';
import '../../../connections/data/models/message_request_model.dart';
import '../../../safety/presentation/widgets/user_moderation_dialogs.dart';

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
  bool _isLiking = false;

  void _openPhotoViewer(List<String> images, int index) {
    showFullScreenPhotoViewer(context, images, initialIndex: index);
  }

  Future<void> _blockUser() async {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    final user = widget.userModel;
    final blocked = await confirmAndBlockUser(
      context,
      ref,
      currentUserId: currentUserId,
      targetUserId: user.uid,
      targetName: user.name,
    );
    if (blocked && mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _reportUser() async {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    final user = widget.userModel;
    final reported = await showReportUserDialog(
      context,
      ref,
      currentUserId: currentUserId,
      targetUserId: user.uid,
      targetName: user.name,
      reportSource: 'profile report',
    );
    if (reported && mounted) {
      Navigator.pop(context);
    }
  }

  Widget _buildStatCard(
    String label,
    int value,
    IconData icon,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        decoration: BoxDecoration(
          color: AppTheme.darkGray,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: Border.all(color: AppTheme.borderGray, width: 0.8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: AppTheme.textSecondary, size: 18),
            const SizedBox(width: 10),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$value',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: Colors.white,
                    letterSpacing: -0.2,
                  ),
                ),
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showConnectDialog() async {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    if (currentUserId.isEmpty) return;

    final sent = await showConnectionIntroSheet(
      context,
      ref,
      currentUserId: currentUserId,
      targetUser: widget.userModel,
    );
    if (sent && mounted) {
      Navigator.pop(context);
    }
  }

  void _showIncomingRequestSheet(MessageRequestModel request) {
    final user = widget.userModel;
    bool isProcessing = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (builderContext, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(builderContext).viewInsets.bottom,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Container(
                    decoration: AppDecorations.bottomSheet(),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppDecorations.dragHandle(),
                    Row(
                      children: [
                        ClipOval(
                          child: getUserImageWidget(
                            user.profilePicture,
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.name,
                                style: GoogleFonts.inter(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'Sent you a chat request',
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
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.darkGray,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppTheme.borderGray,
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        '"${request.introMessage}"',
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontSize: 14,
                          fontStyle: FontStyle.italic,
                          height: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: AppButtons.secondary(borderRadius: 14),
                            onPressed: isProcessing
                                ? null
                                : () async {
                                    setSheetState(() => isProcessing = true);
                                    try {
                                      await ref
                                          .read(interactionRepositoryProvider)
                                          .declineConnectionRequest(request.id);
                                      if (sheetContext.mounted) {
                                        Navigator.pop(sheetContext);
                                      }
                                      if (mounted) {
                                        AppFeedback.showInfo(
                                          context,
                                          'Declined request from ${user.name}.',
                                        );
                                      }
                                    } catch (_) {
                                      if (sheetContext.mounted) {
                                        setSheetState(
                                          () => isProcessing = false,
                                        );
                                      }
                                    }
                                  },
                            child: const Text('Decline'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            style: AppButtons.primary(borderRadius: 14),
                            onPressed: isProcessing
                                ? null
                                : () async {
                                    setSheetState(() => isProcessing = true);
                                    try {
                                      final matchId = await ref
                                          .read(interactionRepositoryProvider)
                                          .acceptConnectionRequest(request);
                                      if (sheetContext.mounted) {
                                        Navigator.pop(sheetContext);
                                      }
                                      if (mounted && matchId.isNotEmpty) {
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
                                      }
                                    } catch (_) {
                                      if (sheetContext.mounted) {
                                        setSheetState(
                                          () => isProcessing = false,
                                        );
                                      }
                                    }
                                  },
                            child: isProcessing
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.black,
                                    ),
                                  )
                                : const Text('Accept & Chat'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.userModel;

    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';
    final isOwnProfile = currentUserId.isNotEmpty && user.uid == currentUserId;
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
    final matchedRecord = matches.cast<MatchModel?>().firstWhere(
      (m) =>
          m != null &&
          (m.userIds.contains(user.uid) ||
              m.user1Id == user.uid ||
              m.user2Id == user.uid),
      orElse: () => null,
    );
    final isMatched = matchedRecord != null;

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
    final allPhotos = <String>[
      if (profilePic.isNotEmpty) profilePic,
      ...posts,
    ];
    final totalPhotosCount = allPhotos.length;

    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Container(
              decoration: AppDecorations.bottomSheet(),
              child: Stack(
            children: [
              // ── Scrollable body ──
              ListView(
                controller: scrollController,
                padding: const EdgeInsets.only(bottom: 110),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        const SizedBox(width: 40),
                        Expanded(child: AppDecorations.dragHandle()),
                        IconButton(
                          icon: const Icon(
                            Icons.close_rounded,
                            color: AppTheme.textSecondary,
                            size: 20,
                          ),
                          tooltip: 'Close',
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ),

                  // Primary Photo with Gradient Overlay
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppTheme.darkGray,
                        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                        border: Border.all(color: AppTheme.borderGray, width: 0.8),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppTheme.radiusLg - 0.5),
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
                                        _openPhotoViewer(allPhotos, 0);
                                      }
                                    },
                                    child: Container(
                                      color: Colors.black,
                                      alignment: Alignment.center,
                                      child: getUserImageWidget(
                                        profilePic,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Top 3-dots popup menu for Block and Report
                            if (!isOwnProfile)
                              Positioned(
                                top: 12,
                                right: 12,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.5),
                                    shape: BoxShape.circle,
                                  ),
                                  child: PopupMenuButton<String>(
                                    icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                                    color: AppTheme.darkGray,
                                    onSelected: (val) {
                                      if (val == 'block') {
                                        _blockUser();
                                      } else if (val == 'report') {
                                        _reportUser();
                                      }
                                    },
                                    itemBuilder: (ctx) => [
                                      PopupMenuItem(
                                        value: 'report',
                                        child: Row(
                                          children: [
                                            const Icon(Icons.flag_outlined, color: Colors.white70, size: 20),
                                            const SizedBox(width: 10),
                                            Text('Report User', style: GoogleFonts.inter(color: Colors.white, fontSize: 13.5)),
                                          ],
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: 'block',
                                        child: Row(
                                          children: [
                                            const Icon(Icons.block_outlined, color: Color(0xFFFF6B6B), size: 20),
                                            const SizedBox(width: 10),
                                            Text('Block User', style: GoogleFonts.inter(color: const Color(0xFFFF6B6B), fontSize: 13.5)),
                                          ],
                                        ),
                                      ),
                                    ],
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
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text.rich(
                                          TextSpan(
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
                                                    color: Colors.white.withValues(alpha: 0.85),
                                                  ),
                                                ),
                                            ],
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (user.gender != null && user.gender!.isNotEmpty && user.gender != 'other' && user.gender != 'prefer not to say') ...[
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.person_outline_rounded,
                                          size: 14,
                                          color: Colors.white.withValues(alpha: 0.7),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          user.gender![0].toUpperCase() + user.gender!.substring(1),
                                          style: GoogleFonts.inter(
                                            fontSize: 13,
                                            color: Colors.white.withValues(alpha: 0.75),
                                          ),
                                        ),
                                      ],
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

                  // Interests Section
                  if (user.interests.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18.0),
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
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: user.interests
                            .map(
                              (interest) => Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.15),
                                  ),
                                ),
                                child: Text(
                                  interest,
                                  style: GoogleFonts.inter(
                                    color: Colors.white.withValues(alpha: 0.9),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],

                  // Stats Section
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0),
                    child: Row(
                      children: [
                        _buildStatCard(
                          'Photos',
                          totalPhotosCount,
                          Icons.photo_library_outlined,
                        ),
                        const SizedBox(width: 10),
                        _buildStatCard(
                          'Likes',
                          user.likesCount,
                          Icons.favorite_outline_rounded,
                        ),
                      ],
                    ),
                  ),

                  if (posts.isNotEmpty) ...[
                    const SizedBox(height: 28),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18.0),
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
                            border: Border.all(color: AppTheme.borderGray, width: 0.8),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(AppTheme.radiusLg - 0.5),
                            child: AspectRatio(
                              aspectRatio: 4 / 5,
                              child: Tooltip(
                                message: 'Click to view photo',
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: GestureDetector(
                                    onTap: () => _openPhotoViewer(
                                      allPhotos,
                                      profilePic.isNotEmpty ? i + 1 : i,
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

              // ── Sticky action buttons ──
              if (!isOwnProfile)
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
                          style: AppButtons.secondary(borderRadius: 16),
                          onPressed: _isLiking
                              ? null
                              : () async {
                                  setState(() => _isLiking = true);
                                  try {
                                    final repo = ref.read(
                                      interactionRepositoryProvider,
                                    );
                                    if (hasLiked) {
                                      await repo.unlikeUser(
                                        currentUserId: currentUserId,
                                        targetUserId: user.uid,
                                      );
                                      if (context.mounted) {
                                        AppFeedback.showInfo(
                                          context,
                                          'Unliked ${user.name}.',
                                        );
                                      }
                                    } else {
                                      final mutual = await repo.sendLike(
                                        currentUserId: currentUserId,
                                        targetUserId: user.uid,
                                      );
                                      if (context.mounted) {
                                        if (mutual) {
                                          AppFeedback.showLike(
                                            context,
                                            'You and ${user.name} matched!',
                                          );
                                          Navigator.of(context).pop();
                                        } else {
                                          AppFeedback.showLike(
                                            context,
                                            'Liked ${user.name}!',
                                          );
                                        }
                                      }
                                    }
                                  } catch (e, st) {
                                    appLog('[ProfileDetailSheet] Error liking user: $e\n$st');
                                    if (context.mounted) {
                                      AppFeedback.showError(
                                        context,
                                        'Couldn\'t update like. Please try again.',
                                      );
                                    }
                                  } finally {
                                    if (mounted) {
                                      setState(() => _isLiking = false);
                                    }
                                  }
                                },
                          icon: _isLiking
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Icon(
                                  hasLiked
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  color: hasLiked
                                      ? AppTheme.heartRed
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
                          style: AppButtons.primary(borderRadius: 16),
                          onPressed: () {
                            if (matchedRecord != null) {
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ChatScreen(
                                    matchId: matchedRecord.id,
                                    targetUser: user,
                                  ),
                                ),
                              );
                            } else if (pendingRequest != null) {
                              if (pendingRequest.senderId == currentUserId) {
                                AppFeedback.showInfo(
                                  context,
                                  'Chat request sent to ${user.name}. Waiting for response.',
                                );
                              } else {
                                _showIncomingRequestSheet(pendingRequest);
                              }
                            } else {
                              _showConnectDialog();
                            }
                          },
                          icon: Icon(
                            isMatched
                                ? Icons.chat_rounded
                                : (pendingRequest != null
                                    ? (pendingRequest.senderId == currentUserId
                                        ? Icons.mark_chat_read_rounded
                                        : Icons.mark_chat_unread_rounded)
                                    : Icons.send_rounded),
                            size: 20,
                          ),
                          label: Text(
                            isMatched
                                ? 'Chat'
                                : (pendingRequest != null
                                    ? (pendingRequest.senderId == currentUserId
                                        ? 'Pending'
                                        : 'Respond')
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
        ),
      ),
    );
  },
);
  }
}
