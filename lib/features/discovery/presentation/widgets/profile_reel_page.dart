import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../connections/data/models/interaction_model.dart';
import '../../../connections/data/models/message_request_model.dart';
import '../../../connections/data/repositories/interaction_repository.dart';
import '../../../connections/presentation/widgets/connection_intro_sheet.dart';
import '../../../safety/presentation/widgets/user_moderation_dialogs.dart';
import '../../data/models/nearby_user.dart';
import 'profile_detail_sheet.dart';
import 'profile_panels.dart';

/// One nearby person's profile as a horizontal deck of panels.
///
/// Layout (deliberately unlike a social-media reel):
/// • Fixed header on top name, age, distance/likes pills, panel segments.
/// • Below it, panels swipe sideways: Photo → Posts.
///   Only panels for content the person actually has are built.
/// • Vertical paging between people lives in the parent ([RadarScreen]).
/// • Like / Text / More live in a fixed bottom bar.
class ProfileReelPage extends ConsumerStatefulWidget {
  final NearbyUser nearbyUser;

  /// Space reserved at the top for the parent screen's floating header
  /// (only the deck header below it needs to clear it).
  final double topOffset;

  const ProfileReelPage({
    super.key,
    required this.nearbyUser,
    this.topOffset = 0,
  });

  @override
  ConsumerState<ProfileReelPage> createState() => _ProfileReelPageState();
}

