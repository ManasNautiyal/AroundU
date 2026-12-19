import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../data/models/nearby_user.dart';

/// One horizontal "screen" inside a profile deck.
///
/// A deck is built from whatever the user actually filled in:
/// Photo -> About -> each post photo.
/// Legacy users with only a bio/photos still get a sensible
/// deck (photo, aboutifbio, posts) no panel is
/// ever invented for content the user doesn't have.
enum ProfilePanelKind { photo, about, post }

/// The single aspect ratio for every profile picture/post and every deck
/// panel frame (photo, about, posts) so panels and pictures
/// keep exactly the same size while horizontally scrolling -- nothing
/// resizes or shifts (header/bottom buttons included) between panels.
/// Tapping a picture opens it full-screen in its original ratio instead
/// (see `showFullScreenPhotoViewer`, which uses [BoxFit.contain]).
const double kProfileMediaAspectRatio = 3 / 4;

class ProfilePanelData {
  final ProfilePanelKind kind;
  final String label;
  final String? imageUrl;
  final int? postIndex;

  const ProfilePanelData({
    required this.kind,
    required this.label,
    this.imageUrl,
    this.postIndex,
  });
}

List<ProfilePanelData> buildProfilePanels(UserModel user) {
  final panels = <ProfilePanelData>[
    ProfilePanelData(
      kind: ProfilePanelKind.photo,
      label: '',
      imageUrl: user.profilePicture,
    ),
  ];
  if (user.hasAboutContent) {
    panels.add(
      ProfilePanelData(
        kind: ProfilePanelKind.about,
        label: 'About',
      ),
    );
  }
  final posts = user.posts;
  for (var i = 0; i < posts.length; i++) {
    panels.add(
      ProfilePanelData(
        kind: ProfilePanelKind.post,
        label: 'Post ${i + 1}',
        imageUrl: posts[i],
        postIndex: i,
      ),
    );
  }
  return panels;
}

/// Fixed deck header: name + age on top, distance/likes pills, panel
/// segments and the current panel label. Stays put while panels swipe
/// horizontally underneath it.
class ProfileDeckHeader extends StatelessWidget {
  final UserModel user;
  final double? distanceInMeters;
  final List<ProfilePanelData> panels;
  final int currentIndex;
  final VoidCallback? onNameTap;
  final ValueChanged<int>? onPanelTap;

  const ProfileDeckHeader({
    super.key,
    required this.user,
    this.distanceInMeters,
    required this.panels,
    required this.currentIndex,
    this.onNameTap,
    this.onPanelTap,
  });

