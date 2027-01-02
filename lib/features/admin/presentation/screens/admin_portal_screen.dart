import 'package:material_ui/material_ui.dart';
import '../../../../core/widgets/bottom_padding.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import '../../../../core/utils/date_time_utils.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../data/repositories/admin_repository.dart';
import '../controllers/admin_controller.dart';
import '../widgets/admin_user_profile_sheet.dart';
import '../../../../core/utils/string_extensions.dart';
import '../../../../core/utils/number_format_utils.dart';

class AdminPortalScreen extends ConsumerStatefulWidget {
  const AdminPortalScreen({super.key});

  @override
  ConsumerState<AdminPortalScreen> createState() => _AdminPortalScreenState();
}

class _AdminPortalScreenState extends ConsumerState<AdminPortalScreen>
    with SingleTickerProviderStateMixin {
  late FTabController _tabController;
  final TextEditingController _userSearchController = TextEditingController();
  String _userSearchQuery = '';
  String _reportStatusFilter = 'all';
  final Set<String> _dismissedReportIds = <String>{};
  final Map<String, GlobalKey> _reportFilterKeys = <String, GlobalKey>{
    'all': GlobalKey(),
    'pending': GlobalKey(),
    'resolved': GlobalKey(),
  };

  @override
  void initState() {
    super.initState();
    _tabController = FTabController(length: 4, vsync: this);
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

    return AppTheme.ensureForuiTheme(
      context,
      isAdminAsync.when(
        data: (isAdmin) {
          if (!isAdmin) {
            return FScaffold(
              scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
              childPad: false,
              header: FHeader.nested(
                prefixes: [
                  FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
                ],
                title: const SizedBox.shrink(),
              ),
              child: const AroundUEmptyState(
                icon: FLucideIcons.shieldAlert,
                iconColor: AppTheme.heartRed,
                title: 'Access Denied',
                description:
                    'This management console is restricted to verified platform administrators only.',
              ),
            );
          }

          return FScaffold(
            scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
            childPad: false,
            header: FHeader.nested(
              key: const ValueKey('admin_portal_header'),
              titleAlignment: Alignment.centerLeft,
              prefixes: [
                FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
              ],
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppTheme.componentSurfaceColor(context),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppTheme.borderColor(context),
                        width: 0.8,
                      ),
                    ),
                    child: Icon(
                      FLucideIcons.shieldCheck,
                      color: AppTheme.textPrimaryColor(context),
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'Admin',
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.sora(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimaryColor(context),
                      ),
                    ),
                  ),
                ],
              ),
              suffixes: [
                Tooltip(
                  message: 'Refresh Stats',
                  child: FHeaderAction(
                    icon: Icon(
                      FLucideIcons.refreshCw,
                      color: AppTheme.textSecondaryColor(context),
                    ),
                    onPress: () {
                      ref.invalidate(adminStatsProvider);
                      ref.invalidate(adminReportsStreamProvider);
                      ref.invalidate(adminUsersStreamProvider);
                      ref.invalidate(adminProximityRoomsStreamProvider);
                    },
                  ),
                ),
              ],
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: FTabs(
                  expands: true,
                  scrollable: MediaQuery.sizeOf(context).width < 560,
                  control: .managed(controller: _tabController),
                  children: [
                    FTabEntry(
                      label: const Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          Icon(FLucideIcons.layoutDashboard, size: 15),
                          Text('Overview'),
                        ],
                      ),
                      child: _buildOverviewTab(),
                    ),
                    FTabEntry(
                      label: const Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          Icon(FLucideIcons.users, size: 15),
                          Text('Users'),
                        ],
                      ),
                      child: _buildUsersTab(),
                    ),
                    FTabEntry(
                      label: const Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          Icon(FLucideIcons.shield, size: 15),
                          Text('Reports'),
                        ],
                      ),
                      child: _buildReportsTab(),
                    ),
                    FTabEntry(
                      label: const Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          Icon(FLucideIcons.messagesSquare, size: 15),
                          Text('Rooms'),
                        ],
                      ),
                      child: _buildProximityRoomsTab(),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
        loading: () => FScaffold(
          scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
          childPad: false,
          header: FHeader.nested(
            prefixes: [
              FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
            ],
            title: const SizedBox.shrink(),
          ),
          child: const AroundULoadingView(),
        ),
        error: (err, _) => FScaffold(
          scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
          childPad: false,
          header: FHeader.nested(
            prefixes: [
              FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
            ],
            title: const SizedBox.shrink(),
          ),
          child: AroundUEmptyState(
            icon: FLucideIcons.circleAlert,
            iconColor: AppTheme.heartRed,
            title: 'Admin Validation Error',
            description: 'Could not check admin access. Please try again.',
          ),
        ),
      ),
    );
  }

  // --- TAB 1: OVERVIEW METRICS ---
  Widget _buildOverviewTab() {
    final statsAsync = ref.watch(adminStatsProvider);

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.all(24).copyWith(
        bottom: BottomPadding.of(context, minimum: 24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Platform Metrics',
            style: AppTheme.sora(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimaryColor(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Overview of accounts, reports, and rooms.',
            style: AppTheme.sora(
              color: AppTheme.textSecondaryColor(context),
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 24),
          statsAsync.when(
            data: (stats) {
              return LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth > 760;
                  return GridView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: isWide ? 4 : 2,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                      mainAxisExtent: 140,
                    ),
                    children: [
                      _buildMetricCard(
                        title: 'Total Users',
                        value: stats.totalUsers.humanizedCount(),
                        icon: FLucideIcons.users,
                      ),
                      _buildMetricCard(
                        title: 'Pending Reports',
                        value: stats.totalReports.humanizedCount(),
                        icon: FLucideIcons.shieldAlert,
                        isAlert: stats.totalReports > 0,
                      ),
                      _buildMetricCard(
                        title: 'Chat Rooms',
                        value: stats.activeProximityRooms.humanizedCount(),
                        icon: FLucideIcons.messagesSquare,
                      ),
                      _buildMetricCard(
                        title: 'Total Matches',
                        value: stats.totalMatches.humanizedCount(),
                        icon: FLucideIcons.heart,
                      ),
                    ],
                  );
                },
              );
            },
            loading: () => const Padding(
              padding: EdgeInsets.all(32.0),
              child: AroundULoadingView(),
            ),
            error: (err, _) => FAlert(
              variant: .destructive,
              title: Text('Could not load stats. Please try again.'),
            ),
          ),
          const SizedBox(height: 28),
          FCard(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        FLucideIcons.info,
                        color: AppTheme.infoBlue,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Admin Guidance & Guidelines',
                          style: AppTheme.sora(
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimaryColor(context),
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '• Bans and verifications apply immediately.\n'
                    '• Resolve actionable reports or dismiss invalid ones to clear the queue.\n'
                    '• Remove chat rooms that violate community guidelines.\n'
                    '• Desktop view shows side-by-side moderation tools.',
                    style: AppTheme.sora(
                      color: AppTheme.textSecondaryColor(context),
                      height: 1.6,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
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
        color: AppTheme.cardBackgroundColor(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(
          color: isAlert
              ? AppTheme.heartRed.withValues(alpha: 0.45)
              : AppTheme.borderColor(context),
          width: 0.9,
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
                  style: AppTheme.sora(
                    color: AppTheme.textSecondaryColor(context),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: isAlert
                      ? AppTheme.heartRed.withValues(alpha: 0.15)
                      : AppTheme.textPrimaryColor(context).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  icon,
                  color: isAlert ? AppTheme.heartRed : AppTheme.textPrimaryColor(context),
                  size: 16,
                ),
              ),
            ],
          ),
          Text(
            value,
            style: AppTheme.sora(
              fontSize: 28,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimaryColor(context),
              letterSpacing: -0.4,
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
          child: FTextField(
            control: .managed(
              controller: _userSearchController,
              onChange: (val) {
                setState(() {
                  _userSearchQuery = val.text.trim().toLowerCase();
                });
              },
            ),
            hint: 'Search by name, email, or UID',
            prefixBuilder: (ctx, style, variants) =>
                FTextField.prefixIconBuilder(
              ctx,
              style,
              variants,
              Icon(FLucideIcons.search, size: 17),
            ),
            suffixBuilder: _userSearchQuery.isNotEmpty
                ? (_, _, _) => FButton.icon(
                    variant: .ghost,
                    size: .xs,
                    semanticsLabel: 'Clear search',
                    onPress: () {
                      setState(() {
                        _userSearchController.clear();
                        _userSearchQuery = '';
                      });
                    },
                    child: Icon(
                      FLucideIcons.x,
                      color: AppTheme.textSecondaryColor(context),
                      size: 15,
                    ),
                  )
                : null,
          ),
        ),
        Expanded(
          child: usersAsync.when(
            data: (snapshot) {
              var docs = snapshot.docs;
              if (_userSearchQuery.isNotEmpty) {
                docs = docs.where((d) {
                  final data = d.data();
                  final name = (data['name'] ?? data['displayName'] ?? '')
                      .toString()
                      .toLowerCase();
                  final email = (data['email'] ?? '').toString().toLowerCase();
                  final uid = d.id.toLowerCase();
                  return name.contains(_userSearchQuery) ||
                      email.contains(_userSearchQuery) ||
                      uid.contains(_userSearchQuery);
                }).toList();
              }

              if (docs.isEmpty) {
                return const AroundUEmptyState(
                  icon: FLucideIcons.searchX,
                  title: 'No Users Found',
                  description: 'No users found matching query.',
                );
              }

              return ListView.separated(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  top: 8,
                  bottom: BottomPadding.of(context, minimum: 8),
                ),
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
                  final email = profile.email.orPlaceholder('No email');
                  final isBanned = profile.isBanned;
                  final isDeleted = profile.isDeleted;
                  final isVerified = profile.isEmailVerified;

                  return AroundUPressScale(
                    enableHaptics: true,
                    onTap: () => showAdminUserProfileSheet(
                      context,
                      userId: uid,
                      initialProfile: profile,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.cardBackgroundColor(context),
                        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                        border: Border.all(
                          color: isBanned
                              ? AppTheme.heartRed.withValues(alpha: 0.5)
                              : AppTheme.borderColor(context),
                          width: 0.9,
                        ),
                      ),
                      child: Row(
                        children: [
                          AroundUAvatar(
                            imageUrl: profile.profilePicture,
                            size: 44,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        name,
                                        style: AppTheme.sora(
                                          fontWeight: FontWeight.w600,
                                          color: AppTheme.textPrimaryColor(context),
                                          fontSize: 15,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (isBanned) ...[
                                      const SizedBox(width: 8),
                                      _buildInlineBadge(
                                        'Banned',
                                        AppTheme.heartRed,
                                      ),
                                    ] else if (isDeleted) ...[
                                      const SizedBox(width: 8),
                                      _buildInlineBadge(
                                        'Deleted',
                                        AppTheme.textSecondaryColor(context),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '$email • UID: ${_shortId(uid)}',
                                  style: AppTheme.sora(
                                    color: AppTheme.textSecondaryColor(context),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          FPopoverMenu.tiles(
                            menuAnchor: Alignment.topRight,
                            childAnchor: Alignment.bottomRight,
                            menuBuilder: (menuCtx, controller, _) => [
                              FTileGroup(
                                children: [
                                  FTile(
                                    prefix: Icon(
                                      FLucideIcons.userRound,
                                      size: 16,
                                      color: AppTheme.textPrimaryColor(context),
                                    ),
                                    title: Text(
                                      'View Profile',
                                      style: AppTheme.sora(
                                        color: AppTheme.textPrimaryColor(context),
                                        fontSize: 13.5,
                                      ),
                                    ),
                                    onPress: () {
                                      controller.hide();
                                      showAdminUserProfileSheet(
                                        context,
                                        userId: uid,
                                        initialProfile: profile,
                                      );
                                    },
                                  ),
                                  FTile(
                                    prefix: Icon(
                                      FLucideIcons.check,
                                      size: 16,
                                      color: AppTheme.textPrimaryColor(context),
                                    ),
                                    title: Text(
                                      isVerified
                                          ? 'Remove Verification'
                                          : 'Mark Verified',
                                      style: AppTheme.sora(
                                        color: AppTheme.textPrimaryColor(context),
                                        fontSize: 13.5,
                                      ),
                                    ),
                                    onPress: () async {
                                      controller.hide();
                                      final repo = ref.read(
                                        adminRepositoryProvider,
                                      );
                                      try {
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
                                      } catch (e) {
                                        if (context.mounted) {
                                          AppFeedback.showError(
                                            context,
                                            'Could not complete the action. Please try again.',
                                          );
                                        }
                                      }
                                    },
                                  ),
                                  if (!isDeleted || isBanned)
                                    FTile(
                                      variant: isBanned
                                          ? .primary
                                          : .destructive,
                                      prefix: Icon(
                                        FLucideIcons.ban,
                                        size: 16,
                                        color: isBanned
                                            ? AppTheme.textPrimaryColor(context)
                                            : AppTheme.heartRed,
                                      ),
                                      title: Text(
                                        isBanned ? 'Unban User' : 'Ban User',
                                        style: AppTheme.sora(
                                          color: isBanned
                                              ? AppTheme.textPrimaryColor(context)
                                              : AppTheme.heartRed,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      onPress: () async {
                                        controller.hide();
                                        final repo = ref.read(
                                          adminRepositoryProvider,
                                        );
                                        try {
                                          await repo.setBanStatus(
                                            uid,
                                            !isBanned,
                                          );
                                          ref.invalidate(adminStatsProvider);
                                          if (context.mounted) {
                                            AppFeedback.showSuccess(
                                              context,
                                              isBanned
                                                  ? 'User unbanned'
                                                  : 'User banned',
                                            );
                                          }
                                        } catch (e) {
                                          if (context.mounted) {
                                            AppFeedback.showError(
                                              context,
                                              'Could not complete the action. Please try again.',
                                            );
                                          }
                                        }
                                      },
                                    ),
                                ],
                              ),
                            ],
                            builder: (btnCtx, controller, _) => FButton.icon(
                              variant: .ghost,
                              size: .sm,
                              onPress: controller.toggle,
                              child: Icon(
                                FLucideIcons.ellipsisVertical,
                                color: AppTheme.textSecondaryColor(context),
                                size: 17,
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
            loading: () => const AroundULoadingView(),
            error: (err, _) => AroundUEmptyState(
              icon: FLucideIcons.circleAlert,
              iconColor: AppTheme.heartRed,
              title: 'Failed to Load Users',
              description: 'Could not load users. Please try again.',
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
        final allDocs = snapshot.docs
            .where(
              (d) =>
                  !_dismissedReportIds.contains(d.id) &&
                  _reportBucket(d.data()['status']) != 'dismissed',
            )
            .toList();
        if (allDocs.isEmpty) {
          return const AroundUEmptyState(
            icon: FLucideIcons.circleCheck,
            title: 'All clear',
            description: 'There are no reports pending review.',
          );
        }

        final pendingCount = allDocs
            .where((d) => _reportBucket(d.data()['status']) == 'pending')
            .length;
        final resolvedCount = allDocs
            .where((d) => _reportBucket(d.data()['status']) == 'resolved')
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
            ),
            Expanded(
              child: filteredDocs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No $_reportStatusFilter reports found.',
                          style: AppTheme.sora(
                            color: AppTheme.textSecondaryColor(context),
                            fontSize: 14,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        16,
                        4,
                        16,
                        BottomPadding.of(context, minimum: 20),
                      ),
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
      loading: () => const AroundULoadingView(),
      error: (err, _) => AroundUEmptyState(
        icon: FLucideIcons.circleAlert,
        iconColor: AppTheme.heartRed,
        title: 'Failed to Load Reports',
        description: 'Could not load reports. Please try again.',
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
  }) {
    final filters = [
      (key: 'all', label: 'All (${totalCount.humanizedCount()})'),
      (key: 'pending', label: 'Pending (${pendingCount.humanizedCount()})'),
      (key: 'resolved', label: 'Resolved (${resolvedCount.humanizedCount()})'),
    ];

    return ShaderMask(
      shaderCallback: (Rect bounds) {
        return const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: <double>[0.0, 0.78, 0.9, 1.0],
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Row(
        children: filters.map((item) {
          final isSelected = _reportStatusFilter == item.key;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: AroundUPressScale(
              key: _reportFilterKeys[item.key],
              enableHaptics: true,
              onTap: () {
                setState(() {
                  _reportStatusFilter = item.key;
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  final BuildContext? chipContext =
                      _reportFilterKeys[item.key]?.currentContext;
                  if (chipContext == null) return;
                  Scrollable.ensureVisible(
                    chipContext,
                    alignment: 0.5,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeInOut,
                  );
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppTheme.surfaceColor(context)
                      : AppTheme.componentSurfaceColor(context),
                  borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                  border: Border.all(
                    color: isSelected
                        ? AppTheme.textPrimaryColor(context)
                        : AppTheme.borderColor(context),
                    width: 0.8,
                  ),
                ),
                child: Text(
                  item.label,
                  style: AppTheme.sora(
                    color: isSelected
                        ? AppTheme.textPrimaryColor(context)
                        : AppTheme.textSecondaryColor(context),
                    fontSize: 12.5,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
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
        color: AppTheme.cardBackgroundColor(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(
          color: status == 'pending'
              ? AppTheme.heartRed.withValues(alpha: 0.45)
              : AppTheme.borderColor(context),
          width: 0.9,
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
                        color: AppTheme.textPrimaryColor(context)
                            .withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: AppTheme.borderColor(context),
                          width: 0.6,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _sourceIcon(parsed.sourceLabel!),
                            color: AppTheme.textSecondaryColor(context),
                            size: 12,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Via ${parsed.sourceLabel}',
                            style: AppTheme.sora(
                              color: AppTheme.textSecondaryColor(context),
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
                  style: AppTheme.sora(
                    color: AppTheme.textTertiaryColor(context),
                    fontSize: 11,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Reason',
            style: AppTheme.sora(
              color: AppTheme.textTertiaryColor(context),
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            parsed.reason,
            style: AppTheme.sora(
              color: AppTheme.textPrimaryColor(context),
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.componentSurfaceColor(context),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.borderColor(context), width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Explanation / details',
                  style: AppTheme.sora(
                    color: AppTheme.textTertiaryColor(context),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                if (parsed.hasExplanation)
                  SelectableText(
                    parsed.explanation,
                    style: AppTheme.sora(
                      color: AppTheme.textPrimaryColor(context),
                      fontSize: 13.5,
                      height: 1.45,
                    ),
                  )
                else
                  Text(
                    'No additional explanation provided by the reporter.',
                    style: AppTheme.sora(
                      color: AppTheme.textTertiaryColor(context),
                      fontSize: 12.5,
                    ),
                  ),
                if (parsed.matchId != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        FLucideIcons.messageSquare,
                        size: 13,
                        color: AppTheme.textTertiaryColor(context),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: SelectableText(
                          'Chat Match ID: ${parsed.matchId}',
                          style: AppTheme.sora(
                            color: AppTheme.textSecondaryColor(context),
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      Tooltip(
                        message: 'Copy Match ID',
                        child: FButton.icon(
                          variant: .ghost,
                          size: .xs,
                          onPress: () async {
                            await Clipboard.setData(
                              ClipboardData(text: parsed.matchId!),
                            );
                            if (!mounted) return;
                            AppFeedback.showInfo(
                              context,
                              'Match ID copied to clipboard',
                            );
                          },
                          child: Icon(
                            FLucideIcons.copy,
                            size: 14,
                            color: AppTheme.textSecondaryColor(context),
                          ),
                        ),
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
                  FButton(
                    variant: .ghost,
                    size: .sm,
                    mainAxisSize: .min,
                    onPress: () => _handleUpdateReportStatus(
                      reportId,
                      'reviewed',
                      'Report marked as reviewed',
                    ),
                    child: const Text('Mark reviewed'),
                  ),
                if (isActionable)
                  FButton(
                    variant: .outline,
                    size: .sm,
                    mainAxisSize: .min,
                    onPress: () => _handleUpdateReportStatus(
                      reportId,
                      'dismissed',
                      'Report dismissed',
                    ),
                    child: const Text('Dismiss'),
                  ),
                if (canResolveAlreadyBanned)
                  FButton(
                    variant: .primary,
                    size: .sm,
                    mainAxisSize: .min,
                    onPress: () => _handleUpdateReportStatus(
                      reportId,
                      'resolved_banned',
                      'Report resolved (user already banned)',
                    ),
                    child: const Text('Mark resolved'),
                  )
                else if (canBanReportedUser)
                  FButton(
                    variant: .destructive,
                    size: .sm,
                    mainAxisSize: .min,
                    onPress: () => _confirmAndBanReportedUser(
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
    final accentColor =
        isReportedRole ? AppTheme.heartRed : AppTheme.infoBlue;

    final subtitleParts = <String>[
      if (profile?.age != null) '${profile!.age} yrs',
      if (profile?.email != null) profile!.email!,
      if (canOpenProfile) 'UID: ${_shortId(uid)}',
    ];

    return AroundUPressScale(
      enableHaptics: canOpenProfile,
      onTap: canOpenProfile
          ? () => showAdminUserProfileSheet(
                context,
                userId: uid,
                initialProfile: profile,
                roleLabel: roleLabel,
                isReportedRole: isReportedRole,
              )
          : null,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppTheme.componentSurfaceColor(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isReportedRole && (profile?.isBanned == true)
                ? AppTheme.heartRed.withValues(alpha: 0.4)
                : AppTheme.borderColor(context),
            width: 0.8,
          ),
        ),
        child: Row(
          children: [
            AroundUAvatar(
              imageUrl: profile?.profilePicture ?? '',
              size: 40,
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
                        roleLabel,
                        style: AppTheme.sora(
                          color: accentColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (profile?.isBanned == true)
                        _buildInlineBadge('Banned', AppTheme.heartRed)
                      else if (profile?.isDeleted == true)
                        _buildInlineBadge(
                            'Deleted', AppTheme.textSecondaryColor(context)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.sora(
                      color: AppTheme.textPrimaryColor(context),
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  if (subtitleParts.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitleParts.join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.sora(
                        color: AppTheme.textSecondaryColor(context),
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
                  color: AppTheme.cardBackgroundColor(context),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppTheme.borderColor(context),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Profile',
                      style: AppTheme.sora(
                        color: AppTheme.textPrimaryColor(context),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      FLucideIcons.chevronRight,
                      color: AppTheme.textSecondaryColor(context),
                      size: 14,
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

  Future<void> _handleUpdateReportStatus(
    String reportId,
    String status,
    String successMessage,
  ) async {
    final repo = ref.read(adminRepositoryProvider);
    try {
      await repo.updateReportStatus(reportId, status);
      if (status == 'dismissed' && mounted) {
        setState(() => _dismissedReportIds.add(reportId));
      }
      ref.invalidate(adminStatsProvider);
      if (mounted) {
        AppFeedback.showSuccess(context, successMessage);
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showError(context, 'Could not update the report. Please try again.');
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
          'This will ban the account and close this report.',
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
        AppFeedback.showError(context, 'Could not update this user. Please try again.');
      }
    }
  }

  ({String label, Color color}) _reportStatusStyle(String status) {
    switch (status) {
      case 'dismissed':
        return (label: 'Dismissed', color: AppTheme.textSecondaryColor(context));
      case 'resolved':
        return (label: 'Resolved', color: AppTheme.textPrimaryColor(context));
      case 'resolved_banned':
        return (label: 'Resolved • Banned', color: AppTheme.textPrimaryColor(context));
      case 'reviewed':
        return (label: 'Reviewed', color: AppTheme.infoBlue);
      default:
        return (label: status, color: AppTheme.heartRed);
    }
  }

  IconData _sourceIcon(String sourceLabel) {
    switch (sourceLabel) {
      case 'Chat':
        return FLucideIcons.messageSquare;
      case 'Discovery Reel':
        return FLucideIcons.compass;
      case 'Profile':
      default:
        return FLucideIcons.userRound;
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
        style: AppTheme.sora(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w600,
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
          return const AroundUEmptyState(
            icon: FLucideIcons.messagesSquare,
            title: 'No Proximity Rooms',
            description: 'No proximity rooms.',
          );
        }

        return ListView.separated(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.all(16).copyWith(
            bottom: BottomPadding.of(context, minimum: 16),
          ),
          itemCount: docs.length,
          separatorBuilder: (_, index) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data();
            final roomId = doc.id;
            final name = data['name'] ?? data['title'] ?? 'Unnamed Room';
            final creatorId =
                (data['creator_id'] ?? data['creatorId'] ?? 'Unknown')
                    .toString();
            final creatorMap = data['creator_user'];
            final creatorUser = creatorMap is Map
                ? AdminUserProfile.fromMap(
                    Map<String, dynamic>.from(creatorMap),
                    fallbackUid: creatorId,
                  )
                : null;
            final canOpenCreator =
                creatorId.isNotEmpty && creatorId != 'Unknown';

            return FCard(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.textPrimaryColor(context)
                            .withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        FLucideIcons.messagesSquare,
                        color: AppTheme.textPrimaryColor(context),
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: AppTheme.sora(
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimaryColor(context),
                              fontSize: 14.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          AroundUPressScale(
                            enableHaptics: canOpenCreator,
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
                                    style: AppTheme.sora(
                                      color: canOpenCreator
                                          ? AppTheme.infoBlue
                                          : AppTheme.textSecondaryColor(context),
                                      fontSize: 12,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (canOpenCreator) ...[
                                  const SizedBox(width: 4),
                                  Icon(
                                    FLucideIcons.externalLink,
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
                    Tooltip(
                      message: 'Delete Room',
                      child: FButton.icon(
                        variant: .ghost,
                        size: .sm,
                        onPress: () async {
                          final confirmed = await AppDialogs.showConfirmDialog(
                            context: context,
                            title: 'Delete Room?',
                            content:
                                'Are you sure you want to permanently delete "$name"?',
                            confirmText: 'Delete',
                            isDestructive: true,
                          );

                          if (confirmed == true) {
                            final repo = ref.read(adminRepositoryProvider);
                            await repo.deleteProximityRoom(roomId);
                            ref.invalidate(adminStatsProvider);
                            if (context.mounted) {
                              AppFeedback.showSuccess(
                                context,
                                'Room deleted successfully.',
                              );
                            }
                          }
                        },
                        child: Icon(
                          FLucideIcons.trash2,
                          color: AppTheme.heartRed,
                          size: 18,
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
      loading: () => const AroundULoadingView(),
      error: (err, _) => AroundUEmptyState(
        icon: FLucideIcons.circleAlert,
        iconColor: AppTheme.heartRed,
        title: 'Failed to Load Rooms',
        description: 'Could not load rooms. Please try again.',
      ),
    );
  }
}