class _ProfileReelPageState extends ConsumerState<ProfileReelPage>
    with SingleTickerProviderStateMixin {
  late final PageController _horizontalPageController;
  late final AnimationController _heartAnimController;
  late final Animation<double> _heartScaleAnimation;
  late final Animation<double> _heartOpacityAnimation;
  late final Animation<double> _heartFloatAnimation;
  bool _showHeartBurst = false;
  TapUpDetails? _lastTapDetails;
  int _currentSlideIndex = 0;
  bool _isLiking = false;
  bool? _optimisticLike;

  UserModel get _user => widget.nearbyUser.user;

  /// Horizontal panels for this person (photo hero always first).
  late List<ProfilePanelData> _panels;

  @override
  void initState() {
    super.initState();
    _panels = buildProfilePanels(widget.nearbyUser.user);
    _horizontalPageController = PageController();
    _heartAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    );
    _heartScaleAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 0.0,
          end: 1.35,
        ).chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 9,
      ),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.35,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeInQuad)),
        weight: 6,
      ),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.0,
          end: 1.16,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 8,
      ),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.16,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 8,
      ),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.0,
          end: 1.12,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 8,
      ),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.12,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 8,
      ),
      TweenSequenceItem(tween: ConstantTween<double>(1.0), weight: 31),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.0,
          end: 1.10,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 22,
      ),
    ]).animate(_heartAnimController);

    _heartOpacityAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 0.0,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 6,
      ),
      TweenSequenceItem(tween: ConstantTween<double>(1.0), weight: 72),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.0,
          end: 0.0,
        ).chain(CurveTween(curve: Curves.easeInQuad)),
        weight: 22,
      ),
    ]).animate(_heartAnimController);

    _heartFloatAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: ConstantTween<double>(0.0), weight: 78),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 0.0,
          end: -48.0,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 22,
      ),
    ]).animate(_heartAnimController);

    _heartAnimController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        if (mounted) {
          setState(() => _showHeartBurst = false);
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant ProfileReelPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final prev = oldWidget.nearbyUser.user;
    final next = widget.nearbyUser.user;
    final changed = prev.uid != next.uid ||
        prev.profilePicture != next.profilePicture ||
        prev.bio != next.bio ||
        prev.posts.length != next.posts.length ||
        !List<String>.from(prev.posts).every(
          (p) => next.posts.contains(p),
        );
    if (!changed) return;
    _panels = buildProfilePanels(next);
    if (_currentSlideIndex >= _panels.length) {
      _currentSlideIndex = _panels.length - 1;
      if (_horizontalPageController.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _horizontalPageController.hasClients) {
            _horizontalPageController.jumpToPage(_currentSlideIndex);
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _horizontalPageController.dispose();
    _heartAnimController.dispose();
    super.dispose();
  }

  void _triggerHeartBurst() {
    if (!mounted) return;
    setState(() => _showHeartBurst = true);
    _heartAnimController.forward(from: 0.0);
    HapticFeedback.mediumImpact();
  }

  void _triggerDoubleTapLike(
    String currentUserId,
    UserModel user,
    bool hasLiked,
  ) {
    _triggerHeartBurst();
    if (!hasLiked) {
      _handleLikeToggle(currentUserId, user, false, isFromDoubleTap: true);
    }
  }

  void _animateToPanel(int index) {
    if (_horizontalPageController.hasClients) {
      _horizontalPageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final panels = _panels;
    final user = _user;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';

    final sentLikesAsync = ref.watch(
      sentLikesStreamProvider(currentUserId: currentUserId),
    );
    final streamHasLiked =
        sentLikesAsync.valueOrNull?.any(
          (like) => like.receiverId == user.uid,
        ) ??
        false;
    final hasLiked = _optimisticLike ?? streamHasLiked;

    if (_optimisticLike != null && streamHasLiked == _optimisticLike) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _optimisticLike != null) {
          setState(() => _optimisticLike = null);
        }
      });
    }

    final isOwnProfile = currentUserId.isNotEmpty && user.uid == currentUserId;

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
      FScaffold(
        scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
        childPad: false,
        child: Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            if (!(ModalRoute.of(context)?.isCurrent ?? false)) {
              return KeyEventResult.ignored;
            }
            if (event is KeyDownEvent) {
              final focusScope = FocusManager.instance.primaryFocus;
              final isEditingText = focusScope?.context?.widget is EditableText;
              if (!isEditingText) {
                if (!isOwnProfile &&
                    event.logicalKey == LogicalKeyboardKey.keyL) {
                  _handleLikeToggle(currentUserId, user, hasLiked);
                  return KeyEventResult.handled;
                } else if (!isOwnProfile &&
                    event.logicalKey == LogicalKeyboardKey.keyC) {
                  _handleTextTap(
                    context,
                    currentUserId: currentUserId,
                    user: user,
                    matchedId: matchedRecord?.id,
                    pendingRequest: pendingRequest,
                  );
                  return KeyEventResult.handled;
                } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                  if (_currentSlideIndex > 0) {
                    _horizontalPageController.previousPage(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOutCubic,
                    );
                    return KeyEventResult.handled;
                  }
                } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                  if (_currentSlideIndex < panels.length - 1) {
                    _horizontalPageController.nextPage(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOutCubic,
                    );
                    return KeyEventResult.handled;
                  }
                }
              }
            }
            return KeyEventResult.ignored;
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              // ── Deck: header on top, panels below, actions pinned ──
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: widget.topOffset),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: ProfileDeckHeader(
                      user: user,
                      distanceInMeters: widget.nearbyUser.distanceInMeters,
                      panels: panels,
                      currentIndex: _currentSlideIndex,
                      onNameTap: () => _openProfileDetail(context, user),
                      onPanelTap: _animateToPanel,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        PageView.builder(
                          controller: _horizontalPageController,
                          physics: const ClampingScrollPhysics(),
                          itemCount: panels.length,
                          onPageChanged: (idx) {
                            HapticFeedback.selectionClick();
                            setState(() => _currentSlideIndex = idx);
                          },
                          itemBuilder: (context, index) {
                            return _buildPanel(
                              context,
                              index,
                              currentUserId: currentUserId,
                              user: user,
                              hasLiked: hasLiked,
                              isOwnProfile: isOwnProfile,
                            );
                          },
                        ),
                        // Desktop-only minimal horizontal arrows.
                        if (panels.length > 1 &&
                            AppTheme.isDesktopLayout(context)) ...[
                          if (_currentSlideIndex > 0)
                            Positioned(
                              left: 12,
                              top: 0,
                              bottom: 0,
                              child: Center(
                                child: AroundUHorizontalScrollButton(
                                  isPrevious: true,
                                  tooltip: 'Previous Photo',
                                  onPress: () =>
                                      _horizontalPageController.previousPage(
                                        duration: const Duration(
                                          milliseconds: 250,
                                        ),
                                        curve: Curves.easeOutCubic,
                                      ),
                                ),
                              ),
                            ),
                          if (_currentSlideIndex < panels.length - 1)
                            Positioned(
                              right: 12,
                              top: 0,
                              bottom: 0,
                              child: Center(
                                child: AroundUHorizontalScrollButton(
                                  isPrevious: false,
                                  tooltip: 'Next Photo',
                                  onPress: () =>
                                      _horizontalPageController.nextPage(
                                        duration: const Duration(
                                          milliseconds: 250,
                                        ),
                                        curve: Curves.easeOutCubic,
                                      ),
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  _buildBottomBar(
                    context,
                    currentUserId: currentUserId,
                    user: user,
                    hasLiked: hasLiked,
                    matchedId: matchedRecord?.id,
                    pendingRequest: pendingRequest,
                    isOwnProfile: isOwnProfile,
                    bottomPadding: bottomPadding,
                  ),
                ],
              ),

              // ── Heart burst overlay (double-tap & Like) ──
              if (_showHeartBurst)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Center(
                      child: AnimatedBuilder(
                        animation: _heartAnimController,
                        builder: (context, child) {
                          final scale = _heartScaleAnimation.value;
                          final opacity = _heartOpacityAnimation.value.clamp(
                            0.0,
                            1.0,
                          );
                          final floatY = _heartFloatAnimation.value;
                          return Opacity(
                            opacity: opacity,
                            child: Transform.translate(
                              offset: Offset(0, floatY),
                              child: Transform.scale(
                                scale: scale,
                                child: child,
                              ),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.all(26),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.heartRed.withValues(
                                  alpha: 0.60,
                                ),
                                blurRadius: 55,
                                spreadRadius: 14,
                              ),
                              BoxShadow(
                                color: AppTheme.white.withValues(alpha: 0.25),
                                blurRadius: 25,
                                spreadRadius: 3,
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.favorite_rounded,
                            color: AppTheme.heartRed,
                            size: 108,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPanel(
    BuildContext context,
    int index, {
    required String currentUserId,
    required UserModel user,
    required bool hasLiked,
    required bool isOwnProfile,
  }) {
    final panel = _panels[index];
    final isActive = index == _currentSlideIndex;

    Widget child;
    switch (panel.kind) {
      case ProfilePanelKind.photo:
        child = _photoPanelWithTapZones(
          context,
          currentUserId: currentUserId,
          user: user,
          hasLiked: hasLiked,
          isOwnProfile: isOwnProfile,
          child: ProfilePhotoPanel(
            imageUrl: panel.imageUrl ?? user.profilePicture,
            tagline: null,
          ),
        );
      case ProfilePanelKind.post:
        child = _photoPanelWithTapZones(
          context,
          currentUserId: currentUserId,
          user: user,
          hasLiked: hasLiked,
          isOwnProfile: isOwnProfile,
          child: ProfilePhotoPanel(imageUrl: panel.imageUrl ?? ''),
        );
      case ProfilePanelKind.about:
        child = ProfileAboutPanel(user: user, isActive: isActive);
    }

    // Every panel (photo, about, posts) sits in the same
    // fixed aspect-ratio frame, centred horizontally in the deck area
    // with slim side insets so the panel fills the width. Panel size and
    // position therefore never change while horizontally scrolling, and
    // the header/bottom action bar around it stay perfectly still.
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Center(
        child: AspectRatio(
          aspectRatio: kProfileMediaAspectRatio,
          child: ProfilePanelTransform(
            controller: _horizontalPageController,
            index: index,
            child: child,
          ),
        ),
      ),
    );
  }

  /// Photo panels: tap left/right thirds to page, tap the centre to view
  /// the photo full-screen in its original aspect ratio, double-tap to like.
  Widget _photoPanelWithTapZones(
    BuildContext context, {
    required String currentUserId,
    required UserModel user,
    required bool hasLiked,
    required bool isOwnProfile,
    required Widget child,
  }) {
    // LayoutBuilder gives the tap zones the exact frame width (the fixed
    // aspect-ratio card) without reaching for render objects.
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.of(context).size.width;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => _lastTapDetails = details,
          onTap: () {
            final details = _lastTapDetails;
            if (details == null || _panels.length <= 1) return;
            final dx = details.localPosition.dx;
            if (dx < cardWidth * 0.35) {
              if (_currentSlideIndex > 0) {
                _horizontalPageController.previousPage(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                );
              }
            } else if (dx > cardWidth * 0.65) {
              if (_currentSlideIndex < _panels.length - 1) {
                _horizontalPageController.nextPage(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                );
              }
            } else {
              // Centre tap: view this photo full-screen in its original
              // aspect ratio (the fixed-ratio frame in the deck only crops
              // it consistently; nothing is distorted there either).
              _openFullScreenPhotos(context, user);
            }
          },
          onDoubleTap: isOwnProfile
              ? null
              : () => _triggerDoubleTapLike(currentUserId, user, hasLiked),
          child: child,
        );
      },
    );
  }

  /// Opens the full-screen viewer (original aspect ratio, zoomable) on
  /// the photo shown by the current panel.
  void _openFullScreenPhotos(BuildContext context, UserModel user) {
    final photos = <String>[
      if (user.profilePicture.isNotEmpty) user.profilePicture,
      ...user.posts,
    ];
    if (photos.isEmpty) return;
    var photoCount = 0;
    for (var i = 0; i <= _currentSlideIndex && i < _panels.length; i++) {
      final kind = _panels[i].kind;
      if (kind == ProfilePanelKind.photo || kind == ProfilePanelKind.post) {
        photoCount++;
      }
    }
    final initialIndex = (photoCount - 1).clamp(0, photos.length - 1);
    showFullScreenPhotoViewer(context, photos, initialIndex: initialIndex);
  }

  void _openProfileDetail(BuildContext context, UserModel user) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ProfileDetailSheet(
        userModel: user,
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Bottom action bar (Like / Text / More)
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildBottomBar(
    BuildContext context, {
    required String currentUserId,
    required UserModel user,
    required bool hasLiked,
    required String? matchedId,
    required MessageRequestModel? pendingRequest,
    required bool isOwnProfile,
    required double bottomPadding,
  }) {
    if (isOwnProfile) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPadding + 14),
        child: Center(
          child: Text(
            'This is your profile',
            style: AppTheme.sora(
              color: AppTheme.textTertiaryColor(context),
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      );
    }

    final isMatched = matchedId != null && matchedId.isNotEmpty;
    return Container(
      padding: EdgeInsets.fromLTRB(24, 10, 24, bottomPadding + 12),
      decoration: BoxDecoration(
        color: AppTheme.scaffoldBackgroundColor(context),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildActionButton(
              context: context,
              icon: hasLiked
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              iconColor: hasLiked ? AppTheme.heartRed : AppTheme.textPrimaryColor(context),
              label: hasLiked ? 'Liked' : 'Like',
              tooltip: hasLiked ? 'Unlike (L)' : 'Like profile (L)',
              isLoading: _isLiking,
              onTap: () => _handleLikeToggle(currentUserId, user, hasLiked),
            ),
          ),
          Expanded(
            child: _buildActionButton(
              context: context,
              icon: isMatched
                  ? Icons.chat_bubble_rounded
                  : (pendingRequest != null
                        ? (pendingRequest.senderId == currentUserId
                              ? Icons.mark_chat_read_rounded
                              : Icons.mark_chat_unread_rounded)
                        : Icons.chat_bubble_outline_rounded),
              iconColor: isMatched
                  ? AppTheme.textPrimaryColor(context)
                  : (pendingRequest != null
                        ? (pendingRequest.senderId == currentUserId
                              ? AppTheme.textSecondaryColor(context)
                              : AppTheme.infoBlue)
                        : AppTheme.textPrimaryColor(context)),
              label: isMatched
                  ? 'Chat'
                  : (pendingRequest != null
                        ? (pendingRequest.senderId == currentUserId
                              ? 'Sent'
                              : 'Respond')
                        : 'Text'),
              tooltip: isMatched
                  ? 'Open chat (C)'
                  : (pendingRequest != null
                        ? 'View request (C)'
                        : 'Send chat request (C)'),
              onTap: () => _handleTextTap(
                context,
                currentUserId: currentUserId,
                user: user,
                matchedId: matchedId,
                pendingRequest: pendingRequest,
              ),
            ),
          ),
          Expanded(
            child: _buildActionButton(
              context: context,
              icon: Icons.more_horiz_rounded,
              iconColor: AppTheme.textSecondaryColor(context),
              label: 'More',
              tooltip: 'Safety & profile options',
              onTap: () => _showMoreSheet(context, currentUserId, user),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required String label,
    required VoidCallback onTap,
    String? tooltip,
    bool isLoading = false,
  }) {
    return Tooltip(
      message: tooltip ?? label,
      waitDuration: const Duration(milliseconds: 500),
      child: AroundUPressScale(
        enableHaptics: true,
        pressedScale: 0.9,
        onTap: isLoading ? null : onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.componentSurfaceColor(context),
                border: Border.all(color: AppTheme.borderColor(context), width: 0.9),
              ),
              child: Center(
                child: isLoading
                    ? const FCircularProgress(size: .sm)
                    : Icon(icon, color: iconColor, size: 22),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: AppTheme.sora(
                color: AppTheme.textPrimaryColor(context),
                fontSize: 11,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Action handlers (unchanged behaviour)
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _handleLikeToggle(
    String currentUserId,
    UserModel user,
    bool hasLiked, {
    bool isFromDoubleTap = false,
  }) async {
    if (currentUserId.isEmpty || _isLiking) return;

    final targetLiked = !hasLiked;
    setState(() {
      _optimisticLike = targetLiked;
      _isLiking = true;
    });
    HapticFeedback.mediumImpact();

    if (targetLiked && !isFromDoubleTap) {
      _triggerHeartBurst();
    }

    try {
      final repo = ref.read(interactionRepositoryProvider);
      if (hasLiked) {
        await repo.unlikeUser(
          currentUserId: currentUserId,
          targetUserId: user.uid,
        );
        if (mounted) {
          AppFeedback.showInfo(context, 'Unliked ${user.name}.');
        }
      } else {
        final mutual = await repo.sendLike(
          currentUserId: currentUserId,
          targetUserId: user.uid,
        );
        if (mounted) {
          if (mutual) {
            AppFeedback.showLike(context, 'You and ${user.name} matched!');
          } else {
            AppFeedback.showLike(context, 'Liked ${user.name}!');
          }
        }
      }
    } catch (e, st) {
      appLog('[ProfileReelPage] Error liking user: $e\n$st');
      if (mounted) {
        setState(() => _optimisticLike = null);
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
  }

  void _handleTextTap(
    BuildContext context, {
    required String currentUserId,
    required UserModel user,
    required String? matchedId,
    required MessageRequestModel? pendingRequest,
  }) {
    HapticFeedback.selectionClick();

    if (matchedId != null && matchedId.isNotEmpty) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatScreen(matchId: matchedId, targetUser: user),
        ),
      );
    } else if (pendingRequest != null) {
      if (pendingRequest.senderId == currentUserId) {
        AppFeedback.showInfo(context, 'Request sent to ${user.name}.');
      } else {
        _showIncomingRequestSheet(context, currentUserId, user, pendingRequest);
      }
    } else {
      _showConnectSheet(context, currentUserId, user);
    }
  }

  void _showIncomingRequestSheet(
    BuildContext context,
    String currentUserId,
    UserModel user,
    MessageRequestModel request,
  ) {
    showIncomingConnectionRequestSheet(
      context,
      ref,
      senderUser: user,
      request: request,
    );
  }

  void _showConnectSheet(
    BuildContext context,
    String currentUserId,
    UserModel user,
  ) {
    showConnectionIntroSheet(
      context,
      ref,
      currentUserId: currentUserId,
      targetUser: user,
    );
  }

  void _showMoreSheet(
    BuildContext context,
    String currentUserId,
    UserModel user,
  ) {
    showAroundUModalSheet<void>(
      context: context,
      maxWidth: 440,
      builder: (sheetContext) {
        final isNarrow = MediaQuery.sizeOf(sheetContext).width < 720;
        return Material(
          color: AppTheme.bottomSheetBackgroundColor(sheetContext),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isNarrow) AppDecorations.dragHandle(sheetContext),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Tooltip(
                      message: 'Close',
                      child: FButton.icon(
                        variant: .ghost,
                        size: .sm,
                        onPress: () => Navigator.pop(sheetContext),
                        child: Icon(
                          FLucideIcons.x,
                          color: AppTheme.textSecondaryColor(sheetContext),
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                  FTileGroup(
                    children: [
                      FTile(
                        variant: .destructive,
                        prefix: const Icon(FLucideIcons.ban, size: 18),
                        title: Text(
                          'Block ${user.name}',
                          style: AppTheme.sora(
                            color: AppTheme.errorRed,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'They will not see your profile or interact with you.',
                          style: AppTheme.sora(
                            color: AppTheme.textSecondaryColor(sheetContext),
                            fontSize: 12,
                          ),
                        ),
                        onPress: () async {
                          Navigator.pop(sheetContext);
                          await _blockUser(context, currentUserId, user);
                        },
                      ),
                      FTile(
                        prefix: Icon(
                          FLucideIcons.flag,
                          size: 18,
                          color: AppTheme.textSecondaryColor(sheetContext),
                        ),
                        title: Text(
                          'Report ${user.name}',
                          style: AppTheme.sora(
                            color: AppTheme.textPrimaryColor(sheetContext),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'Report inappropriate profile, behavior, or spam.',
                          style: AppTheme.sora(
                            color: AppTheme.textSecondaryColor(sheetContext),
                            fontSize: 12,
                          ),
                        ),
                        onPress: () {
                          Navigator.pop(sheetContext);
                          _reportUser(context, user);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _blockUser(
    BuildContext context,
    String currentUserId,
    UserModel user,
  ) async {
    await confirmAndBlockUser(
      context,
      ref,
      currentUserId: currentUserId,
      targetUserId: user.uid,
      targetName: user.name,
      content: 'They won\'t be able to see your profile or message you.',
    );
  }

  void _reportUser(BuildContext context, UserModel user) {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    showReportUserDialog(
      context,
      ref,
      currentUserId: currentUserId,
      targetUserId: user.uid,
      targetName: user.name,
      reportSource: 'reel report',
    );
  }
}


