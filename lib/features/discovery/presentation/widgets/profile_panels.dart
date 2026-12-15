import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../data/models/nearby_user.dart';

/// One horizontal “screen” inside a profile deck.
///
/// A deck is built from whatever the user actually filled in:
/// Photo → About me → Interests & favorites → each post photo.
/// Legacy users with only a bio/interests/photos still get a sensible
/// deck (photo, aboutifbio, interestsifany, posts) no panel is
/// ever invented for content the user doesn't have.
enum ProfilePanelKind { photo, about, interests, post }

/// The single aspect ratio for every profile picture/post and every deck
/// panel frame (photo, about, interests, posts) so panels and pictures
/// keep exactly the same size while horizontally scrolling — nothing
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
        label: 'About ${user.firstName}',
      ),
    );
  }
  if (user.hasInterestsPanelContent) {
    panels.add(
      const ProfilePanelData(
        kind: ProfilePanelKind.interests,
        label: 'Interests',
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
            style: AppTheme.inter(
              color: AppTheme.textPrimary,
              fontSize: 27,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
            ),
          ),
          if (user.age != null)
            TextSpan(
              text: ', ${user.age}',
              style: AppTheme.inter(
                color: AppTheme.textSecondary,
                fontSize: 24,
                fontWeight: FontWeight.w400,
              ),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    final subtitleParts = <String>[
      if (user.occupation.trim().isNotEmpty) user.occupation.trim(),
    ];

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
                const Icon(
                  FLucideIcons.chevronRight,
                  color: AppTheme.textTertiary,
                  size: 20,
                ),
              ],
            ),
          ),
        if (subtitleParts.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            subtitleParts.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.inter(
              color: AppTheme.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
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
                          ? AppTheme.white
                          : AppTheme.white.withValues(alpha: 0.22),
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
/// becomes the active one the “transition” juice between screens.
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
    // aspect-ratio frame, so photo/about/interests panels line up
    // identically while swiping sideways.
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.darkGray,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.borderGray, width: 0.9),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23.5),
        child: child,
      ),
    );
  }
}

