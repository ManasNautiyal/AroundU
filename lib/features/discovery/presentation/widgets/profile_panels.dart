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
/// deck (photo, about-if-bio, interests-if-any, posts) — no panel is
/// ever invented for content the user doesn't have.
enum ProfilePanelKind { photo, about, interests, post }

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
      label: 'Photo',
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

/// Number of photo panels (hero + posts) — used for “1 of N photos” chips.
int photoPanelCount(List<ProfilePanelData> panels) => panels
    .where(
      (p) =>
          p.kind == ProfilePanelKind.photo || p.kind == ProfilePanelKind.post,
    )
    .length;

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
    final currentLabel = currentIndex >= 0 && currentIndex < panels.length
        ? panels[currentIndex].label
        : '';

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
      if (user.gender != null && user.gender!.trim().isNotEmpty)
        user.gender!.trim(),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (distanceInMeters != null) ...[
              AroundUStatusPill(
                label: user.isAccountDeleted
                    ? 'Nearby'
                    : _fuzzedLabel(distanceInMeters!),
                icon: FLucideIcons.mapPin,
              ),
              const SizedBox(width: 8),
            ],
            AroundUStatusPill(
              label: '${user.likesCount} likes',
              icon: FLucideIcons.heart,
            ),
            if (panels.length > 1 && currentLabel.isNotEmpty)
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    currentLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.inter(
                      color: AppTheme.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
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
          Row(
            children: [
              const Icon(
                FLucideIcons.arrowLeftRight,
                size: 12,
                color: AppTheme.textTertiary,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  currentIndex >= panels.length - 1
                      ? 'Swipe up for the next person'
                      : 'Swipe sideways for more of ${user.firstName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.inter(
                    color: AppTheme.textTertiary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  String _fuzzedLabel(double meters) {
    if (meters <= 50) return 'Within 50m';
    if (meters <= 100) return 'Within 100m';
    if (meters <= 200) return 'Within 200m';
    if (meters <= 300) return 'Within 300m';
    if (meters <= 500) return 'Within 500m';
    if (meters <= 750) return 'Within 750m';
    if (meters <= 1000) return 'Within 1km';
    return 'Nearby';
  }
}

/// Staggered fade/slide entrance for panel content when its panel
/// becomes the active one — the “transition” juice between screens.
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

/// Slight scale/offset parallax driven by the horizontal [PageController]
/// so neighbouring panels feel connected while swiping.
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
        return Transform.translate(
          offset: Offset(0, delta * 10),
          child: Transform.scale(
            scale: 1 - delta * 0.045,
            child: Opacity(opacity: 1 - delta * 0.25, child: child),
          ),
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
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.offBlack,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.borderGray, width: 0.9),
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(23), child: child),
    );
  }
}

Widget _panelHeading(String title, IconData icon) {
  return Row(
    children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppTheme.darkGray,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.borderGray, width: 0.8),
        ),
        child: Icon(icon, size: 16, color: AppTheme.textPrimary),
      ),
      const SizedBox(width: 10),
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

