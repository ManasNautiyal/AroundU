import 'package:cloud_firestore/cloud_firestore.dart';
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
import '../../../safety/data/repositories/block_service.dart';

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
    if (currentUserId.isEmpty) return;

    final confirmed = await AppDialogs.showConfirmDialog(
      context: context,
      title: 'Block ${user.name}?',
      content:
          'They will not be able to see your profile or send you messages. You can unblock them anytime from Settings.',
      cancelText: 'Cancel',
      confirmText: 'Block',
      isDestructive: true,
    );

    if (confirmed == true && mounted) {
      await ref.read(blockServiceProvider).blockUser(
        blockerId: currentUserId,
        blockedId: user.uid,
      );
      if (mounted) {
        Navigator.pop(context);
        AppFeedback.showInfo(context, '${user.name} has been blocked.');
      }
    }
  }

  Future<void> _reportUser() async {
    final user = widget.userModel;
    String? selectedReason;
    final reasons = [
      'Inappropriate photos',
      'Harassment or hate speech',
      'Spam or scam',
      'Fake profile',
      'Other',
    ];

    final reported = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.darkGray,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          title: Text(
            'Report ${user.name}',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w700,
              color: Colors.white,
              fontSize: 18,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Please select a reason for reporting this user:',
                style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              ...reasons.map((r) => RadioListTile<String>(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeColor: Colors.white,
                    title: Text(r, style: GoogleFonts.inter(color: Colors.white, fontSize: 13)),
                    value: r,
                    // ignore: deprecated_member_use
                    groupValue: selectedReason,
                    // ignore: deprecated_member_use
                    onChanged: (val) {
                      setDialogState(() => selectedReason = val);
                    },
                  )),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(
                  color: AppTheme.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            FilledButton(
              style: AppButtons.primary(borderRadius: 14),
              onPressed: selectedReason == null
                  ? null
                  : () => Navigator.pop(dialogCtx, true),
              child: const Text('Submit Report'),
            ),
          ],
        ),
      ),
    );

    if (reported == true && selectedReason != null && mounted) {
      final currentUserId =
          ref.read(authRepositoryProvider).currentUser?.uid ?? '';
      if (currentUserId.isNotEmpty) {
        try {
          await FirebaseFirestore.instance.collection('reports').add({
            'reporterId': currentUserId,
            'reportedUserId': user.uid,
            'reportedUserName': user.name,
            'reason': selectedReason,
            'context': 'profile',
            'timestamp': FieldValue.serverTimestamp(),
          });
          // Auto-block for immediate safety
          await ref.read(blockServiceProvider).blockUser(
                blockerId: currentUserId,
                blockedId: user.uid,
              );
        } catch (_) {}
      }
      if (mounted) {
        AppFeedback.showInfo(
          context,
          'Report submitted. ${user.name} has been reported and blocked.',
        );
        Navigator.pop(context); // Close profile sheet
      }
    }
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
    );
  }

  void _showConnectDialog() {
    final textController = TextEditingController();
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    final user = widget.userModel;
    bool isSending = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (builderContext, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(builderContext).viewInsets.bottom,
              ),
              child: SingleChildScrollView(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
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
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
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
                        onPressed: isSending
                            ? null
                            : () async {
                                final message = textController.text.trim();
                                if (message.isEmpty) {
                                  AppFeedback.showError(
                                    builderContext,
                                    'Please type a message to connect.',
                                  );
                                  return;
                                }
                                setModalState(() => isSending = true);
                                try {
                                  final repo = ref.read(interactionRepositoryProvider);
                                  await repo.sendConnectionRequest(
                                    currentUserId: currentUserId,
                                    targetUserId: user.uid,
                                    introMessage: message,
                                  );
                                  if (builderContext.mounted) {
                                    Navigator.pop(builderContext);
                                  }
                                  if (mounted) {
                                    AppFeedback.showSuccess(
                                      context,
                                      'Chat request sent to ${user.name}!',
                                    );
                                    Navigator.pop(context);
                                  }
                                } catch (e, st) {
                                  debugPrint('[ProfileDetailSheet] sendConnectionRequest error: $e\n$st');
                                  if (builderContext.mounted) {
                                    setModalState(() => isSending = false);
                                    final errorMsg = e is Exception || e is ArgumentError
                                        ? e.toString().replaceFirst('Exception: ', '').replaceFirst('ArgumentError: ', '')
                                        : 'Couldn\'t send your request. Please try again.';
                                    AppFeedback.showError(
                                      builderContext,
                                      errorMsg,
                                    );
                                  }
                                }
                              },
                        child: isSending
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.black,
                                ),
                              )
                            : const Text('Send Request'),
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
      },
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 300), () {
        textController.dispose();
      });
    });
  }

  void _showIncomingRequestSheet(MessageRequestModel request) {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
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
                                      await ref
                                          .read(interactionRepositoryProvider)
                                          .acceptConnectionRequest(request);
                                      final matchId =
                                          currentUserId.compareTo(user.uid) < 0
                                              ? '${currentUserId}_${user.uid}'
                                              : '${user.uid}_$currentUserId';
                                      if (sheetContext.mounted) {
                                        Navigator.pop(sheetContext);
                                      }
                                      if (mounted) {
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
      (m) =>
          m.userIds.contains(user.uid) ||
          m.user1Id == user.uid ||
          m.user2Id == user.uid,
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
                  AppDecorations.dragHandle(),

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
                                        _openPhotoViewer([profilePic], 0);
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
                                                color: Colors.black.withValues(
                                                  alpha: 0.5,
                                                ),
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
                                      color: Colors.white.withValues(alpha: 0.9),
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
                            child: AspectRatio(
                              aspectRatio: 4 / 5,
                              child: Tooltip(
                                message: 'Click to view photo',
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: GestureDetector(
                                    onTap: () => _openPhotoViewer(posts, i),
                                    child: Container(
                                      color: Colors.black,
                                      alignment: Alignment.center,
                                      child: getUserImageWidget(
                                        posts[i],
                                        fit: BoxFit.contain,
                                      ),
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
                                    debugPrint('[ProfileDetailSheet] Error liking user: $e\n$st');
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
                          style: AppButtons.primary(borderRadius: 16),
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