  @override
  Widget build(BuildContext context) {
    final nameAge = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: user.displayName,
            style: AppTheme.sora(
              color: AppTheme.textPrimaryColor(context),
              fontSize: 27,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
            ),
          ),
          if (user.age != null)
            TextSpan(
              text: ', ${user.age}',
              style: AppTheme.sora(
                color: AppTheme.textSecondaryColor(context),
                fontSize: 24,
                fontWeight: FontWeight.w400,
              ),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onNameTap == null)
          nameAge
        else
          AroundUPressScale(
            enableHaptics: true,
            onTap: onNameTap,
            child: Row(
              children: [
                Flexible(child: nameAge),
                const SizedBox(width: 4),
                Icon(
                  FLucideIcons.chevronRight,
                  color: AppTheme.textTertiaryColor(context),
                  size: 20,
                ),
              ],
            ),
          ),
        if (panels.length > 1) ...[
          const SizedBox(height: 12),
          Row(
            children: List.generate(panels.length, (i) {
              final isActive = i == currentIndex;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onPanelTap == null ? null : () => onPanelTap!(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    margin: EdgeInsets.only(
                      right: i < panels.length - 1 ? 5 : 0,
                    ),
                    height: isActive ? 5 : 3,
                    decoration: BoxDecoration(
                      color: isActive
                          ? AppTheme.textPrimaryColor(context)
                          : AppTheme.textPrimaryColor(context).withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

/// Staggered fade/slide entrance for panel content when its panel
/// becomes the active one the "transition" juice between screens.
class ProfilePanelEntrance extends StatefulWidget {
  final bool isActive;
  final Widget child;
  final int staggerIndex;

  const ProfilePanelEntrance({
    super.key,
    required this.isActive,
    required this.child,
    this.staggerIndex = 0,
  });

  @override
  State<ProfilePanelEntrance> createState() => _ProfilePanelEntranceState();
}

class _ProfilePanelEntranceState extends State<ProfilePanelEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _t;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    );
    _t = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    if (widget.isActive) {
      _playWithStagger();
    } else {
      _controller.value = 0;
    }
  }

  void _playWithStagger() {
    final delay = Duration(milliseconds: widget.staggerIndex * 70);
    Future<void>.delayed(delay, () {
      if (mounted && widget.isActive) {
        _controller.forward(from: 0);
      }
    });
  }

  @override
  void didUpdateWidget(ProfilePanelEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _playWithStagger();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      builder: (context, child) {
        final t = _t.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 16),
            child: Transform.scale(scale: 0.985 + 0.015 * t, child: child),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Slight scale/opacity parallax driven by the horizontal [PageController]
/// so neighbouring panels feel connected while swiping. Deliberately no
/// vertical offset: panels (and everything around them) must not move up
/// or down during horizontal scrolling.
class ProfilePanelTransform extends StatelessWidget {
  final PageController controller;
  final int index;
  final Widget child;

  const ProfilePanelTransform({
    super.key,
    required this.controller,
    required this.index,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        final page = controller.hasClients
            ? (controller.page ?? index.toDouble())
            : index.toDouble();
        final delta = (index - page).abs().clamp(0.0, 1.0);
        return Transform.scale(
          scale: 1 - delta * 0.045,
          child: Opacity(opacity: 1 - delta * 0.25, child: child),
        );
      },
      child: child,
    );
  }
}

class _PanelCard extends StatelessWidget {
  final Widget child;
  const _PanelCard({required this.child});

  @override
  Widget build(BuildContext context) {
    // Every panel renders as the same rounded card inside the fixed
    // aspect-ratio frame, so photo/about/posts panels line up
    // identically while swiping sideways.
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.cardBackgroundColor(context),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.borderColor(context), width: 0.9),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23.5),
        child: child,
      ),
    );
  }
}

Widget _panelHeading(BuildContext context, String title) {
  return Row(
    children: [
      Expanded(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.sora(
            color: AppTheme.textPrimaryColor(context),
            fontSize: 19,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
      ),
    ],
  );
}

/// Small muted heading that labels a profile element (Bio) so each item
/// on the panel is identifiable at a glance. Text only -- no icons.
Widget _sectionHeading(BuildContext context, String label) {
  return Text(
    label.toUpperCase(),
    style: AppTheme.sora(
      color: AppTheme.textSecondaryColor(context),
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.7,
    ),
  );
}

/// Full-bleed photo panel (hero profile picture or one post).
class ProfilePhotoPanel extends StatelessWidget {
  final String imageUrl;
  final String? tagline;
  final GestureTapCallback? onDoubleTap;
  final GestureTapCallback? onTap;

  const ProfilePhotoPanel({
    super.key,
    required this.imageUrl,
    this.tagline,
    this.onDoubleTap,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: onDoubleTap,
      onTap: onTap,
      child: _PanelCard(
        child: Stack(
          fit: StackFit.expand,
          children: [
            getUserImageWidget(
              imageUrl,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              memCacheWidth:
                  (MediaQuery.sizeOf(context).width *
                          MediaQuery.devicePixelRatioOf(context))
                      .round()
                      .clamp(400, 1080),
              errorWidget: Container(color: AppTheme.componentSurfaceColor(context)),
              placeholder: Container(
                color: AppTheme.componentSurfaceColor(context),
                child: const Center(child: FCircularProgress(size: .md)),
              ),
            ),
            if (tagline != null && tagline!.trim().isNotEmpty)
              Positioned(
                left: 14,
                right: 14,
                bottom: 14,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.light
                        ? AppTheme.lightSurface.withValues(alpha: 0.9)
                        : AppTheme.scrimColor(context),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppTheme.borderLightColor(context),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    tagline!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.sora(
                      color: AppTheme.textPrimaryColor(context),
                      fontSize: 14,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// An icebreaker/favourite prompt presented as one quiet typographic card:
/// a small muted prompt line above the person's answer in large type.
/// Deliberately no icons and no gradient -- just spacing, weight and a soft
/// border, so it reads like part of the profile rather than decoration.
/// When there is no answer, the prompt itself is shown as the title.
class ProfilePromptCard extends StatelessWidget {
  /// Eyebrow prompt text (e.g. "My perfect Sunday looks like...") or the
  /// favourite label (e.g. "Song on repeat").
  final String prompt;

  /// The person's answer. May be empty when the prompt stands alone.
  final String answer;

  const ProfilePromptCard({
    super.key,
    required this.prompt,
    this.answer = '',
  });

  @override
  Widget build(BuildContext context) {
    final promptText = prompt.trim();
    final answerText = answer.trim();
    final hasAnswer = answerText.isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: AppTheme.cardBackgroundColor(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.borderColor(context), width: 0.9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hasAnswer ? promptText.toUpperCase() : promptText,
            style: AppTheme.sora(
              color: hasAnswer
                  ? AppTheme.textSecondaryColor(context)
                  : AppTheme.textPrimaryColor(context),
              fontSize: hasAnswer ? 11 : 16.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
              letterSpacing: hasAnswer ? 0.7 : -0.1,
            ),
          ),
          if (hasAnswer) ...[
            const SizedBox(height: 7),
            Text(
              answerText,
              style: AppTheme.sora(
                color: AppTheme.textPrimaryColor(context),
                fontSize: 17,
                height: 1.4,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "About me" panel: bio tagline as a quote.
class ProfileAboutPanel extends StatelessWidget {
  final UserModel user;
  final bool isActive;

  const ProfileAboutPanel({
    super.key,
    required this.user,
    required this.isActive,
  });

  @override
  Widget build(BuildContext context) {
    return _PanelCard(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ProfilePanelEntrance(
              isActive: isActive,
              staggerIndex: 0,
              child: _panelHeading(
                context,
                'About me',
              ),
            ),
            if (user.tagline.isNotEmpty) ...[
              const SizedBox(height: 18),
              ProfilePanelEntrance(
                isActive: isActive,
                staggerIndex: 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionHeading(context, 'Bio'),
                    const SizedBox(height: 6),
                    Text(
                      '"${user.tagline}"',
                      style: AppTheme.sora(
                        color: AppTheme.textPrimaryColor(context),
                        fontSize: 18,
                        height: 1.45,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

