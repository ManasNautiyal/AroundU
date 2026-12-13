import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/utils/date_time_utils.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../data/repositories/admin_repository.dart';
import '../controllers/admin_controller.dart';
import '../widgets/admin_user_profile_sheet.dart';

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
  String _reportStatusFilter = 'all';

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
                Flexible(
                  child: Text(
                    'Admin',
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: -0.3,
                    ),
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
            'Overview of platform accounts, reports, and proximity rooms.',
            style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 24),
          statsAsync.when(
            data: (stats) {
              return LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth > 760;
                  return GridView.count(
                    crossAxisCount: isWide ? 4 : 2,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: isWide ? 1.25 : 1.2,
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
                    Expanded(
                      child: Text(
                        'Admin Guidance & Guidelines',
                        style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: Colors.white, fontSize: 16),
                      ),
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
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
                  final profile = AdminUserProfile.fromMap(
                    doc.data(),
                    fallbackUid: doc.id,
                  );
                  final uid = profile.uid.isNotEmpty ? profile.uid : doc.id;
                  final name = profile.displayName;
                  final email = profile.email ?? 'No email';
                  final isBanned = profile.isBanned;
                  final isDeleted = profile.isDeleted;
                  final isVerified = profile.isEmailVerified;
                  final photoUrl = profile.profilePicture.isNotEmpty
                      ? profile.profilePicture
                      : null;

                  return Material(
                    color: AppTheme.darkGray,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: isBanned
                            ? AppTheme.heartRed.withValues(alpha: 0.5)
                            : AppTheme.borderGray,
                        width: 0.8,
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => showAdminUserProfileSheet(
                        context,
                        userId: uid,
                        initialProfile: profile,
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        leading: CircleAvatar(
                          radius: 22,
                          backgroundColor: AppTheme.mediumGray,
                          backgroundImage: photoUrl != null
                              ? getUserImageProvider(photoUrl)
                              : null,
                          child: photoUrl == null
                              ? const Icon(
                                  Icons.person,
                                  color: AppTheme.textSecondary,
                                  size: 20,
                                )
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
                              const Icon(
                                Icons.verified,
                                color: Colors.white,
                                size: 16,
                              ),
                            ],
                            if (isBanned) ...[
                              const SizedBox(width: 8),
                              _buildInlineBadge('BANNED', AppTheme.heartRed),
                            ] else if (isDeleted) ...[
                              const SizedBox(width: 8),
                              _buildInlineBadge(
                                'DELETED',
                                AppTheme.textSecondary,
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text(
                          '$email • UID: ${_shortId(uid)}',
                          style: GoogleFonts.inter(
                            color: AppTheme.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        trailing: PopupMenuButton<String>(
                          icon: const Icon(
                            Icons.more_vert,
                            color: AppTheme.textSecondary,
                          ),
                          color: AppTheme.darkGray,
                          surfaceTintColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(
                              color: AppTheme.borderGray,
                              width: 0.8,
                            ),
                          ),
                          onSelected: (action) async {
                            if (action == 'view_profile') {
                              showAdminUserProfileSheet(
                                context,
                                userId: uid,
                                initialProfile: profile,
                              );
                              return;
                            }
                            final repo = ref.read(adminRepositoryProvider);
                            try {
                              if (action == 'toggle_ban') {
                                await repo.setBanStatus(uid, !isBanned);
                                ref.invalidate(adminStatsProvider);
                                if (context.mounted) {
                                  AppFeedback.showSuccess(
                                    context,
                                    isBanned ? 'User unbanned' : 'User banned',
                                  );
                                }
                              } else if (action == 'toggle_verify') {
                                await repo.setVerificationStatus(
                                  uid,
                                  !isVerified,
                                );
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
                              value: 'view_profile',
                              child: Text(
                                'View Profile',
                                style: GoogleFonts.inter(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            PopupMenuItem(
                              value: 'toggle_verify',
                              child: Text(
                                isVerified
                                    ? 'Remove Verification'
                                    : 'Mark Verified',
                                style: GoogleFonts.inter(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            if (!isDeleted || isBanned)
                              PopupMenuItem(
                                value: 'toggle_ban',
                                child: Text(
                                  isBanned ? 'Unban User' : 'Ban User',
                                  style: GoogleFonts.inter(
                                    color: isBanned
                                        ? Colors.white
                                        : AppTheme.heartRed,
                                    fontSize: 13.5,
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
        final allDocs = snapshot.docs;
        if (allDocs.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.check_circle_outline_rounded,
                  size: 52,
                  color: Colors.white,
                ),
                const SizedBox(height: 12),
                Text(
                  'All clear!',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'There are no reports pending review.',
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          );
        }

        final pendingCount = allDocs
            .where((d) => _reportBucket(d.data()['status']) == 'pending')
            .length;
        final resolvedCount = allDocs
            .where((d) => _reportBucket(d.data()['status']) == 'resolved')
            .length;
        final dismissedCount = allDocs
            .where((d) => _reportBucket(d.data()['status']) == 'dismissed')
            .length;

        final filteredDocs = _reportStatusFilter == 'all'
            ? allDocs
            : allDocs
                .where(
                  (d) =>
                      _reportBucket(d.data()['status']) ==
                      _reportStatusFilter,
                )
                .toList();

        return Column(
          children: [
            _buildReportFilterBar(
              totalCount: allDocs.length,
              pendingCount: pendingCount,
              resolvedCount: resolvedCount,
              dismissedCount: dismissedCount,
            ),
            Expanded(
              child: filteredDocs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No $_reportStatusFilter reports found.',
                          style: GoogleFonts.inter(
                            color: AppTheme.textSecondary,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      itemCount: filteredDocs.length,
                      separatorBuilder: (_, index) =>
                          const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        return _buildReportCard(filteredDocs[index]);
                      },
                    ),
            ),
          ],
        );
      },
      loading: () =>
          const Center(child: CircularProgressIndicator(color: Colors.white)),
      error: (err, _) => Center(
        child: Text(
          'Error loading reports: $err',
          style: GoogleFonts.inter(color: AppTheme.heartRed),
        ),
      ),
    );
  }

  String _reportBucket(dynamic rawStatus) {
    final s = (rawStatus ?? 'pending').toString().trim().toLowerCase();
    if (s == 'dismissed') return 'dismissed';
    if (s == 'resolved' || s == 'resolved_banned') return 'resolved';
    return 'pending';
  }

  Widget _buildReportFilterBar({
    required int totalCount,
    required int pendingCount,
    required int resolvedCount,
    required int dismissedCount,
  }) {
    final filters = [
      (key: 'all', label: 'All ($totalCount)'),
      (key: 'pending', label: 'Pending ($pendingCount)'),
      (key: 'resolved', label: 'Resolved ($resolvedCount)'),
      (key: 'dismissed', label: 'Dismissed ($dismissedCount)'),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Row(
        children: filters.map((item) {
          final isSelected = _reportStatusFilter == item.key;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(item.label),
              selected: isSelected,
              showCheckmark: false,
              selectedColor: Colors.white,
              backgroundColor: AppTheme.darkGray,
              side: BorderSide(
                color: isSelected ? Colors.white : AppTheme.borderGray,
                width: 0.8,
              ),
              labelStyle: GoogleFonts.inter(
                color: isSelected ? AppTheme.black : AppTheme.textSecondary,
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              ),
              onSelected: (_) {
                setState(() {
                  _reportStatusFilter = item.key;
                });
              },
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildReportCard(AdminDocSnapshot doc) {
    final data = doc.data();
    final reportId = doc.id;
    final parsed = ParsedReportDetails.fromMap(data);

    final reportedId = (data['reported_user_id'] ??
            data['reportedUserId'] ??
            data['targetUserId'] ??
            '')
        .toString()
        .trim();
    final reporterId =
        (data['reporter_id'] ?? data['reporterId'] ?? '').toString().trim();

    final reportedUserMap = data['reported_user'];
    final reportedUser = reportedUserMap is Map
        ? AdminUserProfile.fromMap(
            Map<String, dynamic>.from(reportedUserMap),
            fallbackUid: reportedId,
          )
        : null;

    final reporterUserMap = data['reporter_user'];
    final reporterUser = reporterUserMap is Map
        ? AdminUserProfile.fromMap(
            Map<String, dynamic>.from(reporterUserMap),
            fallbackUid: reporterId,
          )
        : null;

    final status = (data['status'] ?? 'pending').toString().trim().toLowerCase();
    final time = tryParseLocalDateTime(
      data['timestamp'] ?? data['created_at'],
    );

    final statusStyle = _reportStatusStyle(status);
    final isActionable = status == 'pending' || status == 'reviewed';
    final canBanReportedUser = reportedId.isNotEmpty &&
        reportedId != 'Unknown' &&
        status != 'resolved_banned' &&
        !(reportedUser?.isBanned ?? false) &&
        !(reportedUser?.isDeleted ?? false) &&
        !(reportedUser?.isAdmin ?? false);
    final canResolveAlreadyBanned =
        isActionable && (reportedUser?.isBanned ?? false);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.darkGray,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: status == 'pending'
              ? AppTheme.heartRed.withValues(alpha: 0.4)
              : AppTheme.borderGray,
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildInlineBadge(statusStyle.label, statusStyle.color),
                  if (parsed.sourceLabel != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: AppTheme.borderGray,
                          width: 0.6,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _sourceIcon(parsed.sourceLabel!),
                            color: AppTheme.textSecondary,
                            size: 12,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Via ${parsed.sourceLabel}',
                            style: GoogleFonts.inter(
                              color: AppTheme.textSecondary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              if (time != null)
                Text(
                  formatLocalDateTime(time),
                  style: GoogleFonts.inter(
                    color: AppTheme.textTertiary,
                    fontSize: 11,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'REASON',
            style: GoogleFonts.inter(
              color: AppTheme.textTertiary,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            parsed.reason,
            style: GoogleFonts.inter(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.offBlack,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.borderGray, width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'EXPLANATION / DETAILS',
                  style: GoogleFonts.inter(
                    color: AppTheme.textTertiary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 6),
                if (parsed.hasExplanation)
                  SelectableText(
                    parsed.explanation,
                    style: GoogleFonts.inter(
                      color: AppTheme.textPrimary,
                      fontSize: 13.5,
                      height: 1.45,
                    ),
                  )
                else
                  Text(
                    'No additional explanation provided by the reporter.',
                    style: GoogleFonts.inter(
                      color: AppTheme.textTertiary,
                      fontSize: 12.5,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                if (parsed.matchId != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 13,
                        color: AppTheme.textTertiary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: SelectableText(
                          'Chat Match ID: ${parsed.matchId}',
                          style: GoogleFonts.inter(
                            color: AppTheme.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 26,
                          minHeight: 26,
                        ),
                        tooltip: 'Copy Match ID',
                        icon: const Icon(
                          Icons.copy_rounded,
                          size: 14,
                          color: AppTheme.textSecondary,
                        ),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: parsed.matchId!),
                          );
                          if (!mounted) return;
                          AppFeedback.showInfo(
                            context,
                            'Match ID copied to clipboard',
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final reportedTile = _buildReportUserTile(
                roleLabel: 'Reported User',
                uid: reportedId.isEmpty ? 'Unknown' : reportedId,
                profile: reportedUser,
                isReportedRole: true,
              );
              final reporterTile = _buildReportUserTile(
                roleLabel: 'Reporter',
                uid: reporterId.isEmpty ? 'Anonymous' : reporterId,
                profile: reporterUser,
                isReportedRole: false,
              );

              if (constraints.maxWidth >= 560) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: reportedTile),
                    const SizedBox(width: 10),
                    Expanded(child: reporterTile),
                  ],
                );
              }
              return Column(
                children: [
                  reportedTile,
                  const SizedBox(height: 8),
                  reporterTile,
                ],
              );
            },
          ),
          if (isActionable || canBanReportedUser) ...[
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (status == 'pending')
                  TextButton(
                    style: AppButtons.ghost(borderRadius: 10),
                    onPressed: () => _handleUpdateReportStatus(
                      reportId,
                      'reviewed',
                      'Report marked as reviewed',
                    ),
                    child: const Text('Mark Reviewed'),
                  ),
                if (isActionable)
                  OutlinedButton(
                    style: AppButtons.secondary(borderRadius: 10),
                    onPressed: () => _handleUpdateReportStatus(
                      reportId,
                      'dismissed',
                      'Report dismissed',
                    ),
                    child: const Text('Dismiss'),
                  ),
                if (canResolveAlreadyBanned)
                  FilledButton(
                    style: AppButtons.primary(borderRadius: 10),
                    onPressed: () => _handleUpdateReportStatus(
                      reportId,
                      'resolved_banned',
                      'Report resolved (user already banned)',
                    ),
                    child: const Text('Mark Resolved'),
                  )
                else if (canBanReportedUser)
                  FilledButton(
                    style: AppButtons.destructive(borderRadius: 10),
                    onPressed: () => _confirmAndBanReportedUser(
                      reportId: reportId,
                      reportedId: reportedId,
                      targetName: reportedUser?.displayName ?? 'this user',
                    ),
                    child: const Text('Ban User'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReportUserTile({
    required String roleLabel,
    required String uid,
    required AdminUserProfile? profile,
    required bool isReportedRole,
  }) {
    final canOpenProfile =
        uid.isNotEmpty && uid != 'Unknown' && uid != 'Anonymous';
    final displayName = profile?.displayName ??
        (canOpenProfile ? 'User ${_shortId(uid)}' : uid);
    final photoUrl =
        profile != null && profile.profilePicture.isNotEmpty
            ? profile.profilePicture
            : null;
    final accentColor =
        isReportedRole ? AppTheme.heartRed : AppTheme.infoBlue;

    final subtitleParts = <String>[
      if (profile?.age != null) '${profile!.age} yrs',
      if (profile?.email != null) profile!.email!,
      if (canOpenProfile) 'UID: ${_shortId(uid)}',
    ];

    return Material(
      color: AppTheme.offBlack,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isReportedRole && (profile?.isBanned == true)
              ? AppTheme.heartRed.withValues(alpha: 0.4)
              : AppTheme.borderGray,
          width: 0.8,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: canOpenProfile
            ? () => showAdminUserProfileSheet(
                  context,
                  userId: uid,
                  initialProfile: profile,
                  roleLabel: roleLabel,
                  isReportedRole: isReportedRole,
                )
            : null,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: AppTheme.mediumGray,
                backgroundImage:
                    photoUrl != null ? getUserImageProvider(photoUrl) : null,
                child: photoUrl == null
                    ? const Icon(
                        Icons.person_outline_rounded,
                        color: AppTheme.textSecondary,
                        size: 18,
                      )
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          roleLabel.toUpperCase(),
                          style: GoogleFonts.inter(
                            color: accentColor,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                        if (profile?.isBanned == true)
                          _buildInlineBadge('BANNED', AppTheme.heartRed)
                        else if (profile?.isDeleted == true)
                          _buildInlineBadge('DELETED', AppTheme.textSecondary),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                        if (profile?.isEmailVerified == true) ...[
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.verified,
                            color: Colors.white,
                            size: 13.5,
                          ),
                        ],
                      ],
                    ),
                    if (subtitleParts.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitleParts.join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          color: AppTheme.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (canOpenProfile) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.darkGray,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppTheme.borderGray,
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Profile',
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: AppTheme.textSecondary,
                        size: 15,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleUpdateReportStatus(
    String reportId,
    String status,
    String successMessage,
  ) async {
    final repo = ref.read(adminRepositoryProvider);
    try {
      await repo.updateReportStatus(reportId, status);
      ref.invalidate(adminStatsProvider);
      if (mounted) {
        AppFeedback.showSuccess(context, successMessage);
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showError(context, 'Failed to update report: $e');
      }
    }
  }

  Future<void> _confirmAndBanReportedUser({
    required String reportId,
    required String reportedId,
    required String targetName,
  }) async {
    final confirmed = await AppDialogs.showConfirmDialog(
      context: context,
      title: 'Ban $targetName?',
      content:
          'This will immediately revoke their sessions, ban their account, and mark this report resolved.',
      confirmText: 'Ban User',
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;

    final repo = ref.read(adminRepositoryProvider);
    try {
      await repo.setBanStatus(reportedId, true);
      await repo.updateReportStatus(reportId, 'resolved_banned');
      ref.invalidate(adminStatsProvider);
      if (mounted) {
        AppFeedback.showSuccess(context, '$targetName has been banned');
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showError(context, 'Failed to ban user: $e');
      }
    }
  }

  ({String label, Color color}) _reportStatusStyle(String status) {
    switch (status) {
      case 'dismissed':
        return (label: 'DISMISSED', color: AppTheme.textSecondary);
      case 'resolved':
        return (label: 'RESOLVED', color: Colors.white);
      case 'resolved_banned':
        return (label: 'RESOLVED • BANNED', color: Colors.white);
      case 'reviewed':
        return (label: 'REVIEWED', color: AppTheme.infoBlue);
      default:
        return (label: status.toUpperCase(), color: AppTheme.heartRed);
    }
  }

  IconData _sourceIcon(String sourceLabel) {
    switch (sourceLabel) {
      case 'Chat':
        return Icons.chat_bubble_outline_rounded;
      case 'Discovery Reel':
        return Icons.explore_outlined;
      case 'Profile':
      default:
        return Icons.person_outline_rounded;
    }
  }

  Widget _buildInlineBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: color.withValues(alpha: 0.4),
          width: 0.6,
        ),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  String _shortId(String id) {
    if (id.length <= 8) return id;
    return '${id.substring(0, 8)}...';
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
              'No proximity rooms.',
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
            final creatorId =
                (data['creator_id'] ?? data['creatorId'] ?? 'Unknown').toString();
            final creatorMap = data['creator_user'];
            final creatorUser = creatorMap is Map
                ? AdminUserProfile.fromMap(
                    Map<String, dynamic>.from(creatorMap),
                    fallbackUid: creatorId,
                  )
                : null;
            final canOpenCreator =
                creatorId.isNotEmpty && creatorId != 'Unknown';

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
                        const SizedBox(height: 2),
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: canOpenCreator
                              ? () => showAdminUserProfileSheet(
                                    context,
                                    userId: creatorId,
                                    initialProfile: creatorUser,
                                    roleLabel: 'Room Creator',
                                  )
                              : null,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  creatorUser != null
                                      ? 'Creator: ${creatorUser.displayName} (${_shortId(creatorId)})'
                                      : 'Creator: $creatorId',
                                  style: GoogleFonts.inter(
                                    color: canOpenCreator
                                        ? AppTheme.infoBlue
                                        : AppTheme.textSecondary,
                                    fontSize: 12,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (canOpenCreator) ...[
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 12,
                                  color: AppTheme.infoBlue,
                                ),
                              ],
                            ],
                          ),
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
                        ref.invalidate(adminStatsProvider);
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
