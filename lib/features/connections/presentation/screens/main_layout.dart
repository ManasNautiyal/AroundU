import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/widgets/image_helper.dart';
import '../../../admin/presentation/controllers/admin_controller.dart';
import '../../../admin/presentation/screens/admin_portal_screen.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../discovery/presentation/screens/radar_screen.dart';
import '../../../settings/presentation/screens/settings_screen.dart';
import '../../data/models/interaction_model.dart';
import '../../data/repositories/interaction_repository.dart';
import '../widgets/match_overlay.dart';
import 'inbox_screen.dart';

class MainLayout extends ConsumerStatefulWidget {
  const MainLayout({super.key});

  @override
  ConsumerState<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends ConsumerState<MainLayout> {
  int _currentIndex = 0;
  Set<String> _knownMatchIds = {};
  bool _isFirstMatchesLoad = true;

  final List<Widget> _baseTabs = const [
    RadarScreen(),
    InboxScreen(selectedTabOverride: 0),
    InboxScreen(selectedTabOverride: 1),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(authRepositoryProvider).currentUser;
    final isAdmin = ref.watch(isAdminProvider).value ?? false;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktop = screenWidth >= 768;

    // Listen for incoming mutual matches
    if (currentUser != null) {
      ref.listen<AsyncValue<List<MatchModel>>>(
        matchesStreamProvider(currentUserId: currentUser.uid),
        (previous, next) {
          final matches = next.valueOrNull ?? [];
          if (_isFirstMatchesLoad) {
            _knownMatchIds = matches.map((e) => e.id).toSet();
            _isFirstMatchesLoad = false;
          } else {
            final newMatches = matches
                .where((m) => !_knownMatchIds.contains(m.id))
                .toList();
            for (final m in newMatches) {
              _knownMatchIds.add(m.id);
              _handleNewMatch(m, currentUser.uid);
            }
          }
        },
      );
    }

    final allTabs = [
      ..._baseTabs,
      if (isAdmin) const AdminPortalScreen(),
    ];

    // Ensure index stays in valid range
    final activeIndex = _currentIndex.clamp(0, allTabs.length - 1);

    // ─────────────────────────────────────────────────────────────────────────
    // DESKTOP LAYOUT (Sidebar + Main Stage)
    // ─────────────────────────────────────────────────────────────────────────
    if (isDesktop) {
      return Scaffold(
        backgroundColor: const Color(0xFF0C0E14),
        body: Row(
          children: [
            // ── Left Navigation Sidebar ─────────────────────────────────────
            Container(
              width: 250,
              decoration: BoxDecoration(
                color: const Color(0xFF13161F),
                border: Border(
                  right: BorderSide(
                    color: Colors.white.withValues(alpha: 0.08),
                    width: 0.8,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Branding Header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 18),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.white.withValues(alpha: 0.15),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.asset(
                              'assets/logo/app_icon.png',
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) => const Icon(
                                Icons.radar_rounded,
                                color: Colors.black,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'AroundU',
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                              ),
                            ),
                            Row(
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(
                                    color: Colors.greenAccent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'Web Active',
                                  style: GoogleFonts.inter(
                                    color: Colors.white54,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  Divider(color: Colors.white.withValues(alpha: 0.06), height: 1),
                  const SizedBox(height: 10),

                  // 2. Navigation Items
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        _buildDesktopNavTile(
                          icon: Icons.explore_outlined,
                          activeIcon: Icons.explore_rounded,
                          label: 'Discover',
                          index: 0,
                        ),
                        _buildDesktopNavTile(
                          icon: Icons.chat_bubble_outline_rounded,
                          activeIcon: Icons.chat_bubble_rounded,
                          label: 'Messages',
                          index: 1,
                        ),
                        _buildDesktopNavTile(
                          icon: Icons.favorite_outline_rounded,
                          activeIcon: Icons.favorite_rounded,
                          label: 'Connections',
                          index: 2,
                        ),
                        _buildDesktopNavTile(
                          icon: Icons.person_outline_rounded,
                          activeIcon: Icons.person_rounded,
                          label: 'Settings',
                          index: 3,
                        ),
                        if (isAdmin) ...[
                          const SizedBox(height: 18),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            child: Text(
                              'MANAGEMENT',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Colors.white38,
                                letterSpacing: 1.1,
                              ),
                            ),
                          ),
                          _buildDesktopNavTile(
                            icon: Icons.admin_panel_settings_outlined,
                            activeIcon: Icons.admin_panel_settings_rounded,
                            label: 'Admin Portal',
                            index: 4,
                            isSpecial: true,
                          ),
                        ],
                      ],
                    ),
                  ),

                  // 3. User Profile Footer
                  _buildSidebarUserProfile(currentUser),
                ],
              ),
            ),

            // ── Main Content Stage ──────────────────────────────────────────
            Expanded(
              child: IndexedStack(
                index: activeIndex,
                children: allTabs,
              ),
            ),
          ],
        ),
      );
    }

    // ─────────────────────────────────────────────────────────────────────────
    // MOBILE LAYOUT (Full Screen + Bottom Navigation Bar)
    // ─────────────────────────────────────────────────────────────────────────
    return Scaffold(
      body: IndexedStack(index: activeIndex, children: _baseTabs),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(height: 0.5, color: Colors.white.withValues(alpha: 0.08)),
          NavigationBar(
            selectedIndex: activeIndex > 3 ? 3 : activeIndex,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
            onDestinationSelected: (index) {
              setState(() {
                _currentIndex = index;
              });
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore_rounded),
                label: 'Discover',
              ),
              NavigationDestination(
                icon: Icon(Icons.chat_bubble_outline_rounded),
                selectedIcon: Icon(Icons.chat_bubble_rounded),
                label: 'Chats',
              ),
              NavigationDestination(
                icon: Icon(Icons.favorite_outline_rounded),
                selectedIcon: Icon(Icons.favorite_rounded),
                label: 'Connections',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: 'Profile',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopNavTile({
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required int index,
    bool isSpecial = false,
  }) {
    final isSelected = _currentIndex == index;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: InkWell(
        onTap: () {
          setState(() {
            _currentIndex = index;
          });
        },
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: isSelected
                ? (isSpecial
                    ? const Color(0xFF6366F1).withValues(alpha: 0.18)
                    : Colors.white.withValues(alpha: 0.12))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: isSelected && isSpecial
                ? Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.4))
                : null,
          ),
          child: Row(
            children: [
              Icon(
                isSelected ? activeIcon : icon,
                size: 20,
                color: isSelected
                    ? (isSpecial ? const Color(0xFF818CF8) : Colors.white)
                    : Colors.white54,
              ),
              const SizedBox(width: 12),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected
                      ? (isSpecial ? const Color(0xFF818CF8) : Colors.white)
                      : Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSidebarUserProfile(User? currentUser) {
    final userModel = ref.watch(currentUserModelProvider).valueOrNull;
    final displayName = userModel != null && userModel.name.isNotEmpty
        ? userModel.name
        : (currentUser?.displayName ?? 'AroundU User');
    final photoUrl = userModel != null && userModel.profilePictures.isNotEmpty
        ? userModel.profilePictures[0]
        : currentUser?.photoURL;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1117),
        border: Border(
          top: BorderSide(
            color: Colors.white.withValues(alpha: 0.08),
            width: 0.8,
          ),
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: const Color(0xFF262B38),
            backgroundImage: photoUrl != null && photoUrl.isNotEmpty
                ? getUserImageProvider(photoUrl)
                : null,
            child: photoUrl == null || photoUrl.isEmpty
                ? const Icon(Icons.person, color: Colors.white54, size: 18)
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  displayName,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: Colors.white,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'Connected',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: Colors.white38,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleNewMatch(MatchModel match, String currentUserId) async {
    final otherUserId = match.userIds.firstWhere(
      (id) => id != currentUserId,
      orElse: () => '',
    );
    if (otherUserId.isEmpty) return;

    final userRepo = ref.read(userRepositoryProvider);
    final matchedUser = await userRepo.getUserProfile(otherUserId);

    if (matchedUser != null && mounted) {
      MatchOverlay.show(
        context: context,
        matchedUser: matchedUser,
        onSendMessage: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  ChatScreen(matchId: match.id, targetUser: matchedUser),
            ),
          );
        },
        onKeepLooking: () {},
      );
    }
  }
}
