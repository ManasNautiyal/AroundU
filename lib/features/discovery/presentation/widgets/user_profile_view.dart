import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../data/models/nearby_user.dart';
import 'profile_panels.dart' show kProfileMediaAspectRatio;
import '../../../../core/utils/string_extensions.dart';

/// The one profile layout shared by your own profile (Profile tab) and by
/// viewing someone else's profile (detail sheet from Discover, Inbox, or
/// Chat).
///
/// Both render exactly the same page — hero profile picture, name, bio, stats
/// row, and posts, with the same tap-to-view full-screen photo behaviour —
/// so looking at another person feels identical to looking at yourself. Only
/// the primary action and the stat tap targets differ: your own profile
/// shows Edit Profile and links stats to your Inbox/editor, while someone
/// else's shows Like/Text and their public like/post counts.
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
  });

  Widget _sectionHeading(BuildContext context, String title) {
    return Text(
      title,
      style: AppTheme.sora(
        fontWeight: FontWeight.w600,
        fontSize: 16,
        color: AppTheme.textPrimaryColor(context),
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Rounded hero portrait (mandatory user-chosen profile picture).
        // Same fixed aspect ratio as every post below (and every deck
        // panel) for consistency; tapping views it in its original ratio.
        Container(
          decoration: BoxDecoration(
            color: AppTheme.cardBackgroundColor(context),
            borderRadius: BorderRadius.circular(AppTheme.radiusXl),
            border: Border.all(color: AppTheme.borderColor(context), width: 0.9),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.radiusXl - 0.5),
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
              child: Text(
                user.name.orPlaceholder(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.sora(
                  fontWeight: FontWeight.w600,
                  fontSize: 22,
                  color: AppTheme.textPrimaryColor(context),
                  letterSpacing: -0.4,
                ),
              ),
            ),
            if (showUndercoverPill) ...[
              const SizedBox(width: 10),
              const AroundUStatusPill(
                label: 'Undercover',
                accentColor: AppTheme.warningAmber,
              ),
            ],
          ],
        ),

        // Bio
        if (user.bio.isUsable) ...[
          const SizedBox(height: 12),
          Text(
            user.bio.orPlaceholder(),
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.sora(
              fontSize: 14.5,
              color: AppTheme.textSecondaryColor(context),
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

        // Posts Section
        if (posts.isNotEmpty) ...[
          const SizedBox(height: 30),
          _sectionHeading(context, 'Posts'),
          const SizedBox(height: 14),
          for (int i = 0; i < posts.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: AroundUPressScale(
                enableHaptics: true,
                onTap: () => showFullScreenPhotoViewer(
                  context,
                  posts,
                  initialIndex: i,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: AppTheme.cardBackgroundColor(context),
                    borderRadius: BorderRadius.circular(AppTheme.radiusXl),
                    border: Border.all(
                      color: AppTheme.borderColor(context),
                      width: 0.9,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.radiusXl - 0.5),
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


