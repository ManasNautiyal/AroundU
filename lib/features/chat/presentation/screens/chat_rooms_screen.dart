import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../safety/data/repositories/block_service.dart';
import '../../data/models/proximity_room_model.dart';
import '../../data/repositories/chat_repository.dart';
import '../../presentation/controllers/proximity_rooms_controller.dart';
import '../../presentation/widgets/chat_common_widgets.dart';
import '../../presentation/widgets/create_room_sheet.dart';
import '../../presentation/screens/local_room_screen.dart';
import '../../../connections/presentation/controllers/chat_indicators_provider.dart';
import '../../../connections/presentation/controllers/main_nav_controller.dart';

/// Dedicated section for nearby proximity chat rooms (Group Chats).
class ChatRoomsScreen extends ConsumerStatefulWidget {
  const ChatRoomsScreen({super.key});

  @override
  ConsumerState<ChatRoomsScreen> createState() => _ChatRoomsScreenState();
}

class _ChatRoomsScreenState extends ConsumerState<ChatRoomsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _highlightedNewRoomIds = <String>{};
  final Set<String> _processedRoomIds = <String>{};
  String _searchQuery = '';
  bool _showMobileSearch = false;
  String? _lastUserId;
  ProximityRoomModel? _selectedRoom;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildSearchField(EdgeInsetsGeometry padding) {
    return Padding(
      padding: padding,
      child: FTextField(
        control: .managed(
          controller: _searchController,
          onChange: (val) =>
              setState(() => _searchQuery = val.text.trim().toLowerCase()),
        ),
        hint: 'Search chat rooms...',
        prefixBuilder: (ctx, style, variants) => FTextField.prefixIconBuilder(
          ctx,
          style,
          variants,
          const Icon(FLucideIcons.search, size: 16),
        ),
        suffixBuilder: _searchQuery.isNotEmpty
            ? (_, _, _) => FButton.icon(
                variant: .ghost,
                size: .xs,
                semanticsLabel: 'Clear search',
                onPress: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
                child: Icon(
                  FLucideIcons.x,
                  size: 14,
                  color: AppTheme.textSecondaryColor(context),
                ),
              )
            : null,
      ),
    );
  }

  void _openCreateRoomSheet() {
    showAroundUModalSheet(
      context: context,
      maxWidth: 480,
      builder: (context) => const CreateRoomSheet(),
    );
  }

  void _handleRoomTap(ProximityRoomModel room, {bool isDesktop = false}) {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    setState(() {
      _highlightedNewRoomIds.remove(room.id);
      if (isDesktop) {
        _selectedRoom = room;
      }
    });
    if (currentUserId.isNotEmpty) {
      unawaited(
        ref
            .read(seenRoomsProvider(currentUserId).notifier)
            .markRoomsSeen([room.id]),
      );
    }
    if (!isDesktop) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => LocalRoomScreen(room: room)),
      );
    }
  }

  Future<void> _deleteRoom(ProximityRoomModel room) async {
    final confirm = await AppDialogs.showConfirmDialog(
      context: context,
      title: 'Delete Chat Room?',
      content: 'Are you sure you want to delete "${room.name}"?',
      cancelText: 'Cancel',
      confirmText: 'Delete',
      isDestructive: true,
    );
    if (confirm != true) return;
    await ref.read(chatRepositoryProvider).deleteProximityRoom(room.id);
    if (!mounted) return;
    ref.invalidate(proximityRoomsProvider);
    if (_selectedRoom?.id == room.id) {
      setState(() => _selectedRoom = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';
    if (_lastUserId != currentUserId) {
      _lastUserId = currentUserId;
      _highlightedNewRoomIds.clear();
      _processedRoomIds.clear();
      _selectedRoom = null;
    }

    final isActiveTab = ref.watch(mainNavTabProvider) == 2;
    final proximityRoomsAsync = ref.watch(proximityRoomsProvider);
    final blockedUsers = ref
            .watch(blockedUsersStreamProvider(currentUserId: currentUserId))
            .valueOrNull ??
        const <String>[];
    final rooms = filterUnblockedRooms(
      proximityRoomsAsync.valueOrNull ?? const <ProximityRoomModel>[],
      blockedUsers,
    );

    // Mark newly arrived rooms as highlighted and seen for this session only
    // while this tab is active, so the nav badge clears on open while each new
    // room keeps its dot until it is opened.
    final freshRoomIds = isActiveTab
        ? rooms
            .where(
              (r) =>
                  r.creatorId != currentUserId &&
                  !_processedRoomIds.contains(r.id),
            )
            .map((r) => r.id)
            .toList()
        : const <String>[];
    if (freshRoomIds.isNotEmpty) {
      _processedRoomIds.addAll(freshRoomIds);
      _highlightedNewRoomIds.addAll(freshRoomIds);
      if (currentUserId.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          unawaited(
            ref
                .read(seenRoomsProvider(currentUserId).notifier)
                .markRoomsSeen(freshRoomIds),
          );
        });
      }
    }

    final filteredRooms = _searchQuery.isEmpty
        ? rooms
        : rooms
            .where((r) => r.name.toLowerCase().contains(_searchQuery))
            .toList();

    final isDesktop = MediaQuery.sizeOf(context).width >= 768;

    Widget buildRoomsBody({required bool isDesktop}) {
      return proximityRoomsAsync.when(
        data: (_) => _buildRoomsList(
          filteredRooms,
          currentUserId,
          theme,
          isDesktop: isDesktop,
        ),
        error: (err, _) => ChatStreamErrorView(
          message: 'Couldn\'t load chat rooms right now.',
          onRetry: () => ref.invalidate(proximityRoomsProvider),
        ),
        loading: () => const AroundULoadingView(),
      );
    }

    if (isDesktop) {
      return AppTheme.ensureForuiTheme(
        context,
        FScaffold(
          scaffoldStyle: .delta(
            backgroundColor: AppTheme.scaffoldBackgroundColor(context),
          ),
          childPad: false,
          child: Row(
            children: [
              SizedBox(
                width: 360,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Group Chats',
                                  style: AppTheme.sora(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 20,
                                    color: AppTheme.textPrimaryColor(context),
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Chat rooms near you',
                                  style: AppTheme.sora(
                                    fontSize: 12.5,
                                    color: AppTheme.textSecondaryColor(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Tooltip(
                            message: 'Create Chat Room',
                            child: AroundUPressScale(
                              enableHaptics: true,
                              child: FButton.icon(
                                variant: .secondary,
                                size: .sm,
                                onPress: _openCreateRoomSheet,
                                child: const Icon(FLucideIcons.plus, size: 16),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _buildSearchField(
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    ),
                    const SizedBox(height: 6),
                    Divider(
                      color: AppTheme.borderColor(context),
                      height: 1,
                      thickness: 0.8,
                    ),
                    Expanded(child: buildRoomsBody(isDesktop: true)),
                  ],
                ),
              ),
              const VerticalDivider(
                color: AppTheme.borderGray,
                width: 1,
                thickness: 0.8,
              ),
              Expanded(child: _buildDesktopDetailPane(theme)),
            ],
          ),
        ),
      );
    }

    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        scaffoldStyle: .delta(
          backgroundColor: AppTheme.scaffoldBackgroundColor(context),
        ),
        childPad: false,
        header: FHeader(
          title: Text(
            'Group Chats',
            style: AppTheme.sora(
              fontWeight: FontWeight.w700,
              fontSize: 20,
              color: AppTheme.textPrimaryColor(context),
            ),
          ),
          suffixes: [
            Tooltip(
              message: _showMobileSearch ? 'Close search' : 'Search rooms',
              child: FHeaderAction(
                icon: Icon(
                  _showMobileSearch ? FLucideIcons.searchX : FLucideIcons.search,
                ),
                onPress: () {
                  setState(() {
                    _showMobileSearch = !_showMobileSearch;
                    if (!_showMobileSearch) {
                      _searchController.clear();
                      _searchQuery = '';
                    }
                  });
                },
              ),
            ),
            Tooltip(
              message: 'Create Chat Room',
              child: FHeaderAction(
                icon: const Icon(FLucideIcons.plus),
                onPress: _openCreateRoomSheet,
              ),
            ),
          ],
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              children: [
                if (_showMobileSearch)
                  _buildSearchField(
                    const EdgeInsets.fromLTRB(16, 4, 16, 6),
                  ),
                Expanded(child: buildRoomsBody(isDesktop: false)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopDetailPane(ThemeData theme) {
    if (_selectedRoom != null) {
      return LocalRoomScreen(
        key: ValueKey(_selectedRoom!.id),
        room: _selectedRoom!,
        isEmbedded: true,
        onClose: () {
          setState(() => _selectedRoom = null);
        },
      );
    }
    return ColoredBox(
      color: AppTheme.scaffoldBackgroundColor(context),
      child: const AroundUEmptyState(
        icon: FLucideIcons.messagesSquare,
        title: 'Group Chats',
        description:
            'Select a chat room or create a new one.',
      ),
    );
  }

  Widget _buildRoomsList(
    List<ProximityRoomModel> rooms,
    String currentUserId,
    ThemeData theme, {
    bool isDesktop = false,
  }) {
    if (rooms.isEmpty) {
      return AroundUEmptyState(
        icon: FLucideIcons.messagesSquare,
        title: _searchQuery.isEmpty
            ? 'No Chat Rooms Nearby'
            : 'No Rooms Matching "$_searchQuery"',
        description: _searchQuery.isEmpty
            ? 'No chat rooms near you right now. Create one to start.'
            : 'Try another search or create a new room.',
        action: AroundUPressScale(
          enableHaptics: true,
          child: FButton(
            variant: .primary,
            mainAxisSize: .min,
            prefix: const Icon(FLucideIcons.plus, size: 16),
            onPress: _openCreateRoomSheet,
            child: const Text('Create Chat Room'),
          ),
        ),
      );
    }

    final seenRoomIds = currentUserId.isEmpty
        ? const <String>{}
        : ref.watch(seenRoomsProvider(currentUserId));

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(proximityRoomsProvider),
      child: ListView.builder(
        padding: EdgeInsets.symmetric(
          horizontal: isDesktop ? 12 : 16,
          vertical: 12,
        ),
        itemCount: rooms.length,
        itemBuilder: (context, index) {
          final room = rooms[index];
          return _RoomCard(
            room: room,
            currentUserId: currentUserId,
            theme: theme,
            isSelected: isDesktop && _selectedRoom?.id == room.id,
            isNew: room.creatorId != currentUserId &&
                (_highlightedNewRoomIds.contains(room.id) ||
                    !seenRoomIds.contains(room.id)),
            onTap: () => _handleRoomTap(room, isDesktop: isDesktop),
            onDelete: room.creatorId == currentUserId
                ? () => _deleteRoom(room)
                : null,
          );
        },
      ),
    );
  }
}

class _RoomCard extends StatelessWidget {
  final ProximityRoomModel room;
  final String currentUserId;
  final ThemeData theme;
  final bool isSelected;
  final bool isNew;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  const _RoomCard({
    required this.room,
    required this.currentUserId,
    required this.theme,
    required this.isSelected,
    required this.isNew,
    required this.onTap,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final primary = AppTheme.textPrimaryColor(context);
    final secondary = AppTheme.textSecondaryColor(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AroundUPressScale(
        enableHaptics: true,
        pressedScale: 0.985,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: isSelected
                ? AppTheme.componentSurfaceColor(context)
                : AppTheme.cardBackgroundColor(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected
                  ? primary.withValues(alpha: 0.35)
                  : AppTheme.borderColor(context),
              width: isSelected ? 1.1 : 0.8,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: theme.brightness == Brightness.dark ? 0.22 : 0.05,
                ),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppTheme.borderColor(context),
                          width: 0.8,
                        ),
                      ),
                      child: Icon(
                        FLucideIcons.messagesSquare,
                        color: AppTheme.heartRed.withValues(alpha: 0.9),
                        size: 22,
                      ),
                    ),
                    if (isNew)
                      Positioned(
                        top: -3,
                        right: -3,
                        child: Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: AppTheme.heartRed,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppTheme.scaffoldBackgroundColor(context),
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              room.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.sora(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: primary,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                          if (isNew) ...[
                            const SizedBox(width: 8),
                            FBadge(
                              variant: .primary,
                              child: Text(
                                'NEW',
                                style: AppTheme.sora(
                                  color: AppTheme.scaffoldBackgroundColor(
                                    context,
                                  ),
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Icon(
                            FLucideIcons.mapPin,
                            size: 12.5,
                            color: secondary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'Chat room · ${room.radiusInMeters.round()}m radius',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.sora(
                                fontSize: 12.5,
                                color: secondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.heartRed.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                    border: Border.all(
                      color: AppTheme.heartRed.withValues(alpha: 0.28),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: AppTheme.heartRed,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Live',
                        style: AppTheme.sora(
                          color: AppTheme.heartRed,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onDelete != null) ...[
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Delete Room',
                    child: FButton.icon(
                      variant: .ghost,
                      size: .sm,
                      onPress: onDelete,
                      child: const Icon(
                        FLucideIcons.trash2,
                        size: 16,
                        color: AppTheme.errorRed,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
