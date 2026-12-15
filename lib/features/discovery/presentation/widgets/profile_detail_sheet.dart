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
import 'profile_panels.dart';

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
  final PageController _panelController = PageController();
  int _currentPanel = 0;

  @override
  void dispose() {
    _panelController.dispose();
    super.dispose();
  }

  void _animateToPanel(int index) {
    if (_panelController.hasClients) {
      _panelController.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  String? _counterLabelFor(List<ProfilePanelData> panels, int panelIndex) {
    final total = photoPanelCount(panels);
    if (total <= 1) return null;
    var photoIndex = 0;
    for (var i = 0; i <= panelIndex; i++) {
      final kind = panels[i].kind;
      if (kind == ProfilePanelKind.photo || kind == ProfilePanelKind.post) {
        photoIndex++;
      }
    }
    return '$photoIndex of $total';
  }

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

    final profilePic = user.profilePicture;
    final posts = user.posts;
    final allPhotos = <String>[if (profilePic.isNotEmpty) profilePic, ...posts];
    final totalPhotosCount = allPhotos.length;
    final panels = buildProfilePanels(user);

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

                    // Name/age header on top (same deck as Discover),
                    // then the horizontally-paged panels below it.
                    ProfileDeckHeader(
                      user: user,
                      panels: panels,
                      currentIndex: _currentPanel,
                      onPanelTap: _animateToPanel,
                    ),

                    if (!isOwnProfile) ...[
                      const SizedBox(height: 16),
                      _buildPrimaryActionButtons(
                        context: context,
                        currentUserId: currentUserId,
                        user: user,
                        hasLiked: hasLiked,
                        matchedRecord: matchedRecord,
                        pendingRequest: pendingRequest,
                      ),
                    ],

                    const SizedBox(height: 16),

                    SizedBox(
                      height: 440,
                      child: PageView.builder(
                        controller: _panelController,
                        physics: const ClampingScrollPhysics(),
                        itemCount: panels.length,
                        onPageChanged: (idx) =>
                            setState(() => _currentPanel = idx),
                        itemBuilder: (context, index) {
                          final panel = panels[index];
                          final isActive = index == _currentPanel;
                          Widget child;
                          switch (panel.kind) {
                            case ProfilePanelKind.photo:
                              child = ProfilePhotoPanel(
                                imageUrl: panel.imageUrl ?? '',
                                chipLabel: 'Photo',
                                tagline: user.tagline.isEmpty
                                    ? null
                                    : user.tagline,
                                counterLabel: _counterLabelFor(panels, index),
                                onTap: () {
                                  final url = (panel.imageUrl ?? '').trim();
                                  if (url.isEmpty) return;
                                  final viewerIndex = allPhotos.indexOf(url);
                                  if (viewerIndex >= 0) {
                                    _openPhotoViewer(allPhotos, viewerIndex);
                                  }
                                },
                              );
                            case ProfilePanelKind.post:
                              child = ProfilePhotoPanel(
                                imageUrl: panel.imageUrl ?? '',
                                chipLabel: panel.label,
                                counterLabel: _counterLabelFor(panels, index),
                                onTap: () {
                                  final url = (panel.imageUrl ?? '').trim();
                                  if (url.isEmpty) return;
                                  final viewerIndex = allPhotos.indexOf(url);
                                  if (viewerIndex >= 0) {
                                    _openPhotoViewer(allPhotos, viewerIndex);
                                  }
                                },
                              );
                            case ProfilePanelKind.about:
                              child = ProfileAboutPanel(
                                user: user,
                                isActive: isActive,
                              );
                            case ProfilePanelKind.interests:
                              child = ProfileInterestsPanel(
                                user: user,
                                isActive: isActive,
                              );
                          }
                          return ProfilePanelTransform(
                            controller: _panelController,
                            index: index,
                            child: child,
                          );
                        },
                      ),
                    ),

                    const SizedBox(height: 20),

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

                    // Interests & posts now live in the deck panels above.

                    // (Post photos are their own deck panels.)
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
