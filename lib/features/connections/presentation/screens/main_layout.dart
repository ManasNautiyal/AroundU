import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../admin/presentation/controllers/admin_controller.dart';
import '../../../admin/presentation/screens/admin_portal_screen.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../chat/presentation/controllers/proximity_rooms_controller.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../discovery/presentation/controllers/discovery_providers.dart';
import '../../../discovery/presentation/screens/radar_screen.dart';
import '../../../safety/data/repositories/block_service.dart';
import '../../../settings/presentation/screens/settings_screen.dart';
import '../../data/models/interaction_model.dart';
import '../../data/repositories/interaction_repository.dart';
import '../controllers/chat_indicators_provider.dart';
import '../widgets/match_overlay.dart';
import 'inbox_screen.dart';
import '../../../../main.dart';

/// Shared active navigation tab index for [MainLayout] so child views (such
/// as empty radar states) can navigate directly to Chats/Rooms or Connections.
class MainNavTabController extends Notifier<int> {
  @override
  int build() => 0;

  void setTab(int index) {
    state = index;
  }
}

final mainNavTabProvider = NotifierProvider<MainNavTabController, int>(
  MainNavTabController.new,
);

class MainLayout extends ConsumerStatefulWidget {
  const MainLayout({super.key});

  @override
  ConsumerState<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends ConsumerState<MainLayout> {
  String? _lastMatchUserId;
  Set<String> _knownMatchIds = {};
  bool _isFirstMatchesLoad = true;
  DateTime _sessionStartedAt = DateTime.now();
  Set<String> _knownBlockedIds = {};
  bool _hasLoadedBlockedIds = false;
  final Map<String, DateTime> _suppressedOverlayUntilByUserId = {};

  final List<Widget> _baseTabs = const [
    RadarScreen(),
    InboxScreen(selectedTabOverride: 0),
    InboxScreen(selectedTabOverride: 1),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(authRepositoryProvider).currentUser;
    if (currentUser?.uid != _lastMatchUserId) {
      _lastMatchUserId = currentUser?.uid;
      _knownMatchIds = {};
      _isFirstMatchesLoad = true;
      _sessionStartedAt = DateTime.now();
      _knownBlockedIds = {};
      _hasLoadedBlockedIds = false;
      _suppressedOverlayUntilByUserId.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(mainNavTabProvider.notifier).setTab(0);
        }
      });
    }

    final currentTabIndex = ref.watch(mainNavTabProvider);

    final isAdmin = ref.watch(isAdminProvider).valueOrNull ?? false;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktop = screenWidth >= 768;

    final blockedUsersAsync = currentUser != null
        ? ref.watch(blockedUsersStreamProvider(currentUserId: currentUser.uid))
        : const AsyncValue<List<String>>.data(<String>[]);
    final blockedUsers = blockedUsersAsync.valueOrNull ?? <String>[];
    if (currentUser != null && !_hasLoadedBlockedIds && blockedUsersAsync.hasValue) {
      _knownBlockedIds = blockedUsers.toSet();
      _hasLoadedBlockedIds = true;
    }

    // Unread Primary chats, incoming requests, and unseen newly-created rooms
    final rawMatches = currentUser != null
        ? (ref.watch(matchesStreamProvider(currentUserId: currentUser.uid)).valueOrNull ?? [])
        : <MatchModel>[];
    final hiddenChats = currentUser != null
        ? ref.watch(hiddenChatsProvider(currentUser.uid))
        : const <String, DateTime>{};
    final matches = currentUser != null
        ? filterVisibleInboxMatches(
            rawMatches,
            currentUser.uid,
            blockedUsers,
            hiddenChats: hiddenChats,
          )
        : <MatchModel>[];
    final unreadChatsCount = currentUser != null
        ? countUnreadPrimaryChats(matches, currentUser.uid, hiddenChats: hiddenChats)
        : 0;

    final rawRequests = currentUser != null
        ? (ref.watch(connectionRequestsStreamProvider(currentUserId: currentUser.uid)).valueOrNull ?? [])
        : [];
    final pendingCount = currentUser != null
        ? countIncomingRequests(
            filterUnblockedRequests(rawRequests.cast(), currentUser.uid, blockedUsers),
            currentUser.uid,
          )
        : 0;

    final rawRooms = currentUser != null
        ? (ref.watch(proximityRoomsProvider).valueOrNull ?? const [])
        : const [];
    final seenRoomIds = currentUser != null
        ? ref.watch(seenRoomsProvider(currentUser.uid))
        : const <String>{};
    final unseenRoomsCount = currentUser != null
        ? countUnseenRooms(
            filterUnblockedRooms(rawRooms.cast(), blockedUsers),
            currentUserId: currentUser.uid,
            seenRoomIds: seenRoomIds,
          )
        : 0;

    final totalChatBadgeCount =
        unreadChatsCount + pendingCount + unseenRoomsCount;

    // Track unblocked peer IDs so restored pre-existing matches do not re-trigger MatchOverlay
    if (currentUser != null) {
      ref.listen<AsyncValue<List<String>>>(
        blockedUsersStreamProvider(currentUserId: currentUser.uid),
        (previous, next) {
          if (!next.hasValue) return;
          final currentSet = (next.valueOrNull ?? const <String>[]).toSet();
          if (!_hasLoadedBlockedIds) {
            _knownBlockedIds = currentSet;
            _hasLoadedBlockedIds = true;
            return;
          }
          final now = DateTime.now();
          for (final prevBlocked in _knownBlockedIds) {
            if (!currentSet.contains(prevBlocked)) {
              _suppressedOverlayUntilByUserId[prevBlocked] =
                  now.add(const Duration(seconds: 30));
            }
          }
          _knownBlockedIds = currentSet;
        },
      );
    }

    // Listen for incoming mutual matches
    if (currentUser != null) {
      ref.listen<AsyncValue<List<MatchModel>>>(
        matchesStreamProvider(currentUserId: currentUser.uid),
        (previous, next) {
          if (!next.hasValue) return;
          final currentBlocked = ref
                  .read(blockedUsersStreamProvider(currentUserId: currentUser.uid))
                  .valueOrNull ??
              const <String>[];
          final incomingMatches = (next.valueOrNull ?? []).where((m) {
            final otherId = m.otherUserId(currentUser.uid);
            return !currentBlocked.contains(otherId);
          }).toList();
          if (_isFirstMatchesLoad) {
            _knownMatchIds = incomingMatches.map((e) => e.id).toSet();
            _isFirstMatchesLoad = false;
          } else {
            final now = DateTime.now();
            _suppressedOverlayUntilByUserId.removeWhere((_, until) => until.isBefore(now));
            final newMatches = incomingMatches
                .where((m) => !_knownMatchIds.contains(m.id))
                .toList();
            for (final m in newMatches) {
              _knownMatchIds.add(m.id);
              final otherId = m.otherUserId(currentUser.uid);
              final suppressedUntil = _suppressedOverlayUntilByUserId[otherId];
              final isRecentlyUnblocked =
                  suppressedUntil != null && suppressedUntil.isAfter(now);
              final isPreExistingMatch = m.timestamp.isBefore(
                _sessionStartedAt.subtract(const Duration(minutes: 5)),
              );
              if (!isRecentlyUnblocked && !isPreExistingMatch) {
                _handleNewMatch(m, currentUser.uid);
              }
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
    final activeIndex = currentTabIndex.clamp(0, allTabs.length - 1);

    // ─────────────────────────────────────────────────────────────────────────
    // DESKTOP LAYOUT (Sidebar + Main Stage)
    // ─────────────────────────────────────────────────────────────────────────
    if (isDesktop) {
      final isCompact = screenWidth < 980;
      final sidebarWidth = isCompact ? 80.0 : 258.0;

      return Scaffold(
        backgroundColor: AppTheme.black,
        body: Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            if (!(ModalRoute.of(context)?.isCurrent ?? false)) {
              return KeyEventResult.ignored;
            }
            if (event is KeyDownEvent) {
              final focusScope = FocusManager.instance.primaryFocus;
              final isEditingText = focusScope?.context?.widget is EditableText;
              if (!isEditingText) {
                if (event.logicalKey == LogicalKeyboardKey.digit1) {
                  ref.read(mainNavTabProvider.notifier).setTab(0);
                  return KeyEventResult.handled;
                } else if (event.logicalKey == LogicalKeyboardKey.digit2) {
                  ref.read(mainNavTabProvider.notifier).setTab(1);
                  return KeyEventResult.handled;
                } else if (event.logicalKey == LogicalKeyboardKey.digit3) {
                  ref.read(mainNavTabProvider.notifier).setTab(2);
                  return KeyEventResult.handled;
                } else if (event.logicalKey == LogicalKeyboardKey.digit4) {
                  ref.read(mainNavTabProvider.notifier).setTab(3);
                  return KeyEventResult.handled;
                }
              }
            }
            return KeyEventResult.ignored;
          },
          child: Row(
            children: [
              // ── Left Navigation Sidebar ─────────────────────────────────────
              Container(
                width: sidebarWidth,
                decoration: const BoxDecoration(
                  color: AppTheme.offBlack,
                  border: Border(
                    right: BorderSide(
                      color: AppTheme.borderGray,
                      width: 0.8,
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Branding Header
                    _buildBrandHeader(isCompact: isCompact),

                    const SizedBox(height: 6),

                    // 2. Navigation Items
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 10 : 14,
                        ),
                        children: [
                          _SidebarNavTile(
                            icon: Icons.explore_outlined,
                            activeIcon: Icons.explore_rounded,
                            label: 'Discover',
                            index: 0,
                            isSelected: activeIndex == 0,
                            isCompact: isCompact,
                            onTap: () => ref.read(mainNavTabProvider.notifier).setTab(0),
                          ),
                          _SidebarNavTile(
                            icon: Icons.chat_bubble_outline_rounded,
                            activeIcon: Icons.chat_bubble_rounded,
                            label: 'Chats',
                            index: 1,
                            isSelected: activeIndex == 1,
                            isCompact: isCompact,
                            badgeCount: totalChatBadgeCount,
                            onTap: () => ref.read(mainNavTabProvider.notifier).setTab(1),
                          ),
                          _SidebarNavTile(
                            icon: Icons.favorite_outline_rounded,
                            activeIcon: Icons.favorite_rounded,
                            label: 'Connections',
                            index: 2,
                            isSelected: activeIndex == 2,
                            isCompact: isCompact,
                            onTap: () => ref.read(mainNavTabProvider.notifier).setTab(2),
                          ),
                          _SidebarNavTile(
                            icon: Icons.person_outline_rounded,
                            activeIcon: Icons.person_rounded,
                            label: 'Profile',
                            index: 3,
                            isSelected: activeIndex == 3,
                            isCompact: isCompact,
                            onTap: () => ref.read(mainNavTabProvider.notifier).setTab(3),
                          ),
                          if (isAdmin) ...[
                            const SizedBox(height: 18),
                            if (!isCompact)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 6,
                                ),
                                child: Text(
                                  'MANAGEMENT',
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textTertiary,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                              )
                            else
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Divider(
                                  color: Colors.white.withValues(alpha: 0.08),
                                  height: 1,
                                ),
                              ),
                            _SidebarNavTile(
                              icon: Icons.admin_panel_settings_outlined,
                              activeIcon: Icons.admin_panel_settings_rounded,
                              label: 'Admin',
                              index: 4,
                              isSelected: activeIndex == 4,
                              isCompact: isCompact,
                              isSpecial: true,
                              onTap: () => ref
                                  .read(mainNavTabProvider.notifier)
                                  .setTab(4),
                            ),
                          ],
                        ],
                      ),
                    ),

                    // 3. Floating User Profile Card
                    _SidebarUserProfileCard(
                      currentUser: currentUser,
                      isCompact: isCompact,
                      onSelectProfile: () =>
                          ref.read(mainNavTabProvider.notifier).setTab(3),
                    ),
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
        ),
      );
    }

    // ─────────────────────────────────────────────────────────────────────────
    // MOBILE LAYOUT (Full Screen + Bottom Navigation Bar)
    // ─────────────────────────────────────────────────────────────────────────
    // Clamp to _baseTabs length to prevent RangeError when resizing from desktop
    // with admin tab (index 4) to mobile viewport (H-16).
    final mobileIndex = currentTabIndex.clamp(0, _baseTabs.length - 1);
    return Scaffold(
      body: IndexedStack(index: mobileIndex, children: _baseTabs),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(height: 0.5, color: Colors.white.withValues(alpha: 0.08)),
          NavigationBar(
            selectedIndex: mobileIndex,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
            onDestinationSelected: (index) {
              ref.read(mainNavTabProvider.notifier).setTab(index);
            },
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore_rounded),
                label: 'Discover',
              ),
              NavigationDestination(
                icon: Badge.count(
                  count: totalChatBadgeCount,
                  isLabelVisible: totalChatBadgeCount > 0,
                  backgroundColor: AppTheme.heartRed,
                  textColor: Colors.white,
                  textStyle: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 10),
                  child: const Icon(Icons.chat_bubble_outline_rounded),
                ),
                selectedIcon: Badge.count(
                  count: totalChatBadgeCount,
                  isLabelVisible: totalChatBadgeCount > 0,
                  backgroundColor: AppTheme.heartRed,
                  textColor: Colors.white,
                  textStyle: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 10),
                  child: const Icon(Icons.chat_bubble_rounded),
                ),
                label: 'Chats',
              ),
              const NavigationDestination(
                icon: Icon(Icons.favorite_outline_rounded),
                selectedIcon: Icon(Icons.favorite_rounded),
                label: 'Connections',
              ),
              const NavigationDestination(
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

  Widget _buildBrandHeader({required bool isCompact}) {
    final logoWidget = Container(
      width: isCompact ? 40 : 38,
      height: isCompact ? 40 : 38,
      decoration: BoxDecoration(
        color: const Color(0xFF141414),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Image.asset(
          'assets/logo/app_icon.png',
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => const Icon(
            Icons.radar_rounded,
            color: Colors.white,
            size: 22,
          ),
        ),
      ),
    );

    if (isCompact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => ref.read(mainNavTabProvider.notifier).setTab(0),
              child: logoWidget,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 16),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => ref.read(mainNavTabProvider.notifier).setTab(0),
          child: Row(
            children: [
              logoWidget,
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'AroundU',
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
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

/// A modern, social-media inspired sidebar navigation tile with smooth hover effects,
/// active state indicators, and notification badges.
class _SidebarNavTile extends StatefulWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final int index;
  final bool isSelected;
  final bool isCompact;
  final int? badgeCount;
  final VoidCallback onTap;
  final bool isSpecial;

  const _SidebarNavTile({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.index,
    required this.isSelected,
    required this.isCompact,
    this.badgeCount,
    required this.onTap,
    this.isSpecial = false,
  });

  @override
  State<_SidebarNavTile> createState() => _SidebarNavTileState();
}

class _SidebarNavTileState extends State<_SidebarNavTile> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final tile = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: EdgeInsets.symmetric(
            horizontal: widget.isCompact ? 0 : 14,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: widget.isSelected
                ? AppTheme.darkGray
                : (_isHovered
                    ? AppTheme.mediumGray.withValues(alpha: 0.5)
                    : Colors.transparent),
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            border: widget.isSelected
                ? Border.all(
                    color: AppTheme.borderGray,
                    width: 0.8,
                  )
                : null,
          ),
          child: Row(
            mainAxisAlignment: widget.isCompact
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              // Icon with badge
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(
                    widget.isSelected ? widget.activeIcon : widget.icon,
                    size: 22,
                    color: widget.isSelected
                        ? AppTheme.white
                        : (_isHovered ? AppTheme.white : AppTheme.textSecondary),
                  ),
                  if (widget.badgeCount != null && widget.badgeCount! > 0)
                    Positioned(
                      top: -4,
                      right: -6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4.5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.heartRed,
                          borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 16,
                        ),
                        child: Center(
                          child: Text(
                            widget.badgeCount! > 99
                                ? '99+'
                                : '${widget.badgeCount}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (!widget.isCompact) ...[
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    widget.label,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: widget.isSelected
                          ? FontWeight.w600
                          : (_isHovered ? FontWeight.w500 : FontWeight.w400),
                      color: widget.isSelected
                          ? AppTheme.white
                          : (_isHovered ? AppTheme.white : AppTheme.textSecondary),
                      letterSpacing: -0.1,
                    ),
                  ),
                ),
                if (widget.index < 4) ...[
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 150),
                    opacity: widget.isSelected || _isHovered ? 0.9 : 0.45,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: widget.isSelected ? 0.12 : 0.05),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.1),
                          width: 0.6,
                        ),
                      ),
                      child: Text(
                        '${widget.index + 1}',
                        style: GoogleFonts.inter(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textTertiary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                if (widget.isSelected)
                  Container(
                    width: 3,
                    height: 14,
                    decoration: BoxDecoration(
                      color: AppTheme.white,
                      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );

    if (widget.isCompact) {
      return Tooltip(
        message: widget.label,
        waitDuration: const Duration(milliseconds: 300),
        child: tile,
      );
    }
    return tile;
  }
}

/// A floating, elevated user profile card at the bottom of the sidebar
/// with live status indicator and quick actions.
class _SidebarUserProfileCard extends ConsumerStatefulWidget {
  final User? currentUser;
  final bool isCompact;
  final VoidCallback onSelectProfile;

  const _SidebarUserProfileCard({
    required this.currentUser,
    required this.isCompact,
    required this.onSelectProfile,
  });

  @override
  ConsumerState<_SidebarUserProfileCard> createState() =>
      _SidebarUserProfileCardState();
}

class _SidebarUserProfileCardState
    extends ConsumerState<_SidebarUserProfileCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final userModel = ref.watch(currentUserModelProvider).valueOrNull;
    final isGhostMode = ref.watch(ghostModeControllerProvider);
    final displayName = userModel != null && userModel.name.isNotEmpty
        ? userModel.name
        : (widget.currentUser?.displayName ?? 'AroundU User');
    final photoUrl = userModel != null
        ? (userModel.profilePicture.isNotEmpty ? userModel.profilePicture : null)
        : widget.currentUser?.photoURL;

    final avatar = Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppTheme.borderGray,
              width: 1.0,
            ),
          ),
          child: ClipOval(
            child: photoUrl != null && photoUrl.isNotEmpty
                ? Image(
                    image: getUserImageProvider(photoUrl),
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => const Icon(
                      Icons.person,
                      color: AppTheme.textSecondary,
                      size: 20,
                    ),
                  )
                : const Icon(
                    Icons.person,
                    color: AppTheme.textSecondary,
                    size: 20,
                  ),
          ),
        ),
        if (isGhostMode)
          Positioned(
            bottom: 0,
            right: 0,
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: AppTheme.warningAmber,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.offBlack, width: 1.8),
              ),
            ),
          ),
      ],
    );

    if (widget.isCompact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Tooltip(
          message: '$displayName (${isGhostMode ? 'Undercover' : 'Visible'})',
          waitDuration: const Duration(milliseconds: 300),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: widget.onSelectProfile,
              child: Center(child: avatar),
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 14),
      decoration: BoxDecoration(
        color: _isHovered
            ? AppTheme.darkGray
            : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(
          color: _isHovered ? AppTheme.borderGray : Colors.transparent,
          width: 0.8,
        ),
      ),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: InkWell(
          onTap: widget.onSelectProfile,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                avatar,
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
                          letterSpacing: -0.1,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isGhostMode ? 'Undercover' : 'Visible',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w400,
                          color: isGhostMode
                              ? AppTheme.warningAmber
                              : AppTheme.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                Theme(
                  data: Theme.of(context).copyWith(
                    popupMenuTheme: PopupMenuThemeData(
                      color: const Color(0xFF161616),
                      surfaceTintColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.12),
                          width: 0.8,
                        ),
                      ),
                    ),
                  ),
                  child: PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      size: 20,
                      color: AppTheme.textSecondary,
                    ),
                    padding: EdgeInsets.zero,
                    tooltip: 'Account Options',
                    onSelected: (val) async {
                      if (val == 'profile') {
                        widget.onSelectProfile();
                      } else if (val == 'ghost') {
                        final nextVal = !isGhostMode;
                        ref
                            .read(ghostModeControllerProvider.notifier)
                            .setGhostMode(nextVal);
                        if (nextVal) {
                          AppFeedback.showInfo(
                            context,
                            'Undercover on. Your profile is hidden nearby.',
                          );
                        } else {
                          AppFeedback.showSuccess(
                            context,
                            'Undercover off. Your profile is now visible nearby.',
                          );
                        }
                      } else if (val == 'logout') {
                        final confirm = await AppDialogs.showConfirmDialog(
                          context: context,
                          title: 'Log Out',
                          content:
                              'Are you sure you want to log out of AroundU?',
                          cancelText: 'Cancel',
                          confirmText: 'Log Out',
                        );
                        if (confirm == true) {
                          try {
                            await ref.read(authRepositoryProvider).signOut();
                            rootNavigatorKey.currentState?.pushAndRemoveUntil(
                              MaterialPageRoute(
                                builder: (context) => const OnboardingRouter(),
                              ),
                              (route) => false,
                            );
                          } catch (e) {
                            appLog('[MainLayout] Logout error: $e');
                          }
                        }
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'profile',
                        child: Row(
                          children: [
                            const Icon(
                              Icons.person_outline_rounded,
                              size: 18,
                              color: Colors.white70,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'View Profile',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                color: Colors.white,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'ghost',
                        child: Row(
                          children: [
                            Icon(
                              isGhostMode
                                  ? Icons.visibility_rounded
                                  : Icons.visibility_off_rounded,
                              size: 18,
                              color: isGhostMode
                                  ? Colors.white
                                  : AppTheme.warningAmber,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              isGhostMode
                                  ? 'Turn Visible'
                                  : 'Go Undercover',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                color: isGhostMode
                                    ? Colors.white
                                    : AppTheme.warningAmber,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(height: 8),
                      PopupMenuItem(
                        value: 'logout',
                        child: Row(
                          children: [
                            const Icon(
                              Icons.logout_rounded,
                              size: 18,
                              color: Color(0xFFFF6B6B),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Log Out',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                color: const Color(0xFFFF6B6B),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
