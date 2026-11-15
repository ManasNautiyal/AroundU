import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../data/repositories/admin_repository.dart';
import '../controllers/admin_controller.dart';

const Color adminPrimary = Color(0xFF6366F1);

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
            backgroundColor: const Color(0xFF0F1115),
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
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.redAccent.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.shield_outlined, size: 56, color: Colors.redAccent),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Access Denied',
                      style: GoogleFonts.inter(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'This management console is restricted to verified platform administrators only.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white60, fontSize: 14, height: 1.5),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return Scaffold(
          backgroundColor: const Color(0xFF0F1115),
          appBar: AppBar(
            backgroundColor: const Color(0xFF161920),
            elevation: 0,
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: adminPrimary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.admin_panel_settings, color: adminPrimary, size: 22),
                ),
                const SizedBox(width: 12),
                Text(
                  'AroundU Admin Portal',
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                  ),
                  child: const Text(
                    'ADMIN',
                    style: TextStyle(color: Colors.amber, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh, color: Colors.white70),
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
              indicatorColor: adminPrimary,
              labelColor: adminPrimary,
              unselectedLabelColor: Colors.white60,
              labelStyle: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13),
              tabs: const [
                Tab(icon: Icon(Icons.dashboard_outlined, size: 20), text: 'Overview'),
                Tab(icon: Icon(Icons.people_outline, size: 20), text: 'Users'),
                Tab(icon: Icon(Icons.report_problem_outlined, size: 20), text: 'Reports'),
                Tab(icon: Icon(Icons.radar_outlined, size: 20), text: 'Rooms'),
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
        backgroundColor: Color(0xFF0F1115),
        body: Center(child: CircularProgressIndicator(color: adminPrimary)),
      ),
      error: (err, _) => Scaffold(
        backgroundColor: const Color(0xFF0F1115),
        body: Center(
          child: Text('Error validating admin rights: $err', style: const TextStyle(color: Colors.redAccent)),
        ),
      ),
    );
  }

  // --- TAB 1: OVERVIEW ---
  Widget _buildOverviewTab() {
    final statsAsync = ref.watch(adminStatsProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Platform Metrics',
            style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white),
          ),
          const SizedBox(height: 6),
          const Text(
            'Real-time overview of AroundU active accounts, reports, and engagement.',
            style: TextStyle(color: Colors.white60, fontSize: 14),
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
                        icon: Icons.group,
                        color: Colors.blueAccent,
                      ),
                      _buildMetricCard(
                        title: 'Pending Reports',
                        value: stats.totalReports.toString(),
                        icon: Icons.shield_outlined,
                        color: stats.totalReports > 0 ? Colors.orangeAccent : Colors.greenAccent,
                      ),
                      _buildMetricCard(
                        title: 'Proximity Rooms',
                        value: stats.activeProximityRooms.toString(),
                        icon: Icons.room_preferences,
                        color: Colors.purpleAccent,
                      ),
                      _buildMetricCard(
                        title: 'Total Matches',
                        value: stats.totalMatches.toString(),
                        icon: Icons.favorite,
                        color: Colors.pinkAccent,
                      ),
                    ],
                  );
                },
              );
            },
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(32.0),
                child: CircularProgressIndicator(color: adminPrimary),
              ),
            ),
            error: (err, _) => Text('Error loading stats: $err', style: const TextStyle(color: Colors.redAccent)),
          ),
          const SizedBox(height: 32),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF161920),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.info_outline, color: adminPrimary, size: 20),
                    const SizedBox(width: 10),
                    Text(
                      'Admin Guidance & Guidelines',
                      style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 16),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  '• User moderation actions (Bans / Verification) take effect in real time.\n'
                  '• Resolved or invalid user reports should be marked as "Dismissed".\n'
                  '• Proximity rooms can be pruned directly if their contents violate terms of service.\n'
                  '• Desktop view provides expanded side-by-side management tools.',
                  style: TextStyle(color: Colors.white70, height: 1.6, fontSize: 13),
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
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF161920),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: const TextStyle(color: Colors.white60, fontSize: 13, fontWeight: FontWeight.w500)),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 18),
              ),
            ],
          ),
          Text(
            value,
            style: GoogleFonts.inter(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white),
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
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Search users by name, email, or UID...',
              hintStyle: const TextStyle(color: Colors.white38),
              prefixIcon: const Icon(Icons.search, color: Colors.white60),
              suffixIcon: _userSearchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, color: Colors.white60),
                      onPressed: () {
                        setState(() {
                          _userSearchController.clear();
                          _userSearchQuery = '';
                        });
                      },
                    )
                  : null,
              filled: true,
              fillColor: const Color(0xFF161920),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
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
                return const Center(
                  child: Text('No users found matching query.', style: TextStyle(color: Colors.white60)),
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
                  final isBanned = data['isBanned'] == true;
                  final isVerified = data['isVerified'] == true;
                  final photos = data['profilePictures'] as List? ?? [];
                  final photoUrl = photos.isNotEmpty ? photos[0].toString() : null;

                  return Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF161920),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isBanned ? Colors.redAccent.withValues(alpha: 0.4) : Colors.white.withValues(alpha: 0.06),
                      ),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      leading: CircleAvatar(
                        radius: 24,
                        backgroundColor: const Color(0xFF262A34),
                        backgroundImage: photoUrl != null ? NetworkImage(photoUrl) : null,
                        child: photoUrl == null ? const Icon(Icons.person, color: Colors.white60) : null,
                      ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isVerified) ...[
                            const SizedBox(width: 6),
                            const Icon(Icons.verified, color: Colors.blueAccent, size: 16),
                          ],
                          if (isBanned) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.red.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text('BANNED', style: TextStyle(color: Colors.redAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        '$email • UID: ${uid.substring(0, uid.length > 8 ? 8 : uid.length)}...',
                        style: const TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                      trailing: PopupMenuButton<String>(
                        icon: const Icon(Icons.more_vert, color: Colors.white70),
                        color: const Color(0xFF1E222D),
                        onSelected: (action) async {
                          final repo = ref.read(adminRepositoryProvider);
                          if (action == 'toggle_ban') {
                            await repo.setBanStatus(uid, !isBanned);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(isBanned ? 'User unbanned' : 'User banned')),
                              );
                            }
                          } else if (action == 'toggle_verify') {
                            await repo.setVerificationStatus(uid, !isVerified);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(isVerified ? 'Verification removed' : 'User verified')),
                              );
                            }
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'toggle_verify',
                            child: Text(isVerified ? 'Remove Verification' : 'Mark Verified', style: const TextStyle(color: Colors.white)),
                          ),
                          PopupMenuItem(
                            value: 'toggle_ban',
                            child: Text(
                              isBanned ? 'Unban User' : 'Ban User',
                              style: TextStyle(color: isBanned ? Colors.greenAccent : Colors.redAccent),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
            loading: () => const Center(child: CircularProgressIndicator(color: adminPrimary)),
            error: (err, _) => Center(child: Text('Error loading users: $err', style: const TextStyle(color: Colors.redAccent))),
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
                const Icon(Icons.check_circle_outline, size: 56, color: Colors.greenAccent),
                const SizedBox(height: 12),
                Text('All clear!', style: GoogleFonts.inter(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('There are no active reports pending review.', style: TextStyle(color: Colors.white54)),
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
            final reportedId = data['reportedUserId'] ?? data['targetUserId'] ?? 'Unknown';
            final reporterId = data['reporterId'] ?? 'Anonymous';
            final status = data['status'] ?? 'pending';

            DateTime? time;
            if (data['timestamp'] is Timestamp) {
              time = (data['timestamp'] as Timestamp).toDate();
            }

            return Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF161920),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: status == 'dismissed' ? Colors.white.withValues(alpha: 0.04) : Colors.orangeAccent.withValues(alpha: 0.3),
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
                          color: status == 'dismissed' ? Colors.grey.withValues(alpha: 0.2) : Colors.orange.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          status.toString().toUpperCase(),
                          style: TextStyle(
                            color: status == 'dismissed' ? Colors.white54 : Colors.orangeAccent,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (time != null)
                        Text(
                          DateFormat.yMMMd().add_jm().format(time),
                          style: const TextStyle(color: Colors.white38, fontSize: 11),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('Reason: $reason', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14)),
                  const SizedBox(height: 6),
                  Text('Reported User: $reportedId', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                  Text('Reporter: $reporterId', style: const TextStyle(color: Colors.white38, fontSize: 12)),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (status != 'dismissed')
                        OutlinedButton(
                          onPressed: () async {
                            final repo = ref.read(adminRepositoryProvider);
                            await repo.updateReportStatus(reportId, 'dismissed');
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Report dismissed')));
                            }
                          },
                          child: const Text('Dismiss', style: TextStyle(color: Colors.white70)),
                        ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
                        onPressed: () async {
                          final repo = ref.read(adminRepositoryProvider);
                          await repo.setBanStatus(reportedId, true);
                          await repo.updateReportStatus(reportId, 'resolved_banned');
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Reported user banned')));
                          }
                        },
                        child: const Text('Ban User', style: TextStyle(color: Colors.white)),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator(color: adminPrimary)),
      error: (err, _) => Center(child: Text('Error loading reports: $err', style: const TextStyle(color: Colors.redAccent))),
    );
  }

  // --- TAB 4: PROXIMITY ROOMS OVERSIGHT ---
  Widget _buildProximityRoomsTab() {
    final roomsAsync = ref.watch(adminProximityRoomsStreamProvider);

    return roomsAsync.when(
      data: (snapshot) {
        final docs = snapshot.docs;
        if (docs.isEmpty) {
          return const Center(
            child: Text('No active proximity rooms.', style: TextStyle(color: Colors.white54)),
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
            final creatorId = data['creatorId'] ?? 'Unknown';

            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF161920),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.purple.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.forum_outlined, color: Colors.purpleAccent, size: 20),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                        Text('Creator: $creatorId', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                    tooltip: 'Delete Room',
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          backgroundColor: const Color(0xFF1E222D),
                          title: const Text('Delete Room?', style: TextStyle(color: Colors.white)),
                          content: Text('Are you sure you want to delete "$name"?', style: const TextStyle(color: Colors.white70)),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Delete', style: TextStyle(color: Colors.white)),
                            ),
                          ],
                        ),
                      );

                      if (confirmed == true) {
                        final repo = ref.read(adminRepositoryProvider);
                        await repo.deleteProximityRoom(roomId);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Room deleted')));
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
      loading: () => const Center(child: CircularProgressIndicator(color: adminPrimary)),
      error: (err, _) => Center(child: Text('Error loading rooms: $err', style: const TextStyle(color: Colors.redAccent))),
    );
  }
}
