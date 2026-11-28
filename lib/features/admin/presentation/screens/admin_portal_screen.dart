import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/utils/date_time_utils.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../data/repositories/admin_repository.dart';
import '../controllers/admin_controller.dart';

const Color adminPrimary = AppTheme.white;

class AdminPortalScreen extends ConsumerStatefulWidget {
  const AdminPortalScreen({super.key});

  @override
  ConsumerState<AdminPortalScreen> createState() => _AdminPortalScreenState();
}

class _AdminPortalScreenState extends ConsumerState<AdminPortalScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _userSearchController = TextEditingController();
  String _userSearchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _userSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAdminAsync = ref.watch(isAdminProvider);

    return isAdminAsync.when(
      data: (isAdmin) {
        if (!isAdmin) {
          return Scaffold(
            backgroundColor: AppTheme.black,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              leading: const BackButton(color: Colors.white),
            ),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: AppTheme.darkGray,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppTheme.heartRed.withValues(alpha: 0.4),
                          width: 1,
                        ),
                      ),
                      child: const Icon(
                        Icons.shield_outlined,
                        size: 52,
                        color: AppTheme.heartRed,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'Access Denied',
                      style: GoogleFonts.inter(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'This management console is restricted to verified platform administrators only.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        color: AppTheme.textSecondary,
                        fontSize: 14,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return Scaffold(
          backgroundColor: AppTheme.black,
          appBar: AppBar(
            backgroundColor: AppTheme.offBlack,
            elevation: 0,
            shape: const Border(
              bottom: BorderSide(color: AppTheme.borderGray, width: 0.8),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: AppTheme.darkGray,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.borderGray, width: 0.8),
                  ),
                  child: const Icon(
                    Icons.admin_panel_settings_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'Admin Portal',
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: AppTheme.darkGray,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.borderGray, width: 0.8),
                  ),
                  child: Text(
                    'ADMIN',
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh_rounded, color: AppTheme.textSecondary),
                tooltip: 'Refresh Stats',
                onPressed: () {
                  ref.invalidate(adminStatsProvider);
                  ref.invalidate(adminReportsStreamProvider);
                  ref.invalidate(adminUsersStreamProvider);
                  ref.invalidate(adminProximityRoomsStreamProvider);
                },
              ),
              const SizedBox(width: 8),
            ],
            bottom: TabBar(
              controller: _tabController,
              indicatorColor: Colors.white,
              indicatorWeight: 2,
              labelColor: Colors.white,
              unselectedLabelColor: AppTheme.textSecondary,
              labelStyle: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13),
              unselectedLabelStyle: GoogleFonts.inter(fontWeight: FontWeight.w500, fontSize: 13),
              tabs: const [
                Tab(icon: Icon(Icons.dashboard_outlined, size: 20), text: 'Overview'),
                Tab(icon: Icon(Icons.people_outline_rounded, size: 20), text: 'Users'),
                Tab(icon: Icon(Icons.shield_outlined, size: 20), text: 'Reports'),
                Tab(icon: Icon(Icons.forum_outlined, size: 20), text: 'Rooms'),
              ],
            ),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildOverviewTab(),
                  _buildUsersTab(),
                  _buildReportsTab(),
                  _buildProximityRoomsTab(),
                ],
              ),
            ),
          ),
        );
      },
      loading: () => const Scaffold(
        backgroundColor: AppTheme.black,
        body: Center(child: CircularProgressIndicator(color: Colors.white)),
      ),
      error: (err, _) => Scaffold(
        backgroundColor: AppTheme.black,
        body: Center(
          child: Text(
            'Error validating admin rights: $err',
            style: GoogleFonts.inter(color: AppTheme.heartRed),
          ),
        ),
      ),
    );
  }

  // --- TAB 1: OVERVIEW METRICS ---
  Widget _buildOverviewTab() {
    final statsAsync = ref.watch(adminStatsProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Platform Metrics',
            style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white),
          ),
          const SizedBox(height: 6),
          Text(
            'Live overview of active accounts, reports, and activity.',
            style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 24),
          statsAsync.when(
            data: (stats) {
              return LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth > 700;
                  return GridView.count(
                    crossAxisCount: isWide ? 4 : 2,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: isWide ? 1.4 : 1.2,
                    children: [
                      _buildMetricCard(
                        title: 'Total Users',
                        value: stats.totalUsers.toString(),
                        icon: Icons.people_outline_rounded,
                      ),
                      _buildMetricCard(
                        title: 'Pending Reports',
                        value: stats.totalReports.toString(),
                        icon: Icons.shield_outlined,
                        isAlert: stats.totalReports > 0,
                      ),
                      _buildMetricCard(
                        title: 'Proximity Rooms',
                        value: stats.activeProximityRooms.toString(),
                        icon: Icons.forum_outlined,
                      ),
                      _buildMetricCard(
                        title: 'Total Matches',
                        value: stats.totalMatches.toString(),
                        icon: Icons.favorite_outline_rounded,
                      ),
                    ],
                  );
                },
              );
            },
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(32.0),
                child: CircularProgressIndicator(color: Colors.white),
              ),
            ),
            error: (err, _) => Text(
              'Error loading stats: $err',
              style: GoogleFonts.inter(color: AppTheme.heartRed),
            ),
          ),
          const SizedBox(height: 32),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppTheme.darkGray,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.borderGray, width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, color: Colors.white, size: 20),
                    const SizedBox(width: 10),
                    Text(
                      'Admin Guidance & Guidelines',
                      style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: Colors.white, fontSize: 16),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '• Bans and verifications apply immediately.\n'
                  '• Mark resolved or invalid reports as "Dismissed".\n'
                  '• Remove chat rooms that violate community guidelines.\n'
                  '• Desktop view shows side-by-side moderation tools.',
                  style: GoogleFonts.inter(color: AppTheme.textSecondary, height: 1.6, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required IconData icon,
    bool isAlert = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.darkGray,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isAlert
              ? AppTheme.heartRed.withValues(alpha: 0.4)
              : AppTheme.borderGray,
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: GoogleFonts.inter(
                  color: AppTheme.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: isAlert
                      ? AppTheme.heartRed.withValues(alpha: 0.15)
                      : Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  icon,
                  color: isAlert ? AppTheme.heartRed : Colors.white,
                  size: 18,
                ),
              ),
            ],
          ),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ),
    );
  }

  // --- TAB 2: USER MANAGEMENT ---
  Widget _buildUsersTab() {
    final usersAsync = ref.watch(adminUsersStreamProvider);

    return Column(
      children: [
        // Search Header
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: TextField(
            controller: _userSearchController,
            style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Search users by name, email, or UID...',
              hintStyle: GoogleFonts.inter(color: AppTheme.textTertiary, fontSize: 14),
              prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.textSecondary, size: 20),
              suffixIcon: _userSearchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, color: AppTheme.textSecondary, size: 18),
                      onPressed: () {
                        setState(() {
                          _userSearchController.clear();
                          _userSearchQuery = '';
                        });
                      },
                    )
                  : null,
              filled: true,
              fillColor: AppTheme.darkGray,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppTheme.borderGray, width: 0.8),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppTheme.borderGray, width: 0.8),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Colors.white, width: 1.0),
              ),
            ),
            onChanged: (val) {
              setState(() {
                _userSearchQuery = val.trim().toLowerCase();
              });
            },
          ),
        ),
        Expanded(
          child: usersAsync.when(
            data: (snapshot) {
              var docs = snapshot.docs;
              if (_userSearchQuery.isNotEmpty) {
                docs = docs.where((d) {
                  final data = d.data();
                  final name = (data['name'] ?? data['displayName'] ?? '').toString().toLowerCase();
                  final email = (data['email'] ?? '').toString().toLowerCase();
                  final uid = d.id.toLowerCase();
                  return name.contains(_userSearchQuery) ||
                      email.contains(_userSearchQuery) ||
                      uid.contains(_userSearchQuery);
                }).toList();
              }

              if (docs.isEmpty) {
                return Center(
                  child: Text(
                    'No users found matching query.',
                    style: GoogleFonts.inter(color: AppTheme.textSecondary),
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                itemCount: docs.length,
                separatorBuilder: (_, index) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final doc = docs[index];
                  final data = doc.data();
                  final uid = doc.id;
                  final name = (data['name'] ?? data['displayName'] ?? 'Unnamed User').toString();
                  final email = (data['email'] ?? 'No email').toString();
                  final isBanned = data['is_banned'] == true ||
                      data['isBanned'] == true;
                  final isDeleted = data['is_deleted'] == true;
                  final isVerified = data['is_email_verified'] == true || data['isVerified'] == true;
                  final hasExplicitPfp = data.containsKey('profile_picture') ||
                      data.containsKey('profilePicture');
                  final pfp = (data['profile_picture'] ?? data['profilePicture'])?.toString().trim() ?? '';
                  final photos = (data['photos'] ?? data['profilePictures']) as List? ?? [];
                  final photoUrl = hasExplicitPfp
                      ? (pfp.isNotEmpty ? pfp : null)
                      : (photos.isNotEmpty && photos[0].toString().trim().isNotEmpty
                          ? photos[0].toString().trim()
                          : null);

                  return Container(
                    decoration: BoxDecoration(
                      color: AppTheme.darkGray,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isBanned
                            ? AppTheme.heartRed.withValues(alpha: 0.5)
                            : AppTheme.borderGray,
                        width: 0.8,
                      ),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      leading: CircleAvatar(
                        radius: 22,
                        backgroundColor: AppTheme.mediumGray,
                        backgroundImage: photoUrl != null
                            ? getUserImageProvider(photoUrl)
                            : null,
                        child: photoUrl == null
                            ? const Icon(Icons.person, color: AppTheme.textSecondary, size: 20)
                            : null,
                      ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                                fontSize: 15,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isVerified) ...[
                            const SizedBox(width: 6),
                            const Icon(Icons.verified, color: Colors.white, size: 16),
                          ],
                          if (isBanned) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.heartRed.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: AppTheme.heartRed.withValues(alpha: 0.4),
                                  width: 0.6,
                                ),
                              ),
                              child: Text(
                                'BANNED',
                                style: GoogleFonts.inter(
                                  color: AppTheme.heartRed,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ] else if (isDeleted) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.textTertiary.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: AppTheme.textTertiary.withValues(alpha: 0.4),
                                  width: 0.6,
                                ),
                              ),
                              child: Text(
                                'DELETED',
                                style: GoogleFonts.inter(
                                  color: AppTheme.textSecondary,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        '$email • UID: ${uid.substring(0, uid.length > 8 ? 8 : uid.length)}...',
                        style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 12),
                      ),
                      trailing: PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert, color: AppTheme.textSecondary),
                        color: AppTheme.darkGray,
                        surfaceTintColor: Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
                        ),
                        onSelected: (action) async {
                          final repo = ref.read(adminRepositoryProvider);
                          try {
                            if (action == 'toggle_ban') {
                              await repo.setBanStatus(uid, !isBanned);
                              if (context.mounted) {
                                AppFeedback.showSuccess(
                                  context,
                                  isBanned ? 'User unbanned' : 'User banned',
                                );
                              }
                            } else if (action == 'toggle_verify') {
                              await repo.setVerificationStatus(uid, !isVerified);
                              if (context.mounted) {
                                AppFeedback.showSuccess(
                                  context,
                                  isVerified
                                      ? 'Verification removed'
                                      : 'User verified',
                                );
                              }
                            }
                          } catch (e) {
                            if (context.mounted) {
                              AppFeedback.showError(
                                context,
                                'Action failed: $e',
                              );
                            }
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'toggle_verify',
                            child: Text(
                              isVerified ? 'Remove Verification' : 'Mark Verified',
                              style: GoogleFonts.inter(color: Colors.white, fontSize: 13.5),
                            ),
                          ),
                          if (!isDeleted || isBanned)
                            PopupMenuItem(
                              value: 'toggle_ban',
                              child: Text(
                                isBanned ? 'Unban User' : 'Ban User',
                                style: GoogleFonts.inter(
                                  color: isBanned ? Colors.white : AppTheme.heartRed,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
            loading: () => const Center(child: CircularProgressIndicator(color: Colors.white)),
            error: (err, _) => Center(
              child: Text(
                'Error loading users: $err',
                style: GoogleFonts.inter(color: AppTheme.heartRed),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // --- TAB 3: REPORTS & MODERATION ---
  Widget _buildReportsTab() {
    final reportsAsync = ref.watch(adminReportsStreamProvider);

    return reportsAsync.when(
      data: (snapshot) {
        final docs = snapshot.docs;
        if (docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle_outline_rounded, size: 52, color: Colors.white),
                const SizedBox(height: 12),
                Text(
                  'All clear!',
                  style: GoogleFonts.inter(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'There are no active reports pending review.',
                  style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 13),
                ),
              ],
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          separatorBuilder: (_, index) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data();
            final reportId = doc.id;
            final reason = data['reason'] ?? data['details'] ?? 'No reason provided';
            final reportedId = (data['reported_user_id'] ?? data['reportedUserId'] ?? data['targetUserId'] ?? 'Unknown').toString();
            final reporterId = (data['reporter_id'] ?? data['reporterId'] ?? 'Anonymous').toString();
            final status = (data['status'] ?? 'pending').toString();

            final time = tryParseLocalDateTime(
              data['timestamp'] ?? data['created_at'],
            );

            final isDismissed = status == 'dismissed';

            return Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.darkGray,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDismissed
                      ? AppTheme.borderGray
                      : AppTheme.heartRed.withValues(alpha: 0.4),
                  width: 0.8,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: isDismissed
                              ? AppTheme.mediumGray
                              : AppTheme.heartRed.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isDismissed
                                ? AppTheme.borderGray
                                : AppTheme.heartRed.withValues(alpha: 0.4),
                            width: 0.6,
                          ),
                        ),
                        child: Text(
                          status.toString().toUpperCase(),
                          style: GoogleFonts.inter(
                            color: isDismissed ? AppTheme.textSecondary : AppTheme.heartRed,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (time != null)
                        Text(
                          formatLocalDateTime(time),
                          style: GoogleFonts.inter(color: AppTheme.textTertiary, fontSize: 11),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Reason: $reason',
                    style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Reported User: $reportedId',
                    style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 12),
                  ),
                  Text(
                    'Reporter: $reporterId',
                    style: GoogleFonts.inter(color: AppTheme.textTertiary, fontSize: 12),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (!isDismissed)
                        OutlinedButton(
                          style: AppButtons.secondary(borderRadius: 10),
                          onPressed: () async {
                            final repo = ref.read(adminRepositoryProvider);
                            try {
                              await repo.updateReportStatus(reportId, 'dismissed');
                              if (context.mounted) {
                                AppFeedback.showSuccess(context, 'Report dismissed');
                              }
                            } catch (e) {
                              if (context.mounted) {
                                AppFeedback.showError(
                                  context,
                                  'Failed to dismiss report: $e',
                                );
                              }
                            }
                          },
                          child: const Text('Dismiss'),
                        ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: AppButtons.destructive(borderRadius: 10),
                        onPressed: () async {
                          final repo = ref.read(adminRepositoryProvider);
                          try {
                            await repo.setBanStatus(reportedId, true);
                            await repo.updateReportStatus(reportId, 'resolved_banned');
                            if (context.mounted) {
                              AppFeedback.showSuccess(context, 'Reported user banned');
                            }
                          } catch (e) {
                            if (context.mounted) {
                              AppFeedback.showError(
                                context,
                                'Failed to ban user: $e',
                              );
                            }
                          }
                        },
                        child: const Text('Ban User'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator(color: Colors.white)),
      error: (err, _) => Center(
        child: Text(
          'Error loading reports: $err',
          style: GoogleFonts.inter(color: AppTheme.heartRed),
        ),
      ),
    );
  }

  // --- TAB 4: PROXIMITY ROOMS OVERSIGHT ---
  Widget _buildProximityRoomsTab() {
    final roomsAsync = ref.watch(adminProximityRoomsStreamProvider);

    return roomsAsync.when(
      data: (snapshot) {
        final docs = snapshot.docs;
        if (docs.isEmpty) {
          return Center(
            child: Text(
              'No active proximity rooms.',
              style: GoogleFonts.inter(color: AppTheme.textSecondary),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          separatorBuilder: (_, index) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data();
            final roomId = doc.id;
            final name = data['name'] ?? data['title'] ?? 'Unnamed Room';
            final creatorId = (data['creator_id'] ?? data['creatorId'] ?? 'Unknown').toString();

            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.darkGray,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.borderGray, width: 0.8),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.forum_outlined, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: GoogleFonts.inter(fontWeight: FontWeight.w600, color: Colors.white, fontSize: 14.5),
                        ),
                        Text(
                          'Creator: $creatorId',
                          style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.heartRed),
                    tooltip: 'Delete Room',
                    onPressed: () async {
                      final confirmed = await AppDialogs.showConfirmDialog(
                        context: context,
                        title: 'Delete Room?',
                        content: 'Are you sure you want to permanently delete "$name"?',
                        confirmText: 'Delete',
                        isDestructive: true,
                      );

                      if (confirmed == true) {
                        final repo = ref.read(adminRepositoryProvider);
                        await repo.deleteProximityRoom(roomId);
                        if (context.mounted) {
                          AppFeedback.showSuccess(context, 'Room deleted successfully.');
                        }
                      }
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator(color: Colors.white)),
      error: (err, _) => Center(
        child: Text(
          'Error loading rooms: $err',
          style: GoogleFonts.inter(color: AppTheme.heartRed),
        ),
      ),
    );
  }
}
