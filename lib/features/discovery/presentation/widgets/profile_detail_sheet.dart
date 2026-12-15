import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../data/models/nearby_user.dart';
import '../../../connections/data/repositories/interaction_repository.dart';
import '../../../connections/presentation/widgets/connection_intro_sheet.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../connections/data/models/interaction_model.dart';
import '../../../connections/data/models/message_request_model.dart';
import '../../../safety/presentation/widgets/user_moderation_dialogs.dart';
import 'user_profile_view.dart';

// ─────────────────────────────────────────────
// Profile Detail Sheet
//
// Viewing someone else's profile uses the exact same layout and photo
// functions as viewing your own profile (see [UserProfileView], also used
// by the Profile tab): hero picture, name/age, bio, stats, interests,
// about extras and posts — tap any photo to view it full-screen. The only
// differences are the Like/Text actions and the Report/Block menu, which
// replace your own Edit Profile button and settings gear.
// ─────────────────────────────────────────────
class ProfileDetailSheet extends ConsumerStatefulWidget {
  final UserModel userModel;

  /// Fuzzed distance shown as a pill next to the name (same slot your own
  /// profile uses for its Undercover pill). Null when unknown.
  final String? distanceLabel;

  const ProfileDetailSheet({
    super.key,
    required this.userModel,
    this.distanceLabel,
  });

  @override
  ConsumerState<ProfileDetailSheet> createState() => _ProfileDetailSheetState();
}

class _ProfileDetailSheetState extends ConsumerState<ProfileDetailSheet> {
  bool _isLiking = false;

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
            icon: Icon(secondaryIcon, size: 16, color: AppTheme.black),
            onPress: () {
              if (matchedRecord != null) {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        ChatScreen(matchId: matchedRecord.id, targetUser: user),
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
                    const SizedBox(height: 8),
                    // Identical layout/functions to viewing your own
                    // profile; only the actions differ (Like/Text and
                    // moderation instead of Edit/Settings).
                    UserProfileView(
                      user: user,
                      likesCount: user.likesCount,
                      distanceLabel: isOwnProfile
                          ? null
                          : widget.distanceLabel,
                      primaryAction: isOwnProfile
                          ? null
                          : _buildPrimaryActionButtons(
                              context: context,
                              currentUserId: currentUserId,
                              user: user,
                              hasLiked: hasLiked,
                              matchedRecord: matchedRecord,
                              pendingRequest: pendingRequest,
                            ),
                    ),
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
