import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/aroundu_ui.dart';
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

  Widget _buildModerationMenu(BuildContext context) {
    return FPopoverMenu.tiles(
      menuAnchor: Alignment.topRight,
      childAnchor: Alignment.bottomRight,
      menuBuilder: (menuCtx, controller, _) => [
        FTileGroup(
          children: [
            FTile(
              prefix: const Icon(
                FLucideIcons.flag,
                size: 16,
                color: Colors.white70,
              ),
              title: Text(
                'Report User',
                style: AppTheme.inter(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              onPress: () {
                controller.hide();
                _reportUser();
              },
            ),
            FTile(
              variant: .destructive,
              prefix: const Icon(
                FLucideIcons.ban,
                size: 16,
                color: AppTheme.errorRed,
              ),
              title: Text(
                'Block User',
                style: AppTheme.inter(
                  color: AppTheme.errorRed,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPress: () {
                controller.hide();
                _blockUser();
              },
            ),
          ],
        ),
      ],
      builder: (ctx, controller, _) => AroundUPressScale(
        enableHaptics: true,
        child: FButton.icon(
          variant: .ghost,
          size: .sm,
          semanticsLabel: 'User Options',
          onPress: controller.toggle,
          child: const Icon(
            FLucideIcons.ellipsisVertical,
            color: AppTheme.textSecondary,
            size: 18,
          ),
        ),
      ),
    );
  }

  Widget _buildPrimaryActionButtons({
    required BuildContext context,
    required String currentUserId,
    required UserModel user,
    required bool hasLiked,
    required MatchModel? matchedRecord,
    required MessageRequestModel? pendingRequest,
  }) {
    final isMatched = matchedRecord != null;
    final secondaryLabel = isMatched
        ? 'Chat'
        : (pendingRequest != null
              ? (pendingRequest.senderId == currentUserId
                    ? 'Pending'
                    : 'Respond')
              : 'Text');
    final secondaryIcon = isMatched
        ? FLucideIcons.messageCircle
        : (pendingRequest != null
              ? (pendingRequest.senderId == currentUserId
                    ? FLucideIcons.checkCheck
                    : FLucideIcons.mail)
              : FLucideIcons.send);

    return Row(
      children: [
        Expanded(
          child: AroundUProfilePillButton(
            label: hasLiked ? 'Liked' : 'Like',
            icon: _isLiking
                ? const FCircularProgress(size: .sm)
                : Icon(
                    hasLiked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: hasLiked ? AppTheme.heartRed : AppTheme.textPrimary,
                    size: 18,
                  ),
            onPress: _isLiking
                ? null
                : () async {
                    setState(() => _isLiking = true);
                    try {
                      final repo = ref.read(interactionRepositoryProvider);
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
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: AroundUProfilePillButton(
            isPrimary: true,
            label: secondaryLabel,
            icon: Icon(
              secondaryIcon,
              size: 16,
              color: AppTheme.black,
            ),
            onPress: () {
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
                    'Request sent to ${user.name}.',
                  );
                } else {
                  _showIncomingRequestSheet(pendingRequest);
                }
              } else {
                _showConnectDialog();
              }
            },
          ),
        ),
      ],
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
    showIncomingConnectionRequestSheet(
      context,
      ref,
      senderUser: widget.userModel,
      request: request,
      popParentBeforeChat: true,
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

    return AppTheme.ensureForuiTheme(
      context,
      DraggableScrollableSheet(
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (context, scrollController) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Container(
                decoration: AppDecorations.bottomSheet(),
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
                  children: [
                    Row(
                      children: [
                        if (!isOwnProfile)
                          _buildModerationMenu(context)
                        else
                          const SizedBox(width: 40),
                        Expanded(child: AppDecorations.dragHandle()),
                        Tooltip(
                          message: 'Close',
                          child: FButton.icon(
                            variant: .ghost,
                            size: .sm,
                            onPress: () => Navigator.pop(context),
                            child: const Icon(
                              FLucideIcons.x,
                              color: AppTheme.textSecondary,
                              size: 18,
                            ),
                          ),
                        ),
                      ],
                    ),

                    // Clean rounded hero portrait card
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
                          aspectRatio: 1.0,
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
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Name directly on canvas
                    Text.rich(
                      TextSpan(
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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

                    const SizedBox(height: 16),

                    // Inline minimalist stats row
                    Wrap(
                      spacing: 24,
                      runSpacing: 8,
                      children: [
                        AroundUProfileStat(
                          value: user.likesCount,
                          label: user.likesCount == 1 ? 'Like' : 'Likes',
                        ),
                        AroundUProfileStat(
                          value: totalPhotosCount,
                          label: totalPhotosCount == 1 ? 'Post' : 'Posts',
                        ),
                      ],
                    ),

                    if (!isOwnProfile) ...[
                      const SizedBox(height: 18),
                      _buildPrimaryActionButtons(
                        context: context,
                        currentUserId: currentUserId,
                        user: user,
                        hasLiked: hasLiked,
                        matchedRecord: matchedRecord,
                        pendingRequest: pendingRequest,
                      ),
                    ],

                    // Interests Section
                    if (user.interests.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      Text(
                        'Interests',
                        style: AppTheme.inter(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          letterSpacing: -0.2,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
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
                                    color: Colors.white.withValues(alpha: 0.92),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],

                    if (posts.isNotEmpty) ...[
                      const SizedBox(height: 26),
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
                            onTap: () => _openPhotoViewer(
                              allPhotos,
                              profilePic.isNotEmpty ? i + 1 : i,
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
      ),
    );
  }
}
