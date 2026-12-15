import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../data/models/nearby_user.dart';
import 'profile_panels.dart' show ProfilePromptCard, kProfileMediaAspectRatio;

/// The one profile layout shared by your own profile (Profile tab) and by
/// viewing someone else's profile (detail sheet from Discover, Inbox, or
/// Chat).
///
/// Both render exactly the same page — hero profile picture, name/age, bio,
/// stats row, interests, about extras, and posts, with the same tap-to-view
/// full-screen photo behaviour — so looking at another person feels
/// identical to looking at yourself. Only the primary action and the stat
/// tap targets differ: your own profile shows Edit Profile and links stats
/// to your Inbox/editor, while someone else's shows Like/Text and their
/// public like/post counts.
class UserProfileView extends StatelessWidget {
  final UserModel user;

  /// Likes received (live count for your own profile, public count else).
  final int likesCount;

  /// Likes sent — only meaningful/shown for your own profile.
  final int? sentLikesCount;
  final VoidCallback? onLikesTap;
  final VoidCallback? onSentLikesTap;
  final VoidCallback? onPostsTap;

  /// Call-to-action under the stats (Edit Profile for you, Like/Text else).
  final Widget? primaryAction;

  /// Shows the Undercover pill next to the name (own profile in ghost mode).
  final bool showUndercoverPill;

  /// Shows a distance pill next to the name (someone else's profile).
  final String? distanceLabel;

  const UserProfileView({
    super.key,
    required this.user,
    required this.likesCount,
    this.sentLikesCount,
    this.onLikesTap,
    this.onSentLikesTap,
    this.onPostsTap,
    this.primaryAction,
    this.showUndercoverPill = false,
    this.distanceLabel,
  });

  // Profile detail with its text heading: a small muted heading above the
  // value, as plain stacked text — no decorative icon and no card box.
  Widget _infoRow(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: AppTheme.inter(
            color: AppTheme.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.7,
          ),
        ),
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

  Widget _sectionHeading(String title) {
    return Text(
      title,
      style: AppTheme.inter(
        fontWeight: FontWeight.w700,
        fontSize: 16,
        letterSpacing: -0.2,
        color: AppTheme.textPrimary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profilePic = user.profilePicture;
    final posts = user.posts;
    final allPhotos = <String>[
      if (profilePic.isNotEmpty) profilePic,
      ...posts,
    ];
    final totalPhotosCount = allPhotos.length;

    final aboutExtras = <Widget>[];
    if (user.aboutMe.trim().isNotEmpty && user.aboutMe.trim() != user.bio.trim()) {
      aboutExtras.add(
        Text(
          user.aboutMe.trim(),
          style: AppTheme.inter(
            color: AppTheme.textSecondary,
            fontSize: 14.5,
            height: 1.55,
          ),
        ),
      );
    }
    // Icebreaker prompts (at most three), using the same quiet prompt
    // card as the Discover deck.
    for (final prompt in user.icebreakerPrompts.take(3)) {
      if (aboutExtras.isNotEmpty) {
        aboutExtras.add(const SizedBox(height: 14));
      }
      aboutExtras.add(
        ProfilePromptCard(prompt: prompt.question, answer: prompt.answer),
      );
    }
    void addInfoRow(String label, String value) {
      if (value.trim().isEmpty) return;
      if (aboutExtras.isNotEmpty) aboutExtras.add(const SizedBox(height: 14));
      aboutExtras.add(_infoRow(label, value.trim()));
    }

    addInfoRow('Work / study', user.occupation);
    addInfoRow('Currently', user.currently);
    addInfoRow('Here for', user.lookingFor);
    addInfoRow('Favourite song', user.favoriteSong);
    addInfoRow('Favourite movie or show', user.favoriteMovie);
    addInfoRow('Go-to food', user.favoriteFood);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Rounded hero portrait (mandatory user-chosen profile picture).
        // Same fixed aspect ratio as every post below (and every deck
        // panel) for consistency; tapping views it in its original ratio.
        Container(
          decoration: BoxDecoration(
            color: AppTheme.darkGray,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.borderGray, width: 0.9),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(23.5),
            child: AspectRatio(
              aspectRatio: kProfileMediaAspectRatio,
              child: Tooltip(
                message: profilePic.isNotEmpty ? 'Click to view photo' : '',
                child: MouseRegion(
                  cursor: profilePic.isNotEmpty
                      ? SystemMouseCursors.click
                      : MouseCursor.defer,
                  child: GestureDetector(
                    onTap: () {
                      if (allPhotos.isNotEmpty) {
                        showFullScreenPhotoViewer(context, allPhotos);
                      }
                    },
                    child: getUserImageWidget(
                      profilePic,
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
        const SizedBox(height: 22),

        // Name & status directly on canvas
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: RichText(
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                text: TextSpan(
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
              ),
            ),
            if (showUndercoverPill) ...[
              const SizedBox(width: 10),
              const AroundUStatusPill(
                label: 'Undercover',
                accentColor: AppTheme.warningAmber,
              ),
            ] else if (distanceLabel != null && distanceLabel!.isNotEmpty) ...[
              const SizedBox(width: 10),
              AroundUStatusPill(
                label: distanceLabel!,
              ),
            ],
          ],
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

        const SizedBox(height: 18),

        // Inline minimalist stats row
        Wrap(
          spacing: 24,
          runSpacing: 8,
          children: [
            AroundUProfileStat(
              value: likesCount,
              label: likesCount == 1 ? 'Like' : 'Likes',
              tooltip: onLikesTap != null
                  ? 'See who liked your profile'
                  : 'Likes received',
              onTap: onLikesTap,
            ),
            if (sentLikesCount != null)
              AroundUProfileStat(
                value: sentLikesCount!,
                label: 'Liked',
                tooltip: 'Profiles you liked',
                onTap: onSentLikesTap,
              ),
            AroundUProfileStat(
              value: totalPhotosCount,
              label: totalPhotosCount == 1 ? 'Post' : 'Posts',
              tooltip: onPostsTap != null
                  ? 'View and edit profile photos'
                  : 'Profile photos',
              onTap: onPostsTap,
            ),
          ],
        ),

        if (primaryAction != null) ...[
          const SizedBox(height: 20),
          primaryAction!,
        ],

        // About extras (same content for own and other profiles)
        if (aboutExtras.isNotEmpty) ...[
          const SizedBox(height: 28),
          _sectionHeading('About ${user.firstName}'),
          const SizedBox(height: 12),
          for (var i = 0; i < aboutExtras.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            aboutExtras[i],
          ],
        ],

        // Interests
        if (user.interests.isNotEmpty) ...[
          const SizedBox(height: 28),
          _sectionHeading('Interests'),
          const SizedBox(height: 12),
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
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.92),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],

        // Posts Section
        if (posts.isNotEmpty) ...[
          const SizedBox(height: 30),
          _sectionHeading('Posts'),
          const SizedBox(height: 14),
          for (int i = 0; i < posts.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: AroundUPressScale(
                enableHaptics: true,
                pressedScale: 0.985,
                onTap: () => showFullScreenPhotoViewer(
                  context,
                  posts,
                  initialIndex: i,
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
                      aspectRatio: kProfileMediaAspectRatio,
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
    );
  }
}
