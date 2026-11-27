import 'dart:ui' show ImageFilter;
import '../../../../core/config/supabase_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../connections/data/models/interaction_model.dart';
import '../../../connections/data/models/message_request_model.dart';
import '../../../connections/data/repositories/interaction_repository.dart';
import '../../../safety/data/repositories/block_service.dart';
import '../../data/models/nearby_user.dart';
import 'profile_detail_sheet.dart';

/// Full-screen profile reel page.
///
/// • Vertical scroll (in parent) switches between different nearby users.
/// • Horizontal swipe switches between the user's primary profile photo and their posts.
/// • Right-side action column provides Reels-style Like, Text/Chat, and More options.
class ProfileReelPage extends ConsumerStatefulWidget {
  final NearbyUser nearbyUser;

  const ProfileReelPage({
    super.key,
    required this.nearbyUser,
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
  bool _isBioExpanded = false;

  UserModel get _user => widget.nearbyUser.user;

  List<String> get _slides {
    // Slide 0 is always the profile picture slot ('' renders default_avatar.png),
    // so removing a PFP never promotes a post into the profile picture position.
    final pfp = _user.profilePicture.trim();
    final list = <String>[pfp];
    for (final post in _user.posts) {
      final clean = post.trim();
      if (clean.isNotEmpty && clean != pfp && !list.contains(clean)) {
        list.add(clean);
      }
    }
    return list;
  }

  @override
  void initState() {
    super.initState();
    _horizontalPageController = PageController();
    _heartAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    );
    _heartScaleAnimation = TweenSequence<double>([
      // 0 - 288ms (9%): Snappy entrance with bounce overshoot
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.0, end: 1.35)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 9,
      ),
      // 288 - 480ms (6%): Settle to rest size
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.35, end: 1.0)
            .chain(CurveTween(curve: Curves.easeInQuad)),
        weight: 6,
      ),
      // 480 - 992ms (16%): First heartbeat pulse
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 1.16)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 8,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.16, end: 1.0)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 8,
      ),
      // 992 - 1504ms (16%): Second gentle heartbeat pulse
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 1.12)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 8,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.12, end: 1.0)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 8,
      ),
      // 1504 - 2496ms (31%): Sustained center hold before float-out
      TweenSequenceItem(
        tween: ConstantTween<double>(1.0),
        weight: 31,
      ),
      // 2496 - 3200ms (22%): Gentle float scale
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 1.10)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 22,
      ),
    ]).animate(_heartAnimController);

    _heartOpacityAnimation = TweenSequence<double>([
      // 0 - 192ms (6%): Quick fade in
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.0, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 6,
      ),
      // 192 - 2496ms (72%): Sustained full visibility hold (~2.3s)
      TweenSequenceItem(
        tween: ConstantTween<double>(1.0),
        weight: 72,
      ),
      // 2496 - 3200ms (22%): Smooth fade out
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeInQuad)),
        weight: 22,
      ),
    ]).animate(_heartAnimController);

    _heartFloatAnimation = TweenSequence<double>([
      // 0 - 2496ms (78%): Centered
      TweenSequenceItem(
        tween: ConstantTween<double>(0.0),
        weight: 78,
      ),
      // 2496 - 3200ms (22%): Floats upward smoothly as it fades out
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.0, end: -48.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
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

  void _triggerDoubleTapLike(String currentUserId, UserModel user, bool hasLiked) {
    _triggerHeartBurst();
    if (!hasLiked) {
      _handleLikeToggle(currentUserId, user, false, isFromDoubleTap: true);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Build
  // ─────────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final slides = _slides;
    final user = _user;
    final topPadding = MediaQuery.of(context).padding.top;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';

    // Watch like state
    final sentLikesAsync = ref.watch(
      sentLikesStreamProvider(currentUserId: currentUserId),
    );
    final streamHasLiked =
        sentLikesAsync.valueOrNull?.any(
          (like) => like.receiverId == user.uid,
        ) ??
        false;
    final hasLiked = _optimisticLike ?? streamHasLiked;

    // Clear optimistic override once the live stream confirms the update (M-07)
    if (_optimisticLike != null && streamHasLiked == _optimisticLike) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _optimisticLike != null) {
          setState(() => _optimisticLike = null);
        }
      });
    }

    final isOwnProfile = currentUserId.isNotEmpty && user.uid == currentUserId;

    // Watch match state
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

    // Watch message request state
    final requestsAsync = ref.watch(
      connectionRequestsStreamProvider(currentUserId: currentUserId),
    );
    final pendingRequests = requestsAsync.valueOrNull ?? [];
    final pendingRequest = pendingRequests.cast<MessageRequestModel?>().firstWhere(
      (r) =>
          (r?.senderId == user.uid && r?.receiverId == currentUserId) ||
          (r?.senderId == currentUserId && r?.receiverId == user.uid),
      orElse: () => null,
    );

    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (!(ModalRoute.of(context)?.isCurrent ?? false)) {
            return KeyEventResult.ignored;
          }
          if (event is KeyDownEvent) {
            final focusScope = FocusManager.instance.primaryFocus;
            final isEditingText = focusScope?.context?.widget is EditableText;
            if (!isEditingText) {
              if (!isOwnProfile && event.logicalKey == LogicalKeyboardKey.keyL) {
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
                if (_currentSlideIndex > 0 &&
                    _horizontalPageController.hasClients) {
                  _horizontalPageController.previousPage(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                  );
                  return KeyEventResult.handled;
                }
              } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                if (_currentSlideIndex < slides.length - 1 &&
                    _horizontalPageController.hasClients) {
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
          // ── 1. Horizontal slides (Profile photo -> Posts) ───────────────
          PageView.builder(
            controller: _horizontalPageController,
            physics: const ClampingScrollPhysics(),
            itemCount: slides.length,
            onPageChanged: (idx) {
              HapticFeedback.selectionClick();
              setState(() => _currentSlideIndex = idx);
            },
            itemBuilder: (context, index) {
              final slide = slides[index];
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) => _lastTapDetails = details,
                onTap: () {
                  final details = _lastTapDetails;
                  if (details == null || slides.length <= 1) return;
                  final box = context.findRenderObject() as RenderBox?;
                  final cardWidth = box?.size.width ?? MediaQuery.of(context).size.width;
                  final dx = details.localPosition.dx;
                  if (dx < cardWidth * 0.35) {
                    if (_currentSlideIndex > 0 &&
                        _horizontalPageController.hasClients) {
                      _horizontalPageController.previousPage(
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOutCubic,
                      );
                    }
                  } else if (dx > cardWidth * 0.65) {
                    if (_currentSlideIndex < slides.length - 1 &&
                        _horizontalPageController.hasClients) {
                      _horizontalPageController.nextPage(
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOutCubic,
                      );
                    }
                  }
                },
                onDoubleTap: isOwnProfile
                    ? null
                    : () => _triggerDoubleTapLike(currentUserId, user, hasLiked),
                child: SizedBox.expand(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Ambient blurred background to fill letterboxing seamlessly
                      // Decodes a tiny thumbnail and isolates blur in a RepaintBoundary.
                      if (slide.trim().isNotEmpty)
                        Positioned.fill(
                          child: RepaintBoundary(
                            child: ClipRect(
                              child: ImageFiltered(
                                imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                                child: Transform.scale(
                                  scale: 1.15,
                                  child: Opacity(
                                    opacity: 0.38,
                                    child: getUserImageWidget(
                                      slide,
                                      fit: BoxFit.cover,
                                      width: double.infinity,
                                      height: double.infinity,
                                      memCacheWidth: 96,
                                      memCacheHeight: 96,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      // Main foreground photo
                      Container(
                        alignment: Alignment.center,
                        child: getUserImageWidget(
                          slide,
                          fit: BoxFit.contain,
                          width: double.infinity,
                          height: double.infinity,
                          memCacheWidth: (MediaQuery.sizeOf(context).width *
                                  MediaQuery.devicePixelRatioOf(context))
                              .round()
                              .clamp(400, 1080),
                          errorWidget: Container(
                            color: Colors.black,
                            child: const Center(
                              child: Icon(
                                Icons.person_rounded,
                                size: 72,
                                color: AppTheme.subtleGray,
                              ),
                            ),
                          ),
                          placeholder: Container(
                            color: Colors.black,
                            child: const Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // ── 2. Top scrim gradient ──────────────────────────────────────
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topPadding + 80,
            child: const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x99000000),
                      Color(0x44000000),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ── 3. Bottom scrim gradient ───────────────────────────────────
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 360,
            child: const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    stops: [0.0, 0.4, 0.75, 1.0],
                    colors: [
                      Color(0xDD000000),
                      Color(0x88000000),
                      Color(0x33000000),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ── 4. Story-style top slide indicators ────────────────────────
          if (slides.length > 1)
            Positioned(
              top: topPadding + 10,
              left: 16,
              right: 16,
              child: IgnorePointer(
                child: Row(
                  children: List.generate(slides.length, (i) {
                    final isActive = i == _currentSlideIndex;
                    return Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        height: 3,
                        decoration: BoxDecoration(
                          color: isActive
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),

          // ── 4b. Symmetrical Photo Slide Arrows (Left & Right) ─────────────
          if (slides.length > 1 &&
              (MediaQuery.sizeOf(context).width >= 600 || kIsWeb)) ...[
            if (_currentSlideIndex > 0)
              Positioned(
                left: 12,
                top: 0,
                bottom: 0,
                child: Center(
                  child: Tooltip(
                    message: 'Previous Photo',
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black.withValues(alpha: 0.55),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.2),
                          width: 0.8,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black45,
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            if (_horizontalPageController.hasClients) {
                              _horizontalPageController.previousPage(
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeOutCubic,
                              );
                            }
                          },
                          child: const Center(
                            child: Icon(
                              Icons.chevron_left_rounded,
                              size: 22,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_currentSlideIndex < slides.length - 1)
              Positioned(
                right: 12, // Perfectly symmetrical with left: 12
                top: 0,
                bottom: 0,
                child: Center(
                  child: Tooltip(
                    message: 'Next Photo',
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black.withValues(alpha: 0.55),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.2),
                          width: 0.8,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black45,
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            if (_horizontalPageController.hasClients) {
                              _horizontalPageController.nextPage(
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeOutCubic,
                              );
                            }
                          },
                          child: const Center(
                            child: Icon(
                              Icons.chevron_right_rounded,
                              size: 22,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],

          // ── 5. Bottom Info Overlay (Name, distance, bio) ───────────────
          Positioned(
            left: 16,
            right: 80, // Leave room for right-side action buttons
            bottom: bottomPadding + 20,
            child: _buildProfileInfo(context, user, slides.length),
          ),

          // ── 6. Right-side action column (Like, Text/Chat, More) ─────────
          if (!isOwnProfile)
            Positioned(
              right: 14,
              bottom: bottomPadding + 22,
              child: _buildActionColumn(
                context,
                currentUserId: currentUserId,
                user: user,
                hasLiked: hasLiked,
                matchedId: matchedRecord?.id,
                pendingRequest: pendingRequest,
              ),
            ),

          // ── 7. Heart Burst Animation Overlay (Double-Tap & Like Action) ──
          if (_showHeartBurst)
            Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: AnimatedBuilder(
                    animation: _heartAnimController,
                    builder: (context, child) {
                      final scale = _heartScaleAnimation.value;
                      final opacity = _heartOpacityAnimation.value.clamp(0.0, 1.0);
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
                            color: AppTheme.heartRed.withValues(alpha: 0.60),
                            blurRadius: 55,
                            spreadRadius: 14,
                          ),
                          BoxShadow(
                            color: Colors.white.withValues(alpha: 0.25),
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
  );
  }

  void _openProfileDetail(BuildContext context, UserModel user) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ProfileDetailSheet(userModel: user),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Profile info overlay
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildProfileInfo(BuildContext context, UserModel user, int totalSlides) {
    const textShadows = [
      Shadow(
        blurRadius: 10,
        color: Color(0xCC000000),
        offset: Offset(0, 1),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Name & Avatar row (Clickable to redirect to their profile page)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openProfileDetail(context, user),
          child: Row(
            children: [
              // Mini profile avatar
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.borderGray, width: 1.0),
                ),
                child: ClipOval(
                  child: getUserImageWidget(
                    user.profilePicture,
                    fit: BoxFit.cover,
                    width: 36,
                    height: 36,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        user.age != null
                            ? '${user.displayName}, ${user.age}'
                            : user.displayName,
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          shadows: textShadows,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white70,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Bio section with tap-to-expand (L-09)
        if (user.bio.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          GestureDetector(
            onTap: () => setState(() => _isBioExpanded = !_isBioExpanded),
            child: Text(
              user.bio,
              maxLines: _isBioExpanded ? 15 : 3,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                color: Colors.white.withValues(alpha: 0.95),
                fontSize: 14,
                height: 1.38,
                fontWeight: FontWeight.w400,
                shadows: textShadows,
              ),
            ),
          ),
        ],

        // Interests chips (up to 4)
        if (user.interests.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: user.interests.take(4).map((interest) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.25),
                    width: 0.6,
                  ),
                ),
                child: Text(
                  interest,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    shadows: textShadows,
                  ),
                ),
              );
            }).toList(),
          ),
        ],

        // Swipe horizontal hint for posts
        if (totalSlides > 1 && _currentSlideIndex == 0) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.swipe_left_rounded,
                size: 14,
                color: Colors.white.withValues(alpha: 0.7),
              ),
              const SizedBox(width: 5),
              Text(
                'Swipe for ${totalSlides - 1} more ${totalSlides - 1 == 1 ? 'post' : 'posts'}',
                style: GoogleFonts.inter(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  shadows: textShadows,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Right-side action column
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildActionColumn(
    BuildContext context, {
    required String currentUserId,
    required UserModel user,
    required bool hasLiked,
    required String? matchedId,
    required MessageRequestModel? pendingRequest,
  }) {
    final isMatched = matchedId != null && matchedId.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // ── 1. Like Button ──────────────────────────────────────────
        _buildActionButton(
          icon: hasLiked
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          iconColor: hasLiked ? AppTheme.heartRed : Colors.white,
          label: hasLiked ? 'Liked' : 'Like',
          tooltip: hasLiked ? 'Unlike (L)' : 'Like profile (L)',
          isLoading: _isLiking,
          onTap: () => _handleLikeToggle(currentUserId, user, hasLiked),
        ),
        const SizedBox(height: 18),

        // ── 2. Text / Chat Button ───────────────────────────────────
        _buildActionButton(
          icon: isMatched
              ? Icons.chat_bubble_rounded
              : (pendingRequest != null
                  ? (pendingRequest.senderId == currentUserId
                      ? Icons.mark_chat_read_rounded
                      : Icons.mark_chat_unread_rounded)
                  : Icons.chat_bubble_outline_rounded),
          iconColor: isMatched
              ? Colors.white
              : (pendingRequest != null
                  ? (pendingRequest.senderId == currentUserId
                      ? AppTheme.textSecondary
                      : AppTheme.infoBlue)
                  : Colors.white),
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
        const SizedBox(height: 18),

        // ── 3. More / Safety Options ────────────────────────────────
        _buildActionButton(
          icon: Icons.more_horiz_rounded,
          iconColor: AppTheme.textSecondary,
          label: 'More',
          tooltip: 'Safety & profile options',
          onTap: () => _showMoreSheet(context, currentUserId, user),
        ),
      ],
    );
  }

  Widget _buildActionButton({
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
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: isLoading ? null : onTap,
          behavior: HitTestBehavior.opaque,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.offBlack.withValues(alpha: 0.75),
                  border: Border.all(
                    color: AppTheme.borderGray,
                    width: 0.8,
                  ),
                ),
                child: Center(
                  child: isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(icon, color: iconColor, size: 22),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Action Handlers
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
            AppFeedback.showLike(
              context,
              'You and ${user.name} matched!',
            );
          } else {
            AppFeedback.showLike(context, 'Liked ${user.name}!');
          }
        }
      }
    } catch (e, st) {
      appLog('[ProfileReelPage] Error liking user: $e\n$st');
      if (mounted) {
        // B-08: Only reset optimistic state on error — on success leave it set
        // so UI stays stable until the Firestore stream confirms.
        setState(() => _optimisticLike = null);
        AppFeedback.showError(
          context,
          'Couldn\'t update like. Please try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLiking = false;
          // Do NOT reset _optimisticLike here — let the stream confirm and
          // naturally override it, preventing the flicker back to old state.
        });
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
          builder: (_) => ChatScreen(
            matchId: matchedId,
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
                                      if (context.mounted) {
                                        AppFeedback.showInfo(
                                          context,
                                          'Declined request from ${user.name}.',
                                        );
                                      }
                                    } catch (_) {
                                      if (sheetContext.mounted) {
                                        setSheetState(() => isProcessing = false);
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
                                      if (context.mounted && matchId.isNotEmpty) {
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
                                        setSheetState(() => isProcessing = false);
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
            );
          },
        );
      },
    );
  }

  void _showConnectSheet(
    BuildContext context,
    String currentUserId,
    UserModel user,
  ) {
    final textController = TextEditingController();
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
              // Wrap in SingleChildScrollView to prevent RenderFlex overflow
              // when the keyboard pushes content up.
              child: SingleChildScrollView(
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
                              width: 36,
                              height: 36,
                              fit: BoxFit.cover,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Text ${user.name}',
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: textController,
                        autofocus: true,
                        maxLines: 3,
                        maxLength: 150,
                        style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'Say something nice to break the ice...',
                          hintStyle: GoogleFonts.inter(
                            color: AppTheme.textTertiary,
                            fontSize: 14,
                          ),
                          filled: true,
                          fillColor: AppTheme.darkGray,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: const BorderSide(
                              color: AppTheme.borderGray,
                              width: 0.8,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: const BorderSide(
                              color: Colors.white,
                              width: 1.2,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: isSending
                            ? null
                            : () async {
                                final message = textController.text.trim();
                                if (message.isEmpty) return;

                                setModalState(() => isSending = true);
                                try {
                                  final repo = ref.read(
                                    interactionRepositoryProvider,
                                  );
                                  await repo.sendConnectionRequest(
                                    currentUserId: currentUserId,
                                    targetUserId: user.uid,
                                    introMessage: message,
                                  );
                                  if (builderContext.mounted) {
                                    Navigator.pop(builderContext);
                                  }
                                  if (context.mounted) {
                                    AppFeedback.showSuccess(
                                      context,
                                      'Chat request sent to ${user.name}!',
                                    );
                                  }
                                } catch (e, st) {
                                  appLog('[ProfileReelPage] sendConnectionRequest error: $e\n$st');
                                  // B-13: Guard mounted check before setModalState to avoid "setState after dispose"
                                  if (builderContext.mounted) {
                                    setModalState(() => isSending = false);
                                  }
                                  if (context.mounted) {
                                    final errorMsg = e is Exception || e is ArgumentError
                                        ? e.toString().replaceFirst('Exception: ', '').replaceFirst('ArgumentError: ', '')
                                        : 'Couldn\'t send your request. Please try again.';
                                    AppFeedback.showError(
                                      context,
                                      errorMsg,
                                    );
                                  }
                                }
                              },
                        child: isSending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.black,
                                ),
                              )
                            : Text(
                                'Send Text',
                                style: GoogleFonts.inter(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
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
      },
    ).whenComplete(() {
      // Use Future.delayed to defer disposal until after the dismiss animation
      // completes, preventing "TextEditingController used after being disposed"
      // when Flutter rebuilds the TextField during the exit transition.
      Future.delayed(const Duration(milliseconds: 300), () {
        textController.dispose();
      });
    });
  }

  void _showMoreSheet(BuildContext context, String currentUserId, UserModel user) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Container(
          decoration: AppDecorations.bottomSheet(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppDecorations.dragHandle(),
              ListTile(
                leading: const Icon(
                  Icons.block_rounded,
                  color: Colors.redAccent,
                ),
                title: Text(
                  'Block ${user.name}',
                  style: GoogleFonts.inter(
                    color: Colors.redAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'They will not see your profile or interact with you.',
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                  ),
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await _blockUser(context, currentUserId, user);
                },
              ),
              const Divider(color: AppTheme.borderGray, height: 1),
              ListTile(
                leading: const Icon(
                  Icons.flag_rounded,
                  color: Colors.white70,
                ),
                title: Text(
                  'Report ${user.name}',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Report inappropriate profile, behavior, or spam.',
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                  ),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _reportUser(context, user);
                },
              ),
            ],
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
    final confirmed = await AppDialogs.showConfirmDialog(
      context: context,
      title: 'Block ${user.name}?',
      content:
          'They will not be able to see your profile or send you messages.',
      cancelText: 'Cancel',
      confirmText: 'Block',
      isDestructive: true,
    );

    if (confirmed == true && context.mounted) {
      await ref.read(blockServiceProvider).blockUser(
            blockerId: currentUserId,
            blockedId: user.uid,
          );
      if (context.mounted) {
        AppFeedback.showInfo(context, '${user.name} has been blocked.');
      }
    }
  }

  void _reportUser(BuildContext context, UserModel user) {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    if (currentUserId.isEmpty) return;

    final reasons = [
      'Inappropriate profile content',
      'Harassment or bullying',
      'Spam or scam',
      'Fake profile / catfishing',
      'Underage user',
      'Other',
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.darkGray,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Report ${user.name}',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ),
              const Divider(color: AppTheme.borderGray, height: 1),
              ...reasons.map(
                (reason) => ListTile(
                  title: Text(
                    reason,
                    style: GoogleFonts.inter(color: Colors.white),
                  ),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    try {
                      await SupabaseConfig.client
                          .from('reports')
                          .insert({
                        'reporter_id': currentUserId,
                        'reported_user_id': user.uid,
                        'reason': reason,
                        'created_at': DateTime.now().toIso8601String(),
                      });
                      // Also block the reported user for immediate safety
                      await ref.read(blockServiceProvider).blockUser(
                            blockerId: currentUserId,
                            blockedId: user.uid,
                          );
                      if (context.mounted) {
                        AppFeedback.showInfo(
                          context,
                          '${user.name} has been reported and blocked.',
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        AppFeedback.showError(
                          context,
                          'Could not submit report. Please try again.',
                        );
                      }
                    }
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
