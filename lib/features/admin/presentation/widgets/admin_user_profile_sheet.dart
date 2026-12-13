import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../data/repositories/admin_repository.dart';
import '../controllers/admin_controller.dart';

/// Opens a modal bottom sheet displaying the full profile and moderation
/// details of [userId] for platform administrators.
Future<void> showAdminUserProfileSheet(
  BuildContext context, {
  required String userId,
  AdminUserProfile? initialProfile,
  String? roleLabel,
  bool isReportedRole = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => AdminUserProfileSheet(
      userId: userId,
      initialProfile: initialProfile,
      roleLabel: roleLabel,
      isReportedRole: isReportedRole,
    ),
  );
}

class AdminUserProfileSheet extends ConsumerStatefulWidget {
  final String userId;
  final AdminUserProfile? initialProfile;
  final String? roleLabel;
  final bool isReportedRole;

  const AdminUserProfileSheet({
    super.key,
    required this.userId,
    this.initialProfile,
    this.roleLabel,
    this.isReportedRole = false,
  });

  @override
  ConsumerState<AdminUserProfileSheet> createState() =>
      _AdminUserProfileSheetState();
}

class _AdminUserProfileSheetState extends ConsumerState<AdminUserProfileSheet> {
  AdminUserProfile? _profile;
  bool _isLoading = false;
  bool _isMutating = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _profile = widget.initialProfile;
    if (_profile == null) {
      _fetchProfile();
    }
  }

  Future<void> _fetchProfile({bool showSpinner = true}) async {
    if (widget.userId.trim().isEmpty) return;
    if (showSpinner && mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }
    try {
      final fetched = await ref
          .read(adminRepositoryProvider)
          .fetchUserProfile(widget.userId);
      if (!mounted) return;
      setState(() {
        _profile = fetched;
        _isLoading = false;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = 'Could not load user profile: $e';
      });
    }
  }

  Future<void> _copyText(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      AppFeedback.showInfo(context, '$label copied to clipboard');
    }
  }

  Future<void> _toggleBan(AdminUserProfile profile) async {
    final nextBanned = !profile.isBanned;
    final confirmed = await AppDialogs.showConfirmDialog(
      context: context,
      title: nextBanned ? 'Ban ${profile.displayName}?' : 'Unban ${profile.displayName}?',
      content: nextBanned
          ? 'This user will be signed out immediately and blocked from accessing AroundU.'
          : 'This user will regain access to their AroundU account.',
      confirmText: nextBanned ? 'Ban User' : 'Unban User',
      isDestructive: nextBanned,
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isMutating = true);
    try {
      final repo = ref.read(adminRepositoryProvider);
      await repo.setBanStatus(profile.uid, nextBanned);
      ref.invalidate(adminStatsProvider);
      if (!mounted) return;
      setState(() {
        _profile = profile.copyWith(
          isBanned: nextBanned,
          isGhostMode: nextBanned ? true : profile.isGhostMode,
        );
        _isMutating = false;
      });
      AppFeedback.showSuccess(
        context,
        nextBanned ? '${profile.displayName} banned' : '${profile.displayName} unbanned',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isMutating = false);
      AppFeedback.showError(context, 'Action failed: $e');
    }
  }

  Future<void> _toggleVerify(AdminUserProfile profile) async {
    final nextVerified = !profile.isEmailVerified;
    setState(() => _isMutating = true);
    try {
      final repo = ref.read(adminRepositoryProvider);
      await repo.setVerificationStatus(profile.uid, nextVerified);
      if (!mounted) return;
      setState(() {
        _profile = profile.copyWith(isEmailVerified: nextVerified);
        _isMutating = false;
      });
      AppFeedback.showSuccess(
        context,
        nextVerified ? 'User marked verified' : 'Verification removed',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isMutating = false);
      AppFeedback.showError(context, 'Action failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: Container(
              decoration: AppDecorations.bottomSheet(),
              child: _buildSheetContent(scrollController),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSheetContent(ScrollController scrollController) {
    final profile = _profile;
    final showModerationBar = profile != null && !profile.isAdmin;

    return Stack(
      children: [
        ListView(
          controller: scrollController,
          padding: EdgeInsets.only(bottom: showModerationBar ? 104 : 32),
          children: [
            _buildHeaderBar(),
            if (_isLoading && profile == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 72),
                child: Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              )
            else if (_loadError != null && profile == null)
              _buildUnavailableState(
                icon: Icons.error_outline_rounded,
                title: 'Failed to load profile',
                subtitle: _loadError!,
                showRetry: true,
              )
            else if (profile == null)
              _buildUnavailableState(
                icon: Icons.person_off_outlined,
                title: 'Profile unavailable',
                subtitle:
                    'This user account may have been permanently deleted.',
              )
            else ...[
              _buildProfileHero(profile),
              const SizedBox(height: 16),
              _buildStatusChips(profile),
              const SizedBox(height: 16),
              _buildStatsRow(profile),
              const SizedBox(height: 16),
              _buildBioCard(profile),
              if (profile.interests.isNotEmpty) ...[
                const SizedBox(height: 16),
                _buildInterestsSection(profile),
              ],
              const SizedBox(height: 16),
              _buildAccountDetailsCard(profile),
              if (profile.posts.isNotEmpty) ...[
                const SizedBox(height: 20),
                _buildPostsGallery(profile),
              ],
            ],
          ],
        ),
        if (showModerationBar) _buildStickyModerationBar(profile),
      ],
    );
  }

  Widget _buildHeaderBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Column(
        children: [
          AppDecorations.dragHandle(),
          Row(
            children: [
              if (widget.roleLabel != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: widget.isReportedRole
                        ? AppTheme.heartRed.withValues(alpha: 0.14)
                        : AppTheme.infoBlue.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: widget.isReportedRole
                          ? AppTheme.heartRed.withValues(alpha: 0.4)
                          : AppTheme.infoBlue.withValues(alpha: 0.4),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    widget.roleLabel!.toUpperCase(),
                    style: GoogleFonts.inter(
                      color: widget.isReportedRole
                          ? AppTheme.heartRed
                          : AppTheme.infoBlue,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                )
              else
                Text(
                  'User Profile',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              const Spacer(),
              IconButton(
                icon: const Icon(
                  Icons.refresh_rounded,
                  color: AppTheme.textSecondary,
                  size: 20,
                ),
                tooltip: 'Refresh Profile',
                onPressed: _isLoading ? null : () => _fetchProfile(showSpinner: false),
              ),
              IconButton(
                icon: const Icon(
                  Icons.close_rounded,
                  color: AppTheme.textSecondary,
                  size: 20,
                ),
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildUnavailableState({
    required IconData icon,
    required String title,
    required String subtitle,
    bool showRetry = false,
  }) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: AppDecorations.card(),
        child: Column(
          children: [
            Icon(icon, color: AppTheme.textSecondary, size: 42),
            const SizedBox(height: 12),
            Text(
              title,
              style: GoogleFonts.inter(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 12),
            SelectableText(
              'UID: ${widget.userId}',
              style: GoogleFonts.inter(
                color: AppTheme.textTertiary,
                fontSize: 12,
              ),
            ),
            if (showRetry) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                style: AppButtons.secondary(),
                onPressed: () => _fetchProfile(),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Retry'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProfileHero(AdminUserProfile profile) {
    final hasPhoto = profile.profilePicture.isNotEmpty;
    final allPhotos = profile.allPhotos;

    if (!hasPhoto) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: AppDecorations.card(),
          child: Row(
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: AppTheme.mediumGray,
                child: const Icon(
                  Icons.person_outline_rounded,
                  color: AppTheme.textSecondary,
                  size: 30,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildNameAndAgeText(profile),
                    if (profile.gender != null &&
                        profile.gender!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        _formatGender(profile.gender!),
                        style: GoogleFonts.inter(
                          color: AppTheme.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      'No profile photo uploaded',
                      style: GoogleFonts.inter(
                        color: AppTheme.textTertiary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.darkGray,
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          border: Border.all(color: AppTheme.borderGray, width: 0.8),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg - 0.5),
          child: Stack(
            alignment: Alignment.bottomLeft,
            children: [
              AspectRatio(
                aspectRatio: 4 / 5,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => showFullScreenPhotoViewer(
                      context,
                      allPhotos,
                      initialIndex: 0,
                    ),
                    child: Container(
                      color: Colors.black,
                      alignment: Alignment.center,
                      child: getUserImageWidget(
                        profile.profilePicture,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.zoom_in_rounded,
                        color: Colors.white,
                        size: 14,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Tap to zoom',
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height: 150,
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.65),
                          Colors.black.withValues(alpha: 0.92),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 18,
                left: 18,
                right: 18,
                child: IgnorePointer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildNameAndAgeText(profile, fontSize: 22),
                      if (profile.gender != null &&
                          profile.gender!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.person_outline_rounded,
                              size: 14,
                              color: Colors.white.withValues(alpha: 0.75),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _formatGender(profile.gender!),
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                color: Colors.white.withValues(alpha: 0.8),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNameAndAgeText(
    AdminUserProfile profile, {
    double fontSize = 19,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: profile.displayName,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    fontSize: fontSize,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
                if (profile.age != null)
                  TextSpan(
                    text: ', ${profile.age}',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w400,
                      fontSize: fontSize - 2,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
              ],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (profile.isEmailVerified) ...[
          const SizedBox(width: 6),
          const Icon(Icons.verified, color: Colors.white, size: 18),
        ],
      ],
    );
  }

  Widget _buildStatusChips(AdminUserProfile profile) {
    final badges = <Widget>[];
    if (profile.isBanned) {
      badges.add(_statusChip('BANNED', AppTheme.heartRed));
    }
    if (profile.isDeleted) {
      badges.add(_statusChip('DELETED', AppTheme.textSecondary));
    }
    if (profile.isAdmin) {
      badges.add(_statusChip('ADMIN', Colors.white));
    }
    if (profile.isEmailVerified) {
      badges.add(_statusChip('VERIFIED', Colors.white));
    }
    if (profile.isGhostMode) {
      badges.add(_statusChip('UNDERCOVER', AppTheme.warningAmber));
    }
    if (!profile.isProfileCompleted) {
      badges.add(_statusChip('INCOMPLETE PROFILE', AppTheme.textTertiary));
    }
    if (badges.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: badges,
      ),
    );
  }

  Widget _statusChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4), width: 0.8),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _buildStatsRow(AdminUserProfile profile) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _statTile(
            'Photos',
            profile.allPhotos.length.toString(),
            Icons.photo_library_outlined,
          ),
          const SizedBox(width: 10),
          _statTile(
            'Likes',
            profile.likesCount.toString(),
            Icons.favorite_outline_rounded,
          ),
        ],
      ),
    );
  }

  Widget _statTile(String label, String value, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
        decoration: AppDecorations.card(borderRadius: AppTheme.radiusMd),
        child: Row(
          children: [
            Icon(icon, color: AppTheme.textSecondary, size: 18),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                Text(
                  label,
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBioCard(AdminUserProfile profile) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: AppDecorations.card(borderRadius: AppTheme.radiusMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Bio',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            if (profile.bio.isNotEmpty)
              SelectableText(
                profile.bio,
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              )
            else
              Text(
                'No bio added.',
                style: GoogleFonts.inter(
                  color: AppTheme.textTertiary,
                  fontSize: 13,
                  fontStyle: FontStyle.italic,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInterestsSection(AdminUserProfile profile) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: AppDecorations.card(borderRadius: AppTheme.radiusMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Interests',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: profile.interests
                  .map(
                    (interest) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.15),
                        ),
                      ),
                      child: Text(
                        interest,
                        style: GoogleFonts.inter(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountDetailsCard(AdminUserProfile profile) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: AppDecorations.card(borderRadius: AppTheme.radiusMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Account Metadata',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            _metadataRow(
              label: 'Email',
              value: profile.email ?? 'Not available',
              onCopy: profile.email != null
                  ? () => _copyText('Email', profile.email!)
                  : null,
            ),
            const SizedBox(height: 8),
            _metadataRow(
              label: 'User ID',
              value: profile.uid,
              onCopy: () => _copyText('User ID', profile.uid),
            ),
            if (profile.createdAt != null) ...[
              const SizedBox(height: 8),
              _metadataRow(
                label: 'Joined',
                value: formatLocalDateTime(profile.createdAt!),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _metadataRow({
    required String label,
    required String value,
    VoidCallback? onCopy,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 88,
          child: Text(
            label,
            style: GoogleFonts.inter(
              color: AppTheme.textTertiary,
              fontSize: 12,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: GoogleFonts.inter(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        if (onCopy != null)
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: const Icon(
              Icons.copy_rounded,
              color: AppTheme.textSecondary,
              size: 15,
            ),
            tooltip: 'Copy $label',
            onPressed: onCopy,
          ),
      ],
    );
  }

  Widget _buildPostsGallery(AdminUserProfile profile) {
    final allPhotos = profile.allPhotos;
    final offset = profile.profilePicture.isNotEmpty ? 1 : 0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Posts (${profile.posts.length})',
            style: GoogleFonts.inter(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 4 / 5,
            ),
            itemCount: profile.posts.length,
            itemBuilder: (context, index) {
              return Container(
                decoration: BoxDecoration(
                  color: AppTheme.darkGray,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  border: Border.all(color: AppTheme.borderGray, width: 0.8),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd - 0.5),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => showFullScreenPhotoViewer(
                        context,
                        allPhotos,
                        initialIndex: offset + index,
                      ),
                      child: getUserImageWidget(
                        profile.posts[index],
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildStickyModerationBar(AdminUserProfile profile) {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppTheme.offBlack.withValues(alpha: 0.0),
              AppTheme.offBlack.withValues(alpha: 0.92),
              AppTheme.offBlack,
            ],
            stops: const [0.0, 0.3, 1.0],
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: AppButtons.secondary(
                  borderRadius: 12,
                  padding: const EdgeInsets.symmetric(
                    vertical: 13,
                    horizontal: 12,
                  ),
                ),
                onPressed: _isMutating ? null : () => _toggleVerify(profile),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    profile.isEmailVerified
                        ? 'Remove Verification'
                        : 'Mark Verified',
                    maxLines: 1,
                  ),
                ),
              ),
            ),
            if (!profile.isDeleted || profile.isBanned) ...[
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: profile.isBanned
                      ? AppButtons.primary(
                          borderRadius: 12,
                          padding: const EdgeInsets.symmetric(
                            vertical: 13,
                            horizontal: 12,
                          ),
                        )
                      : AppButtons.destructive(
                          borderRadius: 12,
                          padding: const EdgeInsets.symmetric(
                            vertical: 13,
                            horizontal: 12,
                          ),
                        ),
                  onPressed: _isMutating ? null : () => _toggleBan(profile),
                  child: _isMutating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(profile.isBanned ? 'Unban User' : 'Ban User'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatGender(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return trimmed[0].toUpperCase() + trimmed.substring(1);
  }
}