Widget _panelHeading(String title) {
  return Row(
    children: [
      Expanded(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.inter(
            color: AppTheme.textPrimary,
            fontSize: 19,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
      ),
    ],
  );
}

/// Small muted heading that labels a profile element (Bio, Work / study,
/// Currently…) so each item on the panel is identifiable at a glance.
/// Text only — no icons.
Widget _sectionHeading(String label) {
  return Text(
    label.toUpperCase(),
    style: AppTheme.inter(
      color: AppTheme.textSecondary,
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.7,
    ),
  );
}

// Profile detail with its text heading: heading above the value, as plain
// stacked text — no decorative icon and no card box around it.
Widget _infoRow(String label, String value) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _sectionHeading(label),
      const SizedBox(height: 4),
      Text(
        value,
        style: AppTheme.inter(
          color: AppTheme.textPrimary,
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
          height: 1.4,
        ),
      ),
    ],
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
              errorWidget: Container(color: AppTheme.darkGray),
              placeholder: Container(
                color: AppTheme.darkGray,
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
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    tagline!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.inter(
                      color: Colors.white,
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
/// Deliberately no icons and no gradient — just spacing, weight and a soft
/// border, so it reads like part of the profile rather than decoration.
/// When there is no answer, the prompt itself is shown as the title.
class ProfilePromptCard extends StatelessWidget {
  /// Eyebrow prompt text (e.g. “My perfect Sunday looks like…”) or the
  /// favourite label (e.g. “Song on repeat”).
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
        color: AppTheme.darkGray,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.borderGray, width: 0.9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hasAnswer ? promptText.toUpperCase() : promptText,
            style: AppTheme.inter(
              color: hasAnswer
                  ? AppTheme.textSecondary
                  : AppTheme.textPrimary,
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
              style: AppTheme.inter(
                color: AppTheme.textPrimary,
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

/// “About me” panel: bio tagline as a quote, the longer about text, the
/// icebreaker prompt card and quick info rows.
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
                    _sectionHeading('Bio'),
                    const SizedBox(height: 6),
                    Text(
                      '“${user.tagline}”',
                      style: AppTheme.inter(
                        color: AppTheme.textPrimary,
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
            if (user.aboutMe.trim().isNotEmpty &&
                user.aboutMe.trim() != user.tagline) ...[
              const SizedBox(height: 16),
              ProfilePanelEntrance(
                isActive: isActive,
                staggerIndex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The panel title already says “About me” when there is
                    // no bio above it, so only repeat it as a heading when
                    // the bio section precedes this paragraph.
                    if (user.tagline.isNotEmpty) ...[
                      _sectionHeading('About me'),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      user.aboutMe.trim(),
                      style: AppTheme.inter(
                        color: AppTheme.textSecondary,
                        fontSize: 14.5,
                        height: 1.6,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            // Icebreaker prompts: at most three quiet prompt cards.
            for (
              var i = 0;
              i < user.icebreakerPrompts.length && i < 3;
              i++
            ) ...[
              const SizedBox(height: 20),
              ProfilePanelEntrance(
                isActive: isActive,
                staggerIndex: 3 + i,
                child: ProfilePromptCard(
                  prompt: user.icebreakerPrompts[i].question,
                  answer: user.icebreakerPrompts[i].answer,
                ),
              ),
            ],
            const SizedBox(height: 20),
            if (user.occupation.trim().isNotEmpty) ...[
              ProfilePanelEntrance(
                isActive: isActive,
                staggerIndex: 4,
                child: _infoRow('Work / study', user.occupation.trim()),
              ),
              const SizedBox(height: 14),
            ],
            if (user.currently.trim().isNotEmpty) ...[
              ProfilePanelEntrance(
                isActive: isActive,
                staggerIndex: 5,
                child: _infoRow('Currently', user.currently.trim()),
              ),
              const SizedBox(height: 14),
            ],
            if (user.lookingFor.trim().isNotEmpty)
              ProfilePanelEntrance(
                isActive: isActive,
                staggerIndex: 6,
                child: _infoRow('Here for', user.lookingFor.trim()),
              ),
          ],
        ),
      ),
    );
  }
}

/// “Interests” panel: interest chips, then up to three favourite
/// prompt cards (song / movie or show / go-to food). Occupation,
/// currently and looking-for live on the About panel, so they are not
/// repeated here.
class ProfileInterestsPanel extends StatelessWidget {
  final UserModel user;
  final bool isActive;

  const ProfileInterestsPanel({
    super.key,
    required this.user,
    required this.isActive,
  });

  Widget _interestChip(String interest, int index) {
    final backgrounds = [
      AppTheme.darkGray,
      AppTheme.mediumGray,
      AppTheme.offBlack,
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: backgrounds[index % backgrounds.length],
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
        border: Border.all(color: AppTheme.borderLight, width: 0.9),
      ),
      child: Text(
        interest,
        style: AppTheme.inter(
          color: AppTheme.textPrimary,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    var stagger = 0;
    Widget entrance(Widget child) => ProfilePanelEntrance(
      isActive: isActive,
      staggerIndex: stagger++,
      child: child,
    );

    return _PanelCard(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            entrance(
              _panelHeading('Interests'),
            ),
            if (user.interests.isNotEmpty) ...[
              const SizedBox(height: 18),
              entrance(
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < user.interests.length; i++)
                      _interestChip(user.interests[i], i),
                  ],
                ),
              ),
            ],
            // Favourites as up to three prompt-style cards — the same
            // quiet typographic treatment as the icebreaker prompt.
            for (final favorite in [
              if (user.favoriteSong.trim().isNotEmpty)
                (prompt: 'Song on repeat', answer: user.favoriteSong.trim()),
              if (user.favoriteMovie.trim().isNotEmpty)
                (
                  prompt: 'Favourite movie or show',
                  answer: user.favoriteMovie.trim(),
                ),
              if (user.favoriteFood.trim().isNotEmpty)
                (prompt: 'Go-to food', answer: user.favoriteFood.trim()),
            ].take(3)) ...[
              const SizedBox(height: 12),
              entrance(
                ProfilePromptCard(
                  prompt: favorite.prompt,
                  answer: favorite.answer,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
