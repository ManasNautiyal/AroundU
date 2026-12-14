import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../data/models/nearby_user.dart';
import 'profile_detail_sheet.dart';

class NearbyUserCard extends ConsumerWidget {
  final NearbyUser nearbyUser;
  final VoidCallback? onTap;

  const NearbyUserCard({
    super.key,
    required this.nearbyUser,
    this.onTap,
  });

  void _showProfileDetail(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ProfileDetailSheet(userModel: nearbyUser.user),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = nearbyUser.user;

    // Use primary photo or fallback to empty string (default avatar)
    final primaryPhoto = user.profilePicture;

    return AroundUPressScale(
      enableHaptics: true,
      pressedScale: 0.97,
      onTap: onTap ?? () => _showProfileDetail(context),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.offBlack,
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          border: Border.all(color: AppTheme.borderGray, width: 0.9),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg - 0.5),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Photo
              getUserImageWidget(
                primaryPhoto,
                fit: BoxFit.cover,
                errorWidget: Container(
                  color: AppTheme.darkGray,
                  child: const Icon(
                    FLucideIcons.user,
                    size: 38,
                    color: AppTheme.subtleGray,
                  ),
                ),
                placeholder: Container(
                  color: AppTheme.darkGray,
                  child: const Center(
                    child: FCircularProgress(size: .sm),
                  ),
                ),
              ),

              // Gradient overlay for contrast
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.4, 0.75, 1.0],
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.45),
                        Colors.black.withValues(alpha: 0.92),
                      ],
                    ),
                  ),
                ),
              ),

              // User Info Details Overlay
              Positioned(
                bottom: 12,
                left: 12,
                right: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Name and Age
                    Text(
                      user.age != null ? '${user.name}, ${user.age}' : user.name,
                      style: AppTheme.inter(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        letterSpacing: -0.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