Widget _infoRow(IconData icon, String label, String value) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: AppTheme.darkGray,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppTheme.borderGray, width: 0.8),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: AppTheme.textSecondary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTheme.inter(
                  color: AppTheme.textTertiary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: AppTheme.inter(
                  color: AppTheme.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Full-bleed photo panel (hero profile picture or one post).
class ProfilePhotoPanel extends StatelessWidget {
  final String imageUrl;
  final String chipLabel;
  final String? tagline;
  final String? counterLabel;
  final GestureTapCallback? onDoubleTap;
  final GestureTapCallback? onTap;

  const ProfilePhotoPanel({
    super.key,
    required this.imageUrl,
    required this.chipLabel,
    this.tagline,
    this.counterLabel,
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
              errorWidget: Container(
                color: AppTheme.darkGray,
                child: const Center(
                  child: Icon(
                    FLucideIcons.user,
                    size: 64,
                    color: AppTheme.subtleGray,
                  ),
                ),
              ),
              placeholder: Container(
                color: AppTheme.darkGray,
                child: const Center(child: FCircularProgress(size: .md)),
              ),
            ),
            Positioned(
              top: 12,
              left: 12,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AroundUStatusPill(
                    label: chipLabel,
                    icon: FLucideIcons.camera,
                    backgroundColor: Colors.black.withValues(alpha: 0.55),
                  ),
                  if (counterLabel != null && counterLabel!.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    AroundUStatusPill(
                      label: counterLabel!,
                      backgroundColor: Colors.black.withValues(alpha: 0.55),
                    ),
                  ],
                ],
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
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        FLucideIcons.quote,
                        size: 14,
                        color: AppTheme.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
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
                    ],
                  ),
                ),
              ),
          ],
        ),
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
                'About ${user.firstName}',
                FLucideIcons.sparkles,
              ),
            ),
            if (user.tagline.isNotEmpty) ...[
              const SizedBox(height: 18),
              ProfilePanelEntrance(
                isActive: isActive,
                staggerIndex: 1,
                child: Text(
                  '“${user.tagline}”',
                  style: AppTheme.inter(
                    color: AppTheme.textPrimary,
                    fontSize: 18,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ],
            if (user.aboutMe.trim().isNotEmpty &&
                user.aboutMe.trim() != user.tagline) ...[
              const SizedBox(height: 14),
              ProfilePanelEntrance(
                isActive: isActive,
                staggerIndex: 2,
                child: Text(
                  user.aboutMe.trim(),
                  style: AppTheme.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 14.5,
                    height: 1.6,
                  ),
                ),
              ),
            ],
            if (user.promptQuestion.trim().isNotEmpty ||
                user.promptAnswer.trim().isNotEmpty) ...[
              const SizedBox(height: 20),
              ProfilePanelEntrance(
                isActive: isActive,
                staggerIndex: 3,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [AppTheme.mediumGray, AppTheme.darkGray],
                    ),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppTheme.borderLight, width: 0.9),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            FLucideIcons.lightbulb,
                            size: 14,
                            color: AppTheme.warningAmber,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              user.promptQuestion.trim().isNotEmpty
                                  ? user.promptQuestion.trim()
                                  : 'Ask ${user.firstName}…',
                              style: AppTheme.inter(
                                color: AppTheme.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (user.promptAnswer.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          user.promptAnswer.trim(),
                          style: AppTheme.inter(
                            color: AppTheme.textPrimary,
                            fontSize: 16,
                            height: 1.45,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            if (user.occupation.trim().isNotEmpty) ...[
              ProfilePanelEntrance(
                isActive: isActive,
                staggerIndex: 4,
                child: _infoRow(
                  FLucideIcons.briefcase,
                  'WORK / STUDY',
                  user.occupation.trim(),
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (user.currently.trim().isNotEmpty) ...[
              ProfilePanelEntrance(
                isActive: isActive,
                staggerIndex: 5,
                child: _infoRow(
                  FLucideIcons.zap,
                  'CURRENTLY',
                  user.currently.trim(),
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (user.lookingFor.trim().isNotEmpty)
              ProfilePanelEntrance(
                isActive: isActive,
                staggerIndex: 6,
                child: _infoRow(
                  FLucideIcons.compass,
                  'I’M HERE FOR',
                  user.lookingFor.trim(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// “Interests & favorites” panel: looking-for/currently pills, big
/// interest chips and Favorite song/movie/food cards.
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

    final favoriteRows = <Widget>[
      if (user.favoriteSong.trim().isNotEmpty)
        _infoRow(FLucideIcons.music, 'Favorite SONG', user.favoriteSong.trim()),
      if (user.favoriteMovie.trim().isNotEmpty)
        _infoRow(
          FLucideIcons.clapperboard,
          'Favorite MOVIE / SHOW',
          user.favoriteMovie.trim(),
        ),
      if (user.favoriteFood.trim().isNotEmpty)
        _infoRow(FLucideIcons.pizza, 'GO-TO FOOD', user.favoriteFood.trim()),
    ];

    return _PanelCard(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            entrance(
              _panelHeading('Interests & favorites', FLucideIcons.heart),
            ),
            if (user.lookingFor.trim().isNotEmpty ||
                user.currently.trim().isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (user.lookingFor.trim().isNotEmpty)
                    entrance(
                      AroundUStatusPill(
                        label: 'Here for: ${user.lookingFor.trim()}',
                        icon: FLucideIcons.compass,
                        accentColor: AppTheme.white,
                        backgroundColor: AppTheme.mediumGray,
                      ),
                    ),
                  if (user.currently.trim().isNotEmpty)
                    entrance(
                      AroundUStatusPill(
                        label: 'Currently: ${user.currently.trim()}',
                        icon: FLucideIcons.zap,
                        backgroundColor: AppTheme.darkGray,
                      ),
                    ),
                ],
              ),
            ],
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
            if (favoriteRows.isNotEmpty) ...[
              const SizedBox(height: 20),
              entrance(
                Text(
                  'A few Favorites',
                  style: AppTheme.inter(
                    color: AppTheme.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < favoriteRows.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                entrance(favoriteRows[i]),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
