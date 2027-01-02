import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/app_observers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../main.dart';
import '../../../admin/presentation/controllers/admin_controller.dart';
import '../../../admin/presentation/screens/admin_portal_screen.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../chat/presentation/controllers/proximity_rooms_controller.dart';
import '../../../chat/presentation/screens/chat_rooms_screen.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../discovery/presentation/controllers/discovery_providers.dart';
import '../../../discovery/presentation/screens/radar_screen.dart';
import '../../../safety/data/repositories/block_service.dart';
import '../../../settings/presentation/screens/settings_screen.dart';
import '../../data/models/interaction_model.dart';
import '../../data/repositories/interaction_repository.dart';
import '../controllers/chat_indicators_provider.dart';
import '../controllers/main_nav_controller.dart';
import '../widgets/match_overlay.dart';
import 'inbox_screen.dart';

export '../controllers/main_nav_controller.dart';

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
    ChatRoomsScreen(),
    InboxScreen(selectedTabOverride: 1),
    SettingsScreen(),
  ];

  late final List<ScrollController> _tabScrollControllers = List.generate(
    _baseTabs.length,
    (_) => ScrollController(),
  );

  @override
  void dispose() {
    for (final ScrollController controller in _tabScrollControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // Returning users whose location permission is already granted go straight
    // to MainLayout without passing through LocationPermissionScreen, so start
    // the location tracker here too. Without this their stored location was
    // never written and stayed NULL.
    ref.read(locationTrackerProvider).start();
  }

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
    if (currentUser != null &&
        !_hasLoadedBlockedIds &&
        blockedUsersAsync.hasValue) {
      _knownBlockedIds = blockedUsers.toSet();
      _hasLoadedBlockedIds = true;
    }

    // Unread Primary chats, incoming requests, and unseen newly-created rooms
    final rawMatches = currentUser != null
        ? (ref
                  .watch(matchesStreamProvider(currentUserId: currentUser.uid))
                  .valueOrNull ??
              [])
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
        ? countUnreadPrimaryChats(
            matches,
            currentUser.uid,
            hiddenChats: hiddenChats,
          )
        : 0;

    final rawRequests = currentUser != null
        ? (ref
                  .watch(
                    connectionRequestsStreamProvider(
                      currentUserId: currentUser.uid,
                    ),
                  )
                  .valueOrNull ??
              [])
        : [];
    final pendingCount = currentUser != null
        ? countIncomingRequests(
            filterUnblockedRequests(
              rawRequests.cast(),
              currentUser.uid,
              blockedUsers,
            ),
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

    final chatBadgeCount = unreadChatsCount + pendingCount;
    final roomsBadgeCount = unseenRoomsCount;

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
              _suppressedOverlayUntilByUserId[prevBlocked] = now.add(
                const Duration(seconds: 30),
              );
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
          final currentBlocked =
              ref
                  .read(
                    blockedUsersStreamProvider(currentUserId: currentUser.uid),
                  )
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
            _suppressedOverlayUntilByUserId.removeWhere(
              (_, until) => until.isBefore(now),
            );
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

    final allTabs = [..._baseTabs, if (isAdmin) const AdminPortalScreen()];

    final activeIndex = currentTabIndex.clamp(0, allTabs.length - 1);

    // ─────────────────────────────────────────────────────────────────────────
    // DESKTOP / TABLET LAYOUT (Minimal Icon-Only Obsidian Sidebar + Main Stage)
    // ─────────────────────────────────────────────────────────────────────────
    if (isDesktop) {
      const sidebarWidth = 76.0;
      final photoUrl = _resolveCurrentAvatarUrl(ref, currentUser);

      return Title(title: '${_tabTitle(activeIndex)} · AroundU', color: AppTheme.black, child: AppTheme.ensureForuiTheme(
        context,
        Focus(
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
                } else if (event.logicalKey == LogicalKeyboardKey.digit5) {
                  ref.read(mainNavTabProvider.notifier).setTab(4);
                  return KeyEventResult.handled;
                }
              }
            }
            return KeyEventResult.ignored;
          },
          child: FScaffold(
            childPad: false,
            sidebar: FSidebar(
              style: .delta(
                constraints: BoxConstraints.tightFor(width: sidebarWidth),
                decoration: DecorationDelta.value(
                  const BoxDecoration(
                    color: AppTheme.offBlack,
                    border: Border(
                      right: BorderSide(color: AppTheme.borderGray, width: 0.7),
                    ),
                  ),
                ),
                headerPadding: EdgeInsetsGeometryDelta.value(EdgeInsets.zero),
                contentPadding: EdgeInsetsGeometryDelta.value(
                  const EdgeInsets.symmetric(vertical: 4),
                ),
                footerPadding: EdgeInsetsGeometryDelta.value(EdgeInsets.zero),
              ),
              header: _buildBrandHeader(),
              footer: _SidebarMoreMenu(
                onSelectProfile: () =>
                    ref.read(mainNavTabProvider.notifier).setTab(4),
              ),
              children: [
                _SidebarNavRow(
                  label: 'Discover',
                  selected: activeIndex == 0,
                  onTap: () => ref.read(mainNavTabProvider.notifier).setTab(0),
                  iconBuilder: (selected) => Icon(
                    FLucideIcons.compass,
                    size: 20,
                    color: selected ? AppTheme.white : const Color(0xFFD4D4D8),
                  ),
                ),
                _SidebarNavRow(
                  label: 'Chats',
                  selected: activeIndex == 1,
                  onTap: () => ref.read(mainNavTabProvider.notifier).setTab(1),
                  iconBuilder: (selected) => _ChatNavIconWithBadge(
                    icon: FLucideIcons.messageCircle,
                    count: chatBadgeCount,
                    size: 20,
                    color: selected ? AppTheme.white : const Color(0xFFD4D4D8),
                  ),
                ),
                _SidebarNavRow(
                  label: 'Group Chats',
                  selected: activeIndex == 2,
                  onTap: () => ref.read(mainNavTabProvider.notifier).setTab(2),
                  iconBuilder: (selected) => _ChatNavIconWithBadge(
                    icon: FLucideIcons.messagesSquare,
                    count: roomsBadgeCount,
                    size: 20,
                    color: selected ? AppTheme.white : const Color(0xFFD4D4D8),
                  ),
                ),
                _SidebarNavRow(
                  label: 'Likes',
                  selected: activeIndex == 3,
                  onTap: () => ref.read(mainNavTabProvider.notifier).setTab(3),
                  iconBuilder: (selected) => Icon(
                    FLucideIcons.heart,
                    size: 20,
                    color: selected ? AppTheme.white : const Color(0xFFD4D4D8),
                  ),
                ),
                _SidebarNavRow(
                  label: 'Profile',
                  selected: activeIndex == 4,
                  onTap: () => ref.read(mainNavTabProvider.notifier).setTab(4),
                  iconBuilder: (selected) => AroundUAvatar(
                    imageUrl: photoUrl,
                    size: 24,
                    borderWidth: selected ? 1.8 : 1.0,
                    ringColor: selected ? AppTheme.white : AppTheme.borderLight,
                  ),
                ),
                if (isAdmin)
                  _SidebarNavRow(
                    label: 'Admin',
                    selected: activeIndex == 5,
                    onTap: () =>
                        ref.read(mainNavTabProvider.notifier).setTab(5),
                    iconBuilder: (selected) => Icon(
                      FLucideIcons.shieldCheck,
                      size: 20,
                      color: selected
                          ? AppTheme.white
                          : const Color(0xFFD4D4D8),
                    ),
                  ),
              ],
            ),
            child: IndexedStack(index: activeIndex, children: allTabs),
          ),
        ),
      ));
    }

    // ─────────────────────────────────────────────────────────────────────────
    // MOBILE LAYOUT (Custom bottom nav with icons + labels)
    // ─────────────────────────────────────────────────────────────────────────
    final mobileIndex = currentTabIndex.clamp(0, _baseTabs.length - 1);
    return Title(title: '${_tabTitle(mobileIndex)} · AroundU', color: AppTheme.black, child: AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        childPad: false,
        // The bar is part of a Column (not the FScaffold footer) so it always
        // stays a fixed strip at the bottom of the screen.
        child: Column(
          children: [
            Expanded(
              child: SafeArea(
                bottom: false,
                top: false,
                left: false,
                right: false,
                child: IndexedStack(
                  index: mobileIndex,
                  children: [
                    for (var i = 0; i < _baseTabs.length; i++)
                      PrimaryScrollController(
                        controller: _tabScrollControllers[i],
                        child: _baseTabs[i],
                      ),
                  ],
                ),
              ),
            ),
            _MobileBottomNavBar(
              currentIndex: mobileIndex,
              chatBadgeCount: chatBadgeCount,
              roomsBadgeCount: roomsBadgeCount,
              onTap: (index) {
                HapticFeedback.selectionClick();
                if (index == mobileIndex) {
                  final ScrollController controller =
                      _tabScrollControllers[index];
                  if (controller.hasClients && controller.offset > 0) {
                    controller.animateTo(
                      0,
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                    );
                  }
                  return;
                }
                ref.read(mainNavTabProvider.notifier).setTab(index);
              },
            ),
          ],
        ),
      ),
    ));
  }

  String _tabTitle(int index) {
    const List<String> titles = <String>[
      'Discover',
      'Chats',
      'Group Chats',
      'Likes',
      'Profile',
      'Admin',
    ];
    return index >= 0 && index < titles.length ? titles[index] : 'AroundU';
  }

  String _resolveCurrentAvatarUrl(WidgetRef ref, User? currentUser) {
    // Only the user's own chosen profile picture is ever shown — never an
    // OAuth provider photo or any default avatar as a fallback.
    final userModel = ref.watch(currentUserModelProvider).valueOrNull;
    return userModel?.profilePicture ?? '';
  }

  Widget _buildBrandHeader() {
    final logoIcon = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.asset(
        'assets/logo/app_icon.png',
        width: 28,
        height: 28,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox(
          width: 28,
          height: 28,
          child: Icon(FLucideIcons.radar, color: AppTheme.white, size: 16),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 24, 12, 24),
      child: Center(
        child: AroundUPressScale(
          onTap: () => ref.read(mainNavTabProvider.notifier).setTab(0),
          child: Semantics(label: 'AroundU', child: logoIcon),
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

class _ChatNavIconWithBadge extends StatelessWidget {
  final IconData icon;
  final int count;
  final double size;
  final Color? color;

  const _ChatNavIconWithBadge({
    required this.icon,
    required this.count,
    this.size = 21,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon, size: size, color: color),
        if (count > 0)
          Positioned(
            top: -5,
            right: -9,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
              decoration: BoxDecoration(
                color: AppTheme.heartRed,
                borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                border: Border.all(color: AppTheme.white, width: 1.5),
              ),
              child: Center(
                child: Text(
                  count > 99 ? '99+' : '$count',
                  style: AppTheme.sora(
                    color: AppTheme.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    height: 1.1,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SidebarNavRow extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget Function(bool selected) iconBuilder;

  const _SidebarNavRow({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.iconBuilder,
  });

  @override
  State<_SidebarNavRow> createState() => _SidebarNavRowState();
}

class _SidebarNavRowState extends State<_SidebarNavRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final rowContent = Semantics(
      label: widget.label,
      button: true,
      selected: widget.selected,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: AroundUPressScale(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              height: 44,
              decoration: BoxDecoration(
                color: _hovered
                    ? AppTheme.darkGray
                    : (widget.selected
                          ? AppTheme.textPrimaryColor(
                              context,
                            ).withValues(alpha: 0.06)
                          : Colors.transparent),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: widget.selected
                      ? AppTheme.textPrimaryColor(context).withValues(alpha: 0.08)
                      : Colors.transparent,
                  width: 0.8,
                ),
              ),
              child: Center(child: widget.iconBuilder(widget.selected)),
            ),
          ),
        ),
      ),
    );

    return FTooltip(
      tipAnchor: Alignment.centerLeft,
      childAnchor: Alignment.centerRight,
      tipBuilder: (_, _) => Text(widget.label),
      child: rowContent,
    );
  }
}

/// Minimal bottom "More" control anchored to the sidebar footer with a
/// popover menu for Profile, Undercover toggle, and Log Out.
class _SidebarMoreMenu extends ConsumerWidget {
  final VoidCallback onSelectProfile;

  const _SidebarMoreMenu({required this.onSelectProfile});

  Future<void> _toggleGhostMode(
    BuildContext context,
    WidgetRef ref,
    bool isGhostMode,
  ) async {
    final nextVal = !isGhostMode;
    ref.read(ghostModeControllerProvider.notifier).setGhostMode(nextVal);
    if (!context.mounted) return;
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
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final confirm = await AppDialogs.showConfirmDialog(
      context: context,
      title: 'Log Out',
      content: 'Are you sure you want to log out of AroundU?',
      cancelText: 'Cancel',
      confirmText: 'Log Out',
    );
    if (confirm == true) {
      try {
        await ref.read(authRepositoryProvider).signOut();
        rootNavigatorKey.currentState?.pushAndRemoveUntil(
          MaterialPageRoute(builder: (context) => const OnboardingRouter()),
          (route) => false,
        );
      } catch (e) {
        appLog('[MainLayout] Logout error: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGhostMode = ref.watch(ghostModeControllerProvider);

    return Padding(
      padding: const EdgeInsets.only(bottom: 16, top: 8),
      child: FPopoverMenu.tiles(
        menuAnchor: Alignment.bottomLeft,
        childAnchor: Alignment.topLeft,
        menuBuilder: (menuCtx, controller, _) => [
          FTileGroup(
            children: [
              FTile(
                prefix: const Icon(FLucideIcons.userRound, size: 16),
                title: const Text('Profile & Settings'),
                onPress: () {
                  controller.hide();
                  onSelectProfile();
                },
              ),
              FTile(
                prefix: Icon(
                  isGhostMode ? FLucideIcons.eye : FLucideIcons.eyeOff,
                  size: 16,
                  color: isGhostMode ? AppTheme.white : AppTheme.warningAmber,
                ),
                title: Text(
                  isGhostMode ? 'Turn Visible' : 'Go Undercover',
                  style: TextStyle(
                    color: isGhostMode ? AppTheme.white : AppTheme.warningAmber,
                  ),
                ),
                onPress: () {
                  controller.hide();
                  _toggleGhostMode(context, ref, isGhostMode);
                },
              ),
              FTile(
                variant: .destructive,
                prefix: const Icon(FLucideIcons.logOut, size: 16),
                title: const Text('Log Out'),
                onPress: () {
                  controller.hide();
                  _confirmLogout(context, ref);
                },
              ),
            ],
          ),
        ],
        builder: (btnCtx, controller, _) => _SidebarNavRow(
          label: 'More',
          selected: false,
          onTap: controller.toggle,
          iconBuilder: (_) => Icon(
            FLucideIcons.menu,
            size: 20,
            color: AppTheme.textSecondaryColor(btnCtx),
          ),
        ),
      ),
    );
  }
}

class _MobileBottomNavBar extends StatelessWidget {
  final int currentIndex;
  final int chatBadgeCount;
  final int roomsBadgeCount;
  final ValueChanged<int> onTap;

  const _MobileBottomNavBar({
    required this.currentIndex,
    required this.chatBadgeCount,
    required this.roomsBadgeCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final backgroundColor = isLight ? AppTheme.lightBackground : AppTheme.black;
    final borderColor = isLight ? AppTheme.lightBorder : AppTheme.borderGray;
    final activeColor = isLight ? AppTheme.lightTextPrimary : AppTheme.white;
    final inactiveColor = isLight
        ? AppTheme.lightTextTertiary
        : AppTheme.textSecondary;

    final items = [
      _MobileNavItemData(
        icon: FLucideIcons.compass,
        label: 'Discover',
        index: 0,
      ),
      _MobileNavItemData(
        icon: FLucideIcons.messageCircle,
        label: 'Chats',
        index: 1,
        badgeCount: chatBadgeCount,
      ),
      _MobileNavItemData(
        icon: FLucideIcons.messagesSquare,
        label: 'Group Chats',
        index: 2,
        badgeCount: roomsBadgeCount,
      ),
      _MobileNavItemData(
        icon: FLucideIcons.heart,
        label: 'Likes',
        index: 3,
      ),
      _MobileNavItemData(
        icon: FLucideIcons.userRound,
        label: 'Profile',
        index: 4,
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border(top: BorderSide(color: borderColor, width: 0.8)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: items.map((item) {
              final isSelected = currentIndex == item.index;
              return Expanded(
                child: _MobileNavItem(
                  item: item,
                  isSelected: isSelected,
                  activeColor: activeColor,
                  inactiveColor: inactiveColor,
                  onTap: () => onTap(item.index),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

class _MobileNavItemData {
  final IconData icon;
  final String label;
  final int index;
  final int? badgeCount;

  const _MobileNavItemData({
    required this.icon,
    required this.label,
    required this.index,
    this.badgeCount,
  });
}

class _MobileNavItem extends StatelessWidget {
  final _MobileNavItemData item;
  final bool isSelected;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  const _MobileNavItem({
    required this.item,
    required this.isSelected,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = isSelected ? activeColor : inactiveColor;
    final showBadge = item.badgeCount != null && item.badgeCount! > 0;

    return Semantics(
      label: item.label,
      button: true,
      selected: isSelected,
      child: AroundUPressScale(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(item.icon, size: 20, color: color),
                    if (showBadge)
                      Positioned(
                        top: -6,
                        right: -10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 18,
                            minHeight: 18,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.heartRed,
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusFull,
                            ),
                            border:
                                Border.all(color: AppTheme.white, width: 1.5),
                          ),
                          child: Center(
                            child: Text(
                              item.badgeCount! > 99
                                  ? '99+'
                                  : '${item.badgeCount!}',
                              style: AppTheme.sora(
                                color: AppTheme.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                height: 1.1,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppTheme.sora(
                  fontSize: 10.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: color,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
