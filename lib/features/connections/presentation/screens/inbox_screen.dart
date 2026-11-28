import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../discovery/data/models/nearby_user.dart';
import '../../../discovery/presentation/widgets/profile_detail_sheet.dart';
import '../../data/models/interaction_model.dart';
import '../../data/models/message_request_model.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../chat/presentation/screens/local_room_screen.dart';
import '../../../chat/presentation/widgets/chat_common_widgets.dart';
import '../../data/repositories/interaction_repository.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../discovery/presentation/controllers/user_providers.dart';
import '../../../chat/data/models/proximity_room_model.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../chat/data/repositories/chat_repository.dart';
import '../../../chat/presentation/controllers/proximity_rooms_controller.dart';
import '../../../chat/presentation/widgets/create_room_sheet.dart';
import '../../../chat/presentation/widgets/delete_chat_dialog.dart';
import '../../../safety/data/repositories/block_service.dart';
import '../controllers/chat_indicators_provider.dart';

/// Checks if a match with null `last_message` has at least one message in its
/// conversation (e.g., legacy matches created prior to `last_message` denormalization).
final chatHasStartedStreamProvider =
    StreamProvider.autoDispose.family<bool, String>((ref, matchId) {
  if (matchId.trim().isEmpty) return Stream.value(false);
  final SupabaseClient client;
  try {
    client = SupabaseConfig.client;
  } catch (_) {
    return Stream.value(false);
  }
  return Stream.fromFuture(() async {
    try {
      final rows = await client
          .from('messages')
          .select('id')
          .eq('match_id', matchId)
          .limit(1);
      return rows.isNotEmpty;
    } catch (_) {
      return false;
    }
  }());
});

class InboxScreen extends ConsumerStatefulWidget {
  final int? selectedTabOverride;

  const InboxScreen({super.key, this.selectedTabOverride});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  bool _showReceivedLikes = true;
  bool _showReceivedRequests = true;
  int _chatsSubTab = 0; // 0: Primary (1-on-1), 1: Chatrooms, 2: Requests
  String? _lastUserId;
  final Set<String> _highlightedNewRoomIds = <String>{};
  String? _selectedMatchId;
  UserModel? _selectedTargetUser;
  ProximityRoomModel? _selectedRoom;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _showMobileSearch = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildSearchField(EdgeInsetsGeometry padding) {
    return Padding(
      padding: padding,
      child: Container(
        height: 38,
        decoration: BoxDecoration(
          color: AppTheme.darkGray,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(color: AppTheme.borderGray, width: 0.8),
        ),
        child: TextField(
          controller: _searchController,
          onChanged: (val) =>
              setState(() => _searchQuery = val.trim().toLowerCase()),
          style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search chats & rooms...',
            hintStyle: GoogleFonts.inter(
              fontSize: 13,
              color: AppTheme.textTertiary,
            ),
            prefixIcon: const Icon(
              Icons.search_rounded,
              size: 18,
              color: AppTheme.textSecondary,
            ),
            suffixIcon: _searchQuery.isNotEmpty
                ? IconButton(
                    icon: const Icon(
                      Icons.clear_rounded,
                      size: 16,
                      color: AppTheme.textSecondary,
                    ),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                    },
                  )
                : null,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
          ),
        ),
      ),
    );
  }

  /// Determines if a conversation has started (at least one message sent).
  /// Mutual likes without any messages stay out of the Chats inbox until a
  /// message is sent (`lastMessage != null`, or existing row in `messages`).
  bool _hasChatStarted(MatchModel c) {
    if (c.lastMessage != null) return true;
    return ref.watch(chatHasStartedStreamProvider(c.id)).valueOrNull ?? false;
  }

  void _handleRequestAccepted(String matchId, UserModel targetUser) {
    final isDesktop = MediaQuery.sizeOf(context).width >= 768;
    setState(() {
      _chatsSubTab = 0; // Switch to Primary section
      if (isDesktop && matchId.isNotEmpty) {
        _selectedMatchId = matchId;
        _selectedTargetUser = targetUser;
      }
    });

    DefaultTabController.maybeOf(context)?.animateTo(0);

    if (!isDesktop && matchId.isNotEmpty) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            matchId: matchId,
            targetUser: targetUser,
          ),
        ),
      );
    }
  }

  Widget _buildSegmentButton({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    IconData? icon,
    bool showRedIndicator = false,
    Key? indicatorKey,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: isSelected ? AppTheme.darkGray : Colors.transparent,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm - 2),
              border: isSelected
                  ? Border.all(color: AppTheme.borderGray, width: 0.8)
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 14,
                    color: isSelected ? Colors.white : AppTheme.textSecondary,
                  ),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: isSelected ? Colors.white : AppTheme.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          if (showRedIndicator)
            Positioned(
              top: 2,
              right: 4,
              child: IgnorePointer(
                child: Container(
                  key: indicatorKey,
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: AppTheme.heartRed,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected ? AppTheme.darkGray : AppTheme.offBlack,
                      width: 1.2,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildChatsSegmentBar({
    required int primaryCount,
    required int roomsCount,
    required int requestsCount,
    required bool hasUnreadPrimary,
    required bool hasUnseenRooms,
    required bool hasIncomingRequests,
    required List<ProximityRoomModel> proximityRooms,
    required String currentUserId,
    required EdgeInsetsGeometry padding,
  }) {
    return Padding(
      padding: padding,
      child: Container(
        height: 36,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: AppTheme.offBlack,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(color: AppTheme.borderGray, width: 0.8),
        ),
        child: Row(
          children: [
            Expanded(
              child: _buildSegmentButton(
                label: 'Primary ($primaryCount)',
                isSelected: _chatsSubTab == 0,
                showRedIndicator: hasUnreadPrimary,
                indicatorKey: const ValueKey('chats_indicator_primary'),
                onTap: () => setState(() {
                  _chatsSubTab = 0;
                  _highlightedNewRoomIds.clear();
                }),
              ),
            ),
            Expanded(
              child: _buildSegmentButton(
                label: 'Rooms ($roomsCount)',
                isSelected: _chatsSubTab == 1,
                showRedIndicator: hasUnseenRooms,
                indicatorKey: const ValueKey('chats_indicator_rooms'),
                onTap: () {
                  final seenIds = currentUserId.isEmpty
                      ? const <String>{}
                      : ref.read(seenRoomsProvider(currentUserId));
                  final newlyOpened = proximityRooms
                      .where((r) =>
                          r.creatorId != currentUserId &&
                          !seenIds.contains(r.id))
                      .map((r) => r.id);
                  setState(() {
                    _chatsSubTab = 1;
                    _highlightedNewRoomIds.addAll(newlyOpened);
                  });
                  if (currentUserId.isNotEmpty) {
                    unawaited(
                      ref
                          .read(seenRoomsProvider(currentUserId).notifier)
                          .markRoomsSeen(proximityRooms.map((r) => r.id)),
                    );
                  }
                },
              ),
            ),
            Expanded(
              child: _buildSegmentButton(
                label: 'Requests ($requestsCount)',
                isSelected: _chatsSubTab == 2,
                showRedIndicator: hasIncomingRequests,
                indicatorKey: const ValueKey('chats_indicator_requests'),
                onTap: () => setState(() {
                  _chatsSubTab = 2;
                  _highlightedNewRoomIds.clear();
                }),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showProfileDetail(BuildContext context, UserModel user) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ProfileDetailSheet(userModel: user),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';
    if (_lastUserId != currentUserId) {
      _lastUserId = currentUserId;
      _highlightedNewRoomIds.clear();
    }
    final activeConnectionsAsync = ref.watch(
      matchesStreamProvider(currentUserId: currentUserId),
    );
    final pendingRequestsAsync = ref.watch(
      connectionRequestsStreamProvider(currentUserId: currentUserId),
    );
    final blockedUsers = ref.watch(
      blockedUsersStreamProvider(currentUserId: currentUserId),
    ).valueOrNull ?? const [];
    final hiddenChats = currentUserId.isEmpty
        ? const <String, DateTime>{}
        : ref.watch(hiddenChatsProvider(currentUserId));

    List<MatchModel> filterBlockedMatches(List<MatchModel> list) =>
        filterVisibleInboxMatches(
          list,
          currentUserId,
          blockedUsers,
          hiddenChats: hiddenChats,
        );

    List<MessageRequestModel> filterBlockedRequests(
      List<MessageRequestModel> list,
    ) =>
        filterUnblockedRequests(list, currentUserId, blockedUsers);

    List<InteractionModel> filterBlockedLikes(List<InteractionModel> list) {
      if (blockedUsers.isEmpty) return list;
      return list.where((l) {
        final otherId = l.senderId == currentUserId ? l.receiverId : l.senderId;
        return !blockedUsers.contains(otherId);
      }).toList();
    }

    List<ProximityRoomModel> filterBlockedRooms(List<ProximityRoomModel> list) =>
        filterUnblockedRooms(list, blockedUsers);

    final decoration = BoxDecoration(color: theme.scaffoldBackgroundColor);

    // If split navigation overrides the view, render only the specific tab list
    if (widget.selectedTabOverride != null) {
      if (widget.selectedTabOverride == 0) {
        final requests = filterBlockedRequests(pendingRequestsAsync.valueOrNull ?? []);
        final connections = filterBlockedMatches(activeConnectionsAsync.valueOrNull ?? []);
        final primaryChats = connections.where(_hasChatStarted).toList();
        final proximityRoomsAsync = ref.watch(proximityRoomsProvider);
        final List<ProximityRoomModel> proximityRooms =
            filterBlockedRooms(proximityRoomsAsync.valueOrNull ?? []);
        final seenRoomIds = currentUserId.isEmpty
            ? const <String>{}
            : ref.watch(seenRoomsProvider(currentUserId));
        final hasUnreadPrimary = countUnreadPrimaryChats(
              connections,
              currentUserId,
              hiddenChats: hiddenChats,
            ) >
            0;
        if (_selectedMatchId != null &&
            activeConnectionsAsync.hasValue &&
            !connections.any((m) => m.id == _selectedMatchId)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() {
                _selectedMatchId = null;
                _selectedTargetUser = null;
              });
            }
          });
        }
        final hasIncomingRequests =
            countIncomingRequests(requests, currentUserId) > 0;
        final hasUnseenRooms = countUnseenRooms(
              proximityRooms,
              currentUserId: currentUserId,
              seenRoomIds: seenRoomIds,
            ) >
            0;
        final isDesktop = MediaQuery.sizeOf(context).width >= 768;

        if (isDesktop) {
          return Scaffold(
            backgroundColor: AppTheme.black,
            body: Row(
              children: [
                // ── Left Conversation List Pane (width: 360) ──
                SizedBox(
                  width: 360,
                  child: Column(
                    children: [
                      // Pane Header
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: Row(
                          children: [
                            Text(
                              'Chats',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                fontSize: 20,
                                color: Colors.white,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                              tooltip: 'Create Chat Room',
                              color: AppTheme.textSecondary,
                              onPressed: () {
                                showModalBottomSheet(
                                  context: context,
                                  isScrollControlled: true,
                                  backgroundColor: Colors.transparent,
                                  builder: (context) => const CreateRoomSheet(),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      // Search bar
                      _buildSearchField(
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      ),
                      const SizedBox(height: 6),
                      // Segmented Tab Filter
                      _buildChatsSegmentBar(
                        primaryCount: primaryChats.length,
                        roomsCount: proximityRooms.length,
                        requestsCount: requests.length,
                        hasUnreadPrimary: hasUnreadPrimary,
                        hasUnseenRooms: hasUnseenRooms,
                        hasIncomingRequests: hasIncomingRequests,
                        proximityRooms: proximityRooms,
                        currentUserId: currentUserId,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16.0,
                          vertical: 4.0,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Divider(color: AppTheme.borderGray, height: 1, thickness: 0.8),
                      // List of Conversations
                      Expanded(
                        child: _chatsSubTab == 0
                            ? activeConnectionsAsync.when(
                                data: (connectionsList) => _buildPrimaryMessagesList(
                                  filterBlockedMatches(connectionsList),
                                  currentUserId,
                                  theme,
                                  isDesktop: true,
                                ),
                                error: (err, _) => ChatStreamErrorView(
                                  message: 'Couldn\'t load your chats right now.',
                                  onRetry: () => ref.invalidate(
                                    matchesStreamProvider(currentUserId: currentUserId),
                                  ),
                                ),
                                loading: () => const Center(child: CircularProgressIndicator()),
                              )
                            : _chatsSubTab == 1
                            ? proximityRoomsAsync.when(
                                data: (roomsList) => _buildProximityRoomsList(
                                  filterBlockedRooms(roomsList),
                                  theme,
                                  isDesktop: true,
                                ),
                                error: (err, _) => ChatStreamErrorView(
                                  message: 'Couldn\'t load chat rooms right now.',
                                  onRetry: () => ref.invalidate(proximityRoomsProvider),
                                ),
                                loading: () => const Center(child: CircularProgressIndicator()),
                              )
                            : pendingRequestsAsync.when(
                                data: (requestsList) => _buildRequestsList(
                                  filterBlockedRequests(requestsList),
                                  currentUserId,
                                  theme,
                                ),
                                error: (err, _) => _buildRequestsList(const [], currentUserId, theme),
                                loading: () => const Center(child: CircularProgressIndicator()),
                              ),
                      ),
                    ],
                  ),
                ),
                // ── Vertical Divider ──
                VerticalDivider(color: AppTheme.borderGray, width: 1, thickness: 0.8),
                // ── Right Main Chat Pane ──
                Expanded(
                  child: _buildDesktopDetailPane(theme),
                ),
              ],
            ),
          );
        }

        // Mobile / Small Window Layout
        return Scaffold(
          appBar: AppBar(
            title: Text(
              'Chats',
              style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 20),
            ),
            actions: [
              IconButton(
                icon: Icon(
                  _showMobileSearch ? Icons.search_off_rounded : Icons.search_rounded,
                ),
                tooltip: _showMobileSearch ? 'Close search' : 'Search chats',
                onPressed: () {
                  setState(() {
                    _showMobileSearch = !_showMobileSearch;
                    if (!_showMobileSearch) {
                      _searchController.clear();
                      _searchQuery = '';
                    }
                  });
                },
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline_rounded),
                tooltip: 'Create Chat Room',
                onPressed: () {
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (context) => const CreateRoomSheet(),
                  );
                },
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: Container(
            decoration: decoration,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: Column(
                  children: [
                if (_showMobileSearch)
                  _buildSearchField(
                    const EdgeInsets.fromLTRB(16, 4, 16, 6),
                  ),
                // Segmented subtabs
                _buildChatsSegmentBar(
                  primaryCount: primaryChats.length,
                  roomsCount: proximityRooms.length,
                  requestsCount: requests.length,
                  hasUnreadPrimary: hasUnreadPrimary,
                  hasUnseenRooms: hasUnseenRooms,
                  hasIncomingRequests: hasIncomingRequests,
                  proximityRooms: proximityRooms,
                  currentUserId: currentUserId,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 8.0,
                  ),
                ),

                // Tab Content
                Expanded(
                  child: _chatsSubTab == 0
                      ? activeConnectionsAsync.when(
                          data: (connectionsList) => _buildPrimaryMessagesList(
                            filterBlockedMatches(connectionsList),
                            currentUserId,
                            theme,
                          ),
                          error: (err, _) => ChatStreamErrorView(
                            message: 'Couldn\'t load your chats right now.',
                            onRetry: () => ref.invalidate(
                              matchesStreamProvider(currentUserId: currentUserId),
                            ),
                          ),
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                        )
                      : _chatsSubTab == 1
                      ? proximityRoomsAsync.when(
                          data: (roomsList) =>
                              _buildProximityRoomsList(filterBlockedRooms(roomsList), theme),
                          error: (err, _) => ChatStreamErrorView(
                            message: 'Couldn\'t load chat rooms right now.',
                            onRetry: () => ref.invalidate(proximityRoomsProvider),
                          ),
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                        )
                      : pendingRequestsAsync.when(
                          data: (requestsList) =>
                              _buildRequestsList(filterBlockedRequests(requestsList), currentUserId, theme),
                          error: (err, _) =>
                              _buildRequestsList(const [], currentUserId, theme),
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
      } else {
        final receivedLikesAsync = ref.watch(
          receivedLikesStreamProvider(currentUserId: currentUserId),
        );
        final sentLikesAsync = ref.watch(
          sentLikesStreamProvider(currentUserId: currentUserId),
        );

        return Scaffold(
          appBar: AppBar(
            title: Text(
              'Likes',
              style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 20),
            ),
          ),
          body: Container(
            decoration: decoration,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: Column(
                  children: [
                // Segmented filter
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 8.0,
                  ),
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: AppTheme.offBlack,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      border: Border.all(color: AppTheme.borderGray, width: 0.8),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildSegmentButton(
                            label: 'Received (${filterBlockedLikes(receivedLikesAsync.valueOrNull ?? []).length})',
                            isSelected: _showReceivedLikes,
                            onTap: () => setState(() => _showReceivedLikes = true),
                          ),
                        ),
                        Expanded(
                          child: _buildSegmentButton(
                            label: 'Sent (${filterBlockedLikes(sentLikesAsync.valueOrNull ?? []).length})',
                            isSelected: !_showReceivedLikes,
                            onTap: () => setState(() => _showReceivedLikes = false),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Tab Content
                Expanded(
                  child: _showReceivedLikes
                      ? receivedLikesAsync.when(
                          data: (likes) => _buildReceivedLikesList(
                            filterBlockedLikes(likes),
                            currentUserId,
                            theme,
                          ),
                          error: (err, _) =>
                              Center(child: Text('We couldn\'t load your likes. Pull down to try again.')),
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                        )
                      : sentLikesAsync.when(
                          data: (likes) =>
                              _buildSentLikesList(filterBlockedLikes(likes), currentUserId, theme),
                          error: (err, _) => Center(
                            child: Text('We couldn\'t load your sent likes. Pull down to try again.'),
                          ),
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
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

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            'Inbox',
            style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 20),
          ),
          bottom: TabBar(
            labelColor: theme.colorScheme.primary,
            unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
            labelStyle: GoogleFonts.inter(
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
            unselectedLabelStyle: GoogleFonts.inter(
              fontWeight: FontWeight.w500,
              fontSize: 14,
            ),
            indicatorColor: theme.colorScheme.primary,
            tabs: [
              Tab(
                text: activeConnectionsAsync.when(
                  data: (list) =>
                      'Messages (${filterBlockedMatches(list).where(_hasChatStarted).length})',
                  error: (err, stack) => 'Messages (0)',
                  loading: () => 'Messages (...)',
                ),
              ),
              Tab(
                text: pendingRequestsAsync.when(
                  data: (list) => 'Requests (${filterBlockedRequests(list).length})',
                  error: (err, stack) => 'Requests (0)',
                  loading: () => 'Requests (...)',
                ),
              ),
            ],
          ),
        ),
        body: Container(
          decoration: decoration,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: TabBarView(
                children: [
                  // Messages Tab: List of active connections
                  activeConnectionsAsync.when(
                    data: (connections) =>
                        _buildMessagesList(filterBlockedMatches(connections), currentUserId, theme),
                    error: (err, _) => ChatStreamErrorView(
                      message: 'Couldn\'t load your messages right now.',
                      onRetry: () => ref.invalidate(
                        matchesStreamProvider(currentUserId: currentUserId),
                      ),
                    ),
                    loading: () => const Center(child: CircularProgressIndicator()),
                  ),

                  // Requests Tab: List of pending message requests
                  pendingRequestsAsync.when(
                    data: (requests) => _buildRequestsList(filterBlockedRequests(requests), currentUserId, theme),
                    error: (err, _) => _buildRequestsList(const [], currentUserId, theme),
                    loading: () => const Center(child: CircularProgressIndicator()),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopDetailPane(ThemeData theme) {
    if (_selectedMatchId != null && _selectedTargetUser != null) {
      return ChatScreen(
        key: ValueKey(_selectedMatchId),
        matchId: _selectedMatchId!,
        targetUser: _selectedTargetUser!,
        isEmbedded: true,
        onClose: () {
          setState(() {
            _selectedMatchId = null;
            _selectedTargetUser = null;
          });
        },
      );
    }

    if (_selectedRoom != null) {
      return LocalRoomScreen(
        key: ValueKey(_selectedRoom!.id),
        room: _selectedRoom!,
        isEmbedded: true,
        onClose: () {
          setState(() {
            _selectedRoom = null;
          });
        },
      );
    }

    return Container(
      color: AppTheme.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.darkGray,
                  border: Border.all(color: AppTheme.borderGray, width: 0.8),
                ),
                child: const Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 28,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Your Conversations',
                style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Text(
                  'Select a conversation on the left to start chatting.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPrimaryMessagesList(
    List<MatchModel> connections,
    String currentUserId,
    ThemeData theme, {
    bool isDesktop = false,
  }) {
    // Only show conversations where at least one message has been sent.
    final startedConnections = connections.where(_hasChatStarted).toList();

    final filteredConnections = _searchQuery.isEmpty
        ? startedConnections
        : startedConnections.where((c) {
            final lastMsg = c.lastMessage?.text.toLowerCase() ?? '';
            final otherId = c.otherUserId(currentUserId);
            final otherName =
                (ref.watch(userProfileProvider(otherId)).valueOrNull?.name ?? '')
                    .toLowerCase();
            return lastMsg.contains(_searchQuery) ||
                otherName.contains(_searchQuery);
          }).toList();

    if (filteredConnections.isEmpty) {
      if (_searchQuery.isNotEmpty) {
        return _buildEmptyState(
          theme: theme,
          icon: Icons.search_off_rounded,
          title: 'No Matching Chats',
          body: 'No conversations found matching "$_searchQuery".',
        );
      }
      return _buildEmptyState(
        theme: theme,
        icon: Icons.chat_bubble_outline_rounded,
        title: 'No Primary Chats',
        body: 'Your chats will show up here.',
      );
    }

    final borderBg = theme.colorScheme.outline;

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      itemCount: filteredConnections.length,
      separatorBuilder: (context, index) =>
          Divider(color: borderBg, height: 1, thickness: 0.8),
      itemBuilder: (context, index) {
        final connection = filteredConnections[index];
        return MatchTile(
          connection: connection,
          currentUserId: currentUserId,
          theme: theme,
          isSelected: isDesktop && _selectedMatchId == connection.id,
          onTap: isDesktop
              ? (user) {
                  setState(() {
                    _selectedMatchId = connection.id;
                    _selectedTargetUser = user;
                    _selectedRoom = null;
                  });
                }
              : null,
          onDeleted: isDesktop
              ? () {
                  if (_selectedMatchId == connection.id && mounted) {
                    setState(() {
                      _selectedMatchId = null;
                      _selectedTargetUser = null;
                    });
                  }
                }
              : null,
        );
      },
    );
  }

  Widget _buildProximityRoomsList(
    List<ProximityRoomModel> proximityRooms,
    ThemeData theme, {
    bool isDesktop = false,
  }) {
    final filtered = _searchQuery.isEmpty
        ? proximityRooms
        : proximityRooms
            .where((r) => r.name.toLowerCase().contains(_searchQuery))
            .toList();

    if (filtered.isEmpty) {
      return _buildEmptyState(
        theme: theme,
        icon: Icons.forum_rounded,
        title: _searchQuery.isEmpty
            ? 'No Chat Rooms in Range'
            : 'No Rooms Matching "$_searchQuery"',
        body: _searchQuery.isEmpty
            ? 'No rooms nearby right now. Start one below.'
            : 'Try another search or start a new room.',
        actionButtonText: 'Create Room',
        onActionButtonPressed: () {
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (context) => const CreateRoomSheet(),
          );
        },
      );
    }

    final borderBg = theme.colorScheme.outline;
    final subTextColor = theme.colorScheme.onSurface.withValues(alpha: 0.7);

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      itemCount: filtered.length,
      separatorBuilder: (context, index) =>
          Divider(color: borderBg, height: 1, thickness: 0.8),
      itemBuilder: (context, index) {
        final room = filtered[index];
        return _buildProximityRoomTile(
          room,
          theme,
          borderBg,
          subTextColor,
          isSelected: isDesktop && _selectedRoom?.id == room.id,
          onTap: isDesktop
              ? () {
                  setState(() {
                    _selectedRoom = room;
                    _selectedMatchId = null;
                    _selectedTargetUser = null;
                  });
                }
              : null,
        );
      },
    );
  }

  Widget _buildMessagesList(
    List<MatchModel> connections,
    String currentUserId,
    ThemeData theme,
  ) {
    // Only show conversations where at least one message has been sent.
    final startedConnections = connections.where(_hasChatStarted).toList();
    final borderBg = theme.colorScheme.outline;
    final subTextColor = theme.colorScheme.onSurface.withValues(alpha: 0.7);
    final blockedUsers = ref
            .watch(blockedUsersStreamProvider(currentUserId: currentUserId))
            .valueOrNull ??
        const <String>[];
    final proximityRoomsAsync = ref.watch(proximityRoomsProvider);
    final List<ProximityRoomModel> proximityRooms =
        (proximityRoomsAsync.valueOrNull ?? [])
            .where((r) => !blockedUsers.contains(r.creatorId))
            .toList();

    if (startedConnections.isEmpty && proximityRooms.isEmpty) {
      return _buildEmptyState(
        theme: theme,
        icon: Icons.chat_bubble_outline_rounded,
        title: 'No Chats Yet',
        body: 'Your chats and nearby rooms will show up here.',
      );
    }

    final int totalCount = startedConnections.length + proximityRooms.length;

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      itemCount: totalCount,
      itemBuilder: (context, index) {
        if (index < proximityRooms.length) {
          final room = proximityRooms[index];
          return Column(
            children: [
              _buildProximityRoomTile(room, theme, borderBg, subTextColor),
              if (index < proximityRooms.length - 1 ||
                  startedConnections.isNotEmpty)
                Divider(color: borderBg, height: 1, thickness: 1.0),
            ],
          );
        }

        final int connectionIndex = index - proximityRooms.length;
        return Column(
          children: [
            MatchTile(
              connection: startedConnections[connectionIndex],
              currentUserId: currentUserId,
              theme: theme,
            ),
            if (connectionIndex < startedConnections.length - 1)
              Divider(color: borderBg, height: 1, thickness: 1.0),
          ],
        );
      },
    );
  }

  Widget _buildProximityRoomTile(
    ProximityRoomModel room,
    ThemeData theme,
    Color borderBg,
    Color subTextColor, {
    bool isSelected = false,
    VoidCallback? onTap,
  }) {
    final currentUserId = ref.watch(authRepositoryProvider).currentUser?.uid ?? '';
    final seenRoomIds = currentUserId.isEmpty
        ? const <String>{}
        : ref.watch(seenRoomsProvider(currentUserId));
    final isNewRoom = room.creatorId != currentUserId &&
        (_highlightedNewRoomIds.contains(room.id) ||
            !seenRoomIds.contains(room.id));
    return Container(
      decoration: BoxDecoration(
        color: isSelected ? AppTheme.darkGray : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: isSelected ? Border.all(color: AppTheme.borderGray, width: 0.8) : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          onTap: () {
            setState(() {
              _highlightedNewRoomIds.remove(room.id);
            });
            if (currentUserId.isNotEmpty) {
              unawaited(
                ref
                    .read(seenRoomsProvider(currentUserId).notifier)
                    .markRoomsSeen([room.id]),
              );
            }
            if (onTap != null) {
              onTap();
            } else {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => LocalRoomScreen(room: room),
                ),
              );
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 8.0),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppTheme.darkGray,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      border: Border.all(color: AppTheme.borderGray, width: 0.8),
                    ),
                    child: const Icon(
                      Icons.storefront_rounded,
                      color: Colors.white70,
                      size: 22,
                    ),
                  ),
                  if (isNewRoom)
                    Positioned(
                      top: -2,
                      right: -2,
                      child: Container(
                        key: ValueKey('room_unseen_dot_${room.id}'),
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: AppTheme.heartRed,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppTheme.black,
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
                    Text(
                      room.name,
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          height: 6,
                          width: 6,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppTheme.activeGreen,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Proximity Room',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // Trailing Proximity Badge
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.darkGray,
                  borderRadius: BorderRadius.circular(AppTheme.radiusXs),
                  border: Border.all(color: AppTheme.borderGray, width: 0.8),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.near_me_rounded,
                      size: 11,
                      color: AppTheme.textSecondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Nearby',
                      style: GoogleFonts.inter(
                        color: AppTheme.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (room.creatorId == currentUserId) ...[
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: Colors.redAccent,
                  ),
                  tooltip: 'Delete Room',
                  onPressed: () async {
                    final confirm = await AppDialogs.showConfirmDialog(
                      context: context,
                      title: 'Delete Chat Zone?',
                      content: 'Are you sure you want to delete "${room.name}"?',
                      cancelText: 'Cancel',
                      confirmText: 'Delete',
                      isDestructive: true,
                    );
                    if (confirm == true) {
                      await ref
                          .read(chatRepositoryProvider)
                          .deleteProximityRoom(room.id);
                      ref.invalidate(proximityRoomsProvider);
                    }
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
  }

  Widget _buildRequestsList(
    List<MessageRequestModel> requests,
    String currentUserId,
    ThemeData theme,
  ) {
    final receivedRequests =
        requests.where((r) => r.receiverId == currentUserId).toList();
    final sentRequests =
        requests.where((r) => r.senderId == currentUserId).toList();

    return Column(
      children: [
        // Sent / Received Segmented Toggle
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 16.0,
            vertical: 8.0,
          ),
          child: Container(
            height: 36,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppTheme.offBlack,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              border: Border.all(color: AppTheme.borderGray, width: 0.8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _buildSegmentButton(
                    label: 'Received (${receivedRequests.length})',
                    isSelected: _showReceivedRequests,
                    showRedIndicator: receivedRequests.isNotEmpty,
                    indicatorKey: const ValueKey('requests_indicator_received'),
                    onTap: () => setState(() => _showReceivedRequests = true),
                  ),
                ),
                Expanded(
                  child: _buildSegmentButton(
                    label: 'Sent (${sentRequests.length})',
                    isSelected: !_showReceivedRequests,
                    onTap: () => setState(() => _showReceivedRequests = false),
                  ),
                ),
              ],
            ),
          ),
        ),
        Divider(color: AppTheme.borderGray, height: 1, thickness: 0.8),
        Expanded(
          child: _showReceivedRequests
              ? _buildReceivedRequestsList(receivedRequests, theme)
              : _buildSentRequestsList(sentRequests, theme),
        ),
      ],
    );
  }

  Widget _buildReceivedRequestsList(
    List<MessageRequestModel> requests,
    ThemeData theme,
  ) {
    if (requests.isEmpty) {
      return _buildEmptyState(
        theme: theme,
        icon: Icons.mark_chat_unread_outlined,
        title: 'No Received Requests',
        body: 'New message requests will show up here.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      itemCount: requests.length,
      separatorBuilder: (context, index) =>
          Divider(color: theme.colorScheme.outline, height: 1, thickness: 1.0),
      itemBuilder: (context, index) {
        return MessageRequestTile(
          request: requests[index],
          theme: theme,
          onShowProfile: _showProfileDetail,
          onAccepted: _handleRequestAccepted,
        );
      },
    );
  }

  Widget _buildSentRequestsList(
    List<MessageRequestModel> requests,
    ThemeData theme,
  ) {
    if (requests.isEmpty) {
      return _buildEmptyState(
        theme: theme,
        icon: Icons.outbox_rounded,
        title: 'No Sent Requests',
        body: 'Requests you send will show up here.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      itemCount: requests.length,
      separatorBuilder: (context, index) =>
          Divider(color: theme.colorScheme.outline, height: 1, thickness: 1.0),
      itemBuilder: (context, index) {
        return MessageRequestTile(
          request: requests[index],
          theme: theme,
          onShowProfile: _showProfileDetail,
          onAccepted: _handleRequestAccepted,
        );
      },
    );
  }

  Widget _buildEmptyState({
    required ThemeData theme,
    required IconData icon,
    required String title,
    required String body,
    String? actionButtonText,
    VoidCallback? onActionButtonPressed,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: const BoxDecoration(
                color: AppTheme.darkGray,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 44, color: AppTheme.textTertiary),
            ),
            const SizedBox(height: 24),
            Text(
              title,
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                color: Colors.white,
                fontSize: 17,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              body,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            if (actionButtonText != null && onActionButtonPressed != null) ...[
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: onActionButtonPressed,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(actionButtonText),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildReceivedLikesList(
    List<InteractionModel> likes,
    String currentUserId,
    ThemeData theme,
  ) {
    if (likes.isEmpty) {
      return _buildEmptyState(
        theme: theme,
        icon: Icons.favorite_border_rounded,
        title: 'No Likes Yet',
        body: 'People who like you will show up here.',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      itemCount: likes.length,
      itemBuilder: (context, index) {
        final like = likes[index];
        return ReceivedLikeTile(
          key: ValueKey('received_like_${like.id}'),
          like: like,
          currentUserId: currentUserId,
          theme: theme,
          onShowProfile: (ctx, user) => _showProfileDetail(ctx, user),
        );
      },
    );
  }

  Widget _buildSentLikesList(
    List<InteractionModel> likes,
    String currentUserId,
    ThemeData theme,
  ) {
    if (likes.isEmpty) {
      return _buildEmptyState(
        theme: theme,
        icon: Icons.favorite_outline_rounded,
        title: 'No Sent Likes',
        body: 'People you like will show up here.',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      itemCount: likes.length,
      itemBuilder: (context, index) {
        final like = likes[index];
        return SentLikeTile(
          like: like,
          currentUserId: currentUserId,
          theme: theme,
          onShowProfile: (ctx, user) => _showProfileDetail(ctx, user),
        );
      },
    );
  }
}

class MatchTile extends ConsumerWidget {
  static final Set<String> _backfilledMatchIds = <String>{};

  final MatchModel connection;
  final String currentUserId;
  final ThemeData theme;
  final bool isSelected;
  final void Function(UserModel user)? onTap;
  final VoidCallback? onDeleted;

  const MatchTile({
    super.key,
    required this.connection,
    required this.currentUserId,
    required this.theme,
    this.isSelected = false,
    this.onTap,
    this.onDeleted,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = theme.brightness == Brightness.dark;

    final String targetUserId;
    if (connection.user1Id.isNotEmpty && connection.user1Id != currentUserId) {
      targetUserId = connection.user1Id;
    } else if (connection.user2Id.isNotEmpty && connection.user2Id != currentUserId) {
      targetUserId = connection.user2Id;
    } else if (connection.userIds.isNotEmpty) {
      targetUserId = connection.userIds.firstWhere(
        (id) => id.isNotEmpty && id != currentUserId,
        orElse: () => '',
      );
    } else if (connection.id.contains('_')) {
      final parts = connection.id.split('_');
      targetUserId = parts.firstWhere((p) => p != currentUserId, orElse: () => '');
    } else {
      targetUserId = connection.user1Id == currentUserId ? connection.user2Id : connection.user1Id;
    }

    final userAsync = targetUserId.isNotEmpty
        ? ref.watch(userProfileProvider(targetUserId))
        : const AsyncValue<UserModel?>.data(null);

    // Prefer the denormalized lastMessage preview from the match document.
    // Only fall back to the full subcollection stream for legacy matches
    // that haven't sent a message since the denormalization was added.
    final preview = connection.lastMessage;
    final bool hasPreview = preview != null;

    // Only open the expensive subcollection stream when no denormalized preview exists
    final messagesAsync = hasPreview
        ? null
        : ref.watch(messagesStreamProvider(matchId: connection.id));

    final messages = messagesAsync?.valueOrNull ?? [];
    final fallbackLastMsg = messages.isNotEmpty ? messages.first : null;

    // Compute display values from whichever source is available
    final String? lastMsgText;
    final String? lastMsgSenderId;
    final DateTime? lastMsgTimestamp;
    final bool lastMsgIsRead;
    final String lastMsgType;
    final bool hasUnread;

    if (hasPreview) {
      lastMsgText = preview.text;
      lastMsgSenderId = preview.senderId;
      lastMsgTimestamp = preview.timestamp;
      lastMsgIsRead = preview.isRead;
      lastMsgType = preview.type;
      hasUnread = !preview.isRead && preview.senderId != currentUserId;
    } else if (fallbackLastMsg != null) {
      lastMsgText = fallbackLastMsg.isDeleted
          ? 'This message was deleted'
          : fallbackLastMsg.text;
      lastMsgSenderId = fallbackLastMsg.senderId;
      lastMsgTimestamp = fallbackLastMsg.timestamp;
      lastMsgIsRead = fallbackLastMsg.isRead;
      lastMsgType = fallbackLastMsg.type.name;
      hasUnread = messages
          .where((m) => m.senderId != currentUserId && !m.isRead)
          .isNotEmpty;

      // Backfill denormalized preview onto match document at most once per match
      // and only when the current user sent the fallback message.
      if (lastMsgSenderId == currentUserId &&
          _backfilledMatchIds.add(connection.id)) {
        Future.microtask(() async {
          try {
            await SupabaseConfig.client
                .from('matches')
                .update({
              'last_message': {
                'text': lastMsgText,
                'sender_id': lastMsgSenderId,
                'created_at': lastMsgTimestamp?.toUtc().toIso8601String() ?? nowUtcIsoString(),
                'is_read': lastMsgIsRead,
                'type': lastMsgType,
              }
            }).eq('id', connection.id);
          } catch (_) {
            _backfilledMatchIds.remove(connection.id);
          }
        });
      }
    } else {
      lastMsgText = null;
      lastMsgSenderId = null;
      lastMsgTimestamp = null;
      lastMsgIsRead = true;
      lastMsgType = 'text';
      hasUnread = false;
    }

    final isOutgoing = lastMsgSenderId != null && lastMsgSenderId == currentUserId;
    final formattedTime = lastMsgTimestamp != null
        ? formatLocalTime(lastMsgTimestamp)
        : '';

    Widget buildTileContent(UserModel? user, {bool isFallback = false}) {
      // Only treat the account as deleted when the backend explicitly flags it
      // as deleted/scrubbed; missing/null lookups render a neutral placeholder.
      final isDeleted = user != null && user.isAccountDeleted;
      final effectiveUser = user ??
          UserModel(
            uid: targetUserId,
            name: isFallback ? 'Connection' : 'AroundU User',
            bio: '',
            profilePictures: const [],
            isGhostMode: true,
            lastActive: DateTime.now(),
            isDeleted: false,
          );
      final displayName = isDeleted ? 'Deleted User' : effectiveUser.displayName;
      final avatarUrl = isDeleted ? '' : effectiveUser.profilePicture;
      final isOnline = !isDeleted &&
          !effectiveUser.isGhostMode &&
          DateTime.now().difference(effectiveUser.lastActive).inMinutes.abs() < 3;

      Future<bool> handleDeleteChat() async {
        final deleted = await confirmAndDeleteChat(
          context,
          ref,
          matchId: connection.id,
          peerLabel: displayName,
          currentUserId: currentUserId,
          isPeerDeleted: isDeleted,
        );
        if (deleted) {
          onDeleted?.call();
        }
        return deleted;
      }

      return Dismissible(
        key: ValueKey('match-tile-${connection.id}'),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: AppTheme.heartRed.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.delete_outline_rounded,
                color: AppTheme.heartRed,
                size: 20,
              ),
              const SizedBox(width: 6),
              Text(
                'Delete',
                style: GoogleFonts.inter(
                  color: AppTheme.heartRed,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        confirmDismiss: (_) => handleDeleteChat(),
        child: Container(
          decoration: BoxDecoration(
            color: isSelected ? AppTheme.darkGray : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            border: isSelected ? Border.all(color: AppTheme.borderGray, width: 0.8) : null,
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              onTap: () {
                if (onTap != null) {
                  onTap!(effectiveUser);
                } else {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) =>
                          ChatScreen(matchId: connection.id, targetUser: effectiveUser),
                    ),
                  );
                }
              },
              onLongPress: handleDeleteChat,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 8.0),
                child: Row(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: AppTheme.mediumGray,
                          backgroundImage: getUserImageProvider(avatarUrl),
                        ),
                        if (isOnline)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: AppTheme.activeGreen,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppTheme.black,
                                  width: 2,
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
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  displayName,
                                  style: GoogleFonts.inter(
                                    fontWeight: hasUnread ? FontWeight.w600 : FontWeight.w500,
                                    fontSize: 14.5,
                                    color: isDeleted ? AppTheme.textSecondary : Colors.white,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (formattedTime.isNotEmpty)
                                Text(
                                  formattedTime,
                                  style: GoogleFonts.inter(
                                    color: hasUnread
                                        ? Colors.white
                                        : AppTheme.textSecondary,
                                    fontWeight: hasUnread
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              if (isOutgoing) ...[
                                Icon(
                                  Icons.done_all_rounded,
                                  size: 15,
                                  color: lastMsgIsRead
                                      ? AppTheme.activeGreen
                                      : AppTheme.textTertiary,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Expanded(
                                child: Text(
                                  () {
                                    final previewText = lastMsgText;
                                    if (previewText == null) {
                                      return 'Start chatting...';
                                    }
                                    final rawPreview = lastMsgType == 'image'
                                        ? (previewText.trim().isNotEmpty &&
                                                previewText != 'Photo'
                                            ? 'Photo: $previewText'
                                            : 'Photo')
                                        : (lastMsgType == 'voiceNote' ||
                                                lastMsgType == 'voice_note'
                                            ? 'Voice Note'
                                            : previewText);
                                    return isOutgoing
                                        ? 'You: $rawPreview'
                                        : rawPreview;
                                  }(),
                                  style: GoogleFonts.inter(
                                    color: hasUnread
                                        ? Colors.white
                                        : AppTheme.textSecondary,
                                    fontWeight: hasUnread
                                        ? FontWeight.w500
                                        : FontWeight.w400,
                                    fontSize: 13,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (hasUnread) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppTheme.activeGreen,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    'NEW',
                                    style: GoogleFonts.inter(
                                      color: Colors.black,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    PopupMenuButton<String>(
                      tooltip: 'Chat options',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: const Icon(
                        Icons.more_vert_rounded,
                        size: 18,
                        color: AppTheme.textTertiary,
                      ),
                      color: AppTheme.darkGray,
                      surfaceTintColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
                      ),
                      onSelected: (val) {
                        if (val == 'delete_chat') {
                          handleDeleteChat();
                        }
                      },
                      itemBuilder: (ctx) => [
                        PopupMenuItem<String>(
                          value: 'delete_chat',
                          child: Row(
                            children: [
                              const Icon(
                                Icons.delete_outline_rounded,
                                color: AppTheme.heartRed,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Delete Chat',
                                style: GoogleFonts.inter(
                                  color: AppTheme.heartRed,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return userAsync.when(
      data: (user) => buildTileContent(user),
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12.0),
        child: Row(
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: theme.colorScheme.onSurface.withValues(
                alpha: isDark ? 0.1 : 0.05,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 16,
                    width: 100,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: isDark ? 0.1 : 0.05,
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 12,
                    width: 60,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: isDark ? 0.1 : 0.05,
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      error: (err, _) => buildTileContent(null, isFallback: true),
    );
  }
}

class MessageRequestTile extends ConsumerStatefulWidget {
  final MessageRequestModel request;
  final ThemeData theme;
  final Function(BuildContext, UserModel) onShowProfile;
  final void Function(String matchId, UserModel user)? onAccepted;

  const MessageRequestTile({
    super.key,
    required this.request,
    required this.theme,
    required this.onShowProfile,
    this.onAccepted,
  });

  @override
  ConsumerState<MessageRequestTile> createState() => _MessageRequestTileState();
}

class _MessageRequestTileState extends ConsumerState<MessageRequestTile> {
  bool _isProcessing = false;

  @override
  void didUpdateWidget(covariant MessageRequestTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.request.id != widget.request.id) {
      _isProcessing = false;
    }
  }

  Future<bool> _handleRemoveRequest({
    required UserModel user,
    required String currentUserId,
    required bool isOutgoing,
    bool showErrorFeedback = true,
  }) async {
    if (_isProcessing) return false;
    setState(() => _isProcessing = true);

    bool succeeded = false;
    final repo = ref.read(interactionRepositoryProvider);
    try {
      await repo.declineConnectionRequest(widget.request.id);
      ref.invalidate(
        connectionRequestsStreamProvider(currentUserId: currentUserId),
      );
      succeeded = true;
      if (mounted) {
        AppFeedback.showInfo(
          context,
          isOutgoing
              ? 'Cancelled request to ${user.name}.'
              : 'Declined request from ${user.name}.',
        );
      }
      return true;
    } catch (_) {
      if (showErrorFeedback && mounted) {
        AppFeedback.showError(
          context,
          isOutgoing
              ? 'Couldn\'t cancel this request. Please try again.'
              : 'Couldn\'t decline this request. Please try again.',
        );
      }
      return false;
    } finally {
      if (!succeeded && mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<bool> _handleAcceptRequest({
    required UserModel user,
    required String currentUserId,
    required bool openChatOnFallback,
  }) async {
    if (_isProcessing) return false;
    setState(() => _isProcessing = true);

    bool succeeded = false;
    final repo = ref.read(interactionRepositoryProvider);
    try {
      final matchId = await repo.acceptConnectionRequest(widget.request);
      if (matchId.isEmpty) {
        throw Exception('Failed to create match');
      }

      ref.invalidate(
        connectionRequestsStreamProvider(currentUserId: currentUserId),
      );
      ref.invalidate(
        matchesStreamProvider(currentUserId: currentUserId),
      );
      succeeded = true;

      if (mounted) {
        if (!openChatOnFallback) {
          AppFeedback.showSuccess(context, 'Connected with ${user.name}!');
          widget.onAccepted?.call(matchId, user);
        } else if (widget.onAccepted != null) {
          widget.onAccepted!(matchId, user);
        } else {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ChatScreen(
                matchId: matchId,
                targetUser: user,
              ),
            ),
          );
        }
      }
      return true;
    } catch (_) {
      if (mounted) {
        AppFeedback.showError(
          context,
          openChatOnFallback
              ? 'Couldn\'t accept this request. Please try again.'
              : 'Couldn\'t accept this connection request. Please try again.',
        );
      }
      return false;
    } finally {
      if (!succeeded && mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    final theme = widget.theme;
    final onShowProfile = widget.onShowProfile;
    final subTextColor = theme.colorScheme.onSurface.withValues(alpha: 0.7);

    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';
    final isOutgoing = request.senderId == currentUserId;
    final otherUserId = isOutgoing ? request.receiverId : request.senderId;

    final userAsync = ref.watch(userProfileProvider(otherUserId));

    return userAsync.when(
      data: (user) {
        if (user == null) {
          return const SizedBox.shrink();
        }
        final avatarUrl = user.profilePicture;
        final content = Material(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Details Row
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => onShowProfile(context, user),
                      child: CircleAvatar(
                        radius: 24,
                        backgroundImage: getUserImageProvider(avatarUrl),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => onShowProfile(context, user),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              isOutgoing
                                  ? 'Sent text request (Pending response)'
                                  : 'Sent you a message request',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: subTextColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Intro Message Box
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.darkGray,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(color: AppTheme.borderGray, width: 0.8),
                  ),
                  child: Text(
                    request.introMessage,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      height: 1.45,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Action Buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (isOutgoing) ...[
                      // Cancel Sent Request Button
                      SizedBox(
                        height: 44,
                        child: OutlinedButton.icon(
                          style: AppButtons.secondary(borderRadius: 14, fontSize: 13),
                          onPressed: _isProcessing
                              ? null
                              : () => _handleRemoveRequest(
                                    user: user,
                                    currentUserId: currentUserId,
                                    isOutgoing: true,
                                  ),
                          icon: const Icon(Icons.close, size: 16),
                          label: Text(
                            'Cancel Request',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ] else ...[
                      // Decline Button
                      SizedBox(
                        height: 44,
                        child: OutlinedButton.icon(
                          style: AppButtons.secondary(borderRadius: 14, fontSize: 13),
                          onPressed: _isProcessing
                              ? null
                              : () => _handleRemoveRequest(
                                    user: user,
                                    currentUserId: currentUserId,
                                    isOutgoing: false,
                                  ),
                          icon: const Icon(Icons.close, size: 16),
                          label: Text(
                            'Decline',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Accept Button
                      SizedBox(
                        height: 44,
                        child: FilledButton.icon(
                          style: AppButtons.primary(borderRadius: 14, fontSize: 13),
                          onPressed: _isProcessing
                              ? null
                              : () => _handleAcceptRequest(
                                    user: user,
                                    currentUserId: currentUserId,
                                    openChatOnFallback: true,
                                  ),
                          icon: _isProcessing
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.black,
                                  ),
                                )
                              : const Icon(Icons.check, size: 16),
                          label: Text(
                            _isProcessing ? 'Accepting...' : 'Accept',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        );

        if (isOutgoing) {
          return Dismissible(
            key: Key('out_req_${request.id}'),
            direction: _isProcessing
                ? DismissDirection.none
                : DismissDirection.endToStart,
            confirmDismiss: (_) => _handleRemoveRequest(
              user: user,
              currentUserId: currentUserId,
              isOutgoing: true,
              showErrorFeedback: false,
            ),
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              decoration: BoxDecoration(
                color: AppTheme.errorRed.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text('Cancel', style: TextStyle(color: AppTheme.errorRed, fontWeight: FontWeight.w600)),
                  SizedBox(width: 8),
                  Icon(Icons.close_rounded, color: AppTheme.errorRed),
                ],
              ),
            ),
            child: content,
          );
        }

        return Dismissible(
          key: Key('in_req_${request.id}'),
          direction: _isProcessing
              ? DismissDirection.none
              : DismissDirection.horizontal,
          confirmDismiss: (direction) {
            if (direction == DismissDirection.startToEnd) {
              return _handleAcceptRequest(
                user: user,
                currentUserId: currentUserId,
                openChatOnFallback: false,
              );
            }
            return _handleRemoveRequest(
              user: user,
              currentUserId: currentUserId,
              isOutgoing: false,
              showErrorFeedback: false,
            );
          },
          background: Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.only(left: 20),
            decoration: BoxDecoration(
              color: AppTheme.activeGreen.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            ),
            child: const Row(
              children: [
                Icon(Icons.check_rounded, color: AppTheme.activeGreen),
                SizedBox(width: 8),
                Text('Accept', style: TextStyle(color: AppTheme.activeGreen, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          secondaryBackground: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            decoration: BoxDecoration(
              color: AppTheme.errorRed.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text('Decline', style: TextStyle(color: AppTheme.errorRed, fontWeight: FontWeight.w600)),
                SizedBox(width: 8),
                Icon(Icons.close_rounded, color: AppTheme.errorRed),
              ],
            ),
          ),
          child: content,
        );
      },
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: theme.colorScheme.onSurface.withValues(
                    alpha: theme.brightness == Brightness.dark ? 0.1 : 0.05,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    height: 16,
                    width: 100,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: theme.brightness == Brightness.dark ? 0.1 : 0.05,
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              height: 48,
              width: double.infinity,
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurface.withValues(
                  alpha: theme.brightness == Brightness.dark ? 0.1 : 0.05,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ],
        ),
      ),
      error: (err, _) => const SizedBox.shrink(),
    );
  }
}

class ReceivedLikeTile extends ConsumerStatefulWidget {
  final InteractionModel like;
  final String currentUserId;
  final ThemeData theme;
  final Function(BuildContext, UserModel) onShowProfile;

  const ReceivedLikeTile({
    super.key,
    required this.like,
    required this.currentUserId,
    required this.theme,
    required this.onShowProfile,
  });

  @override
  ConsumerState<ReceivedLikeTile> createState() => _ReceivedLikeTileState();
}

class _ReceivedLikeTileState extends ConsumerState<ReceivedLikeTile> {
  bool _isLiking = false;

  @override
  void didUpdateWidget(covariant ReceivedLikeTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.like.id != widget.like.id) {
      _isLiking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final subTextColor = widget.theme.colorScheme.onSurfaceVariant;

    final senderAsync = ref.watch(userProfileProvider(widget.like.senderId));
    final sentLikesAsync = ref.watch(
      sentLikesStreamProvider(currentUserId: widget.currentUserId),
    );
    final hasLikedBack =
        sentLikesAsync.valueOrNull?.any((l) => l.receiverId == widget.like.senderId) ??
        false;

    return senderAsync.when(
      data: (sender) {
        if (sender == null || sender.isAccountRestricted) {
          return const SizedBox.shrink();
        }

        final avatarUrl = sender.profilePicture;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12.0),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => widget.onShowProfile(context, sender),
                    child: CircleAvatar(
                      radius: 24,
                      backgroundImage: getUserImageProvider(avatarUrl),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => widget.onShowProfile(context, sender),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sender.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: widget.theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Liked your profile',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: widget.theme.textTheme.bodySmall?.copyWith(
                              color: subTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (!hasLikedBack)
                    SizedBox(
                      height: 44,
                      child: FilledButton.icon(
                        style: AppButtons.primary(borderRadius: 14, fontSize: 13),
                        onPressed: _isLiking
                            ? null
                            : () async {
                                setState(() => _isLiking = true);
                                try {
                                  final repo = ref.read(interactionRepositoryProvider);
                                  final mutual = await repo.sendLike(
                                    currentUserId: widget.currentUserId,
                                    targetUserId: sender.uid,
                                  );
                                  if (context.mounted) {
                                    if (mutual) {
                                      AppFeedback.showLike(
                                        context,
                                        'You and ${sender.name} matched!',
                                      );
                                    } else {
                                      AppFeedback.showLike(
                                        context,
                                        'Liked ${sender.name} back!',
                                      );
                                    }
                                  }
                                } catch (e, st) {
                                  appLog('[ReceivedLikeTile] sendLike error: $e\n$st');
                                  if (context.mounted) {
                                    AppFeedback.showError(
                                      context,
                                      'Couldn\'t like ${sender.displayName}. Please try again.',
                                    );
                                  }
                                } finally {
                                  if (mounted) {
                                    setState(() => _isLiking = false);
                                  }
                                }
                              },
                        icon: _isLiking
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.black,
                                ),
                              )
                            : const Icon(Icons.favorite_rounded, size: 14),
                        label: Text(
                          _isLiking ? 'Liking...' : 'Like Back',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                  else
                    SizedBox(
                      height: 44,
                      child: FilledButton.icon(
                        style: AppButtons.primary(
                          borderRadius: 14,
                          fontSize: 13,
                        ),
                        onPressed: () async {
                          // Look up the actual match UUID from the stream
                          final matchesAsync = ref.read(
                            matchesStreamProvider(currentUserId: widget.currentUserId),
                          );
                          final matches = matchesAsync.valueOrNull ?? [];
                          final match = matches.cast<MatchModel?>().firstWhere(
                            (m) =>
                                (m?.user1Id == sender.uid || m?.user2Id == sender.uid) &&
                                (m?.user1Id == widget.currentUserId || m?.user2Id == widget.currentUserId),
                            orElse: () => null,
                          );
                          if (match != null && context.mounted) {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ChatScreen(
                                  matchId: match.id,
                                  targetUser: sender,
                                ),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.chat_bubble_outline_rounded, size: 14),
                        label: Text(
                          'Chat',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Divider(
              color: widget.theme.colorScheme.outline,
              height: 1,
              thickness: 1.0,
            ),
          ],
        );
      },
      loading: () => const SizedBox(height: 56),
      error: (e, s) => const SizedBox.shrink(),
    );
  }
}

class SentLikeTile extends ConsumerStatefulWidget {
  final InteractionModel like;
  final String currentUserId;
  final ThemeData theme;
  final Function(BuildContext, UserModel) onShowProfile;

  const SentLikeTile({
    super.key,
    required this.like,
    required this.currentUserId,
    required this.theme,
    required this.onShowProfile,
  });

  @override
  ConsumerState<SentLikeTile> createState() => _SentLikeTileState();
}

class _SentLikeTileState extends ConsumerState<SentLikeTile> {
  bool _isUnliking = false;

  @override
  Widget build(BuildContext context) {
    final subTextColor = widget.theme.colorScheme.onSurfaceVariant;

    final receiverAsync = ref.watch(userProfileProvider(widget.like.receiverId));
    final matchesAsync = ref.watch(
      matchesStreamProvider(currentUserId: widget.currentUserId),
    );
    final matches = matchesAsync.valueOrNull ?? const <MatchModel>[];

    return receiverAsync.when(
      data: (receiver) {
        if (receiver == null || receiver.isAccountRestricted) {
          return const SizedBox.shrink();
        }

        final matchedRecord = matches.cast<MatchModel?>().firstWhere(
          (m) =>
              m != null &&
              ((m.user1Id == receiver.uid && m.user2Id == widget.currentUserId) ||
                  (m.user2Id == receiver.uid && m.user1Id == widget.currentUserId) ||
                  m.userIds.contains(receiver.uid)),
          orElse: () => null,
        );

        final avatarUrl = receiver.profilePicture;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12.0),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => widget.onShowProfile(context, receiver),
                    child: CircleAvatar(
                      radius: 24,
                      backgroundImage: getUserImageProvider(avatarUrl),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => widget.onShowProfile(context, receiver),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            receiver.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: widget.theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'You liked their profile',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: widget.theme.textTheme.bodySmall?.copyWith(
                              color: subTextColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (matchedRecord != null) ...[
                    SizedBox(
                      height: 44,
                      child: FilledButton.icon(
                        style: AppButtons.primary(
                          borderRadius: 14,
                          fontSize: 13,
                        ),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ChatScreen(
                                matchId: matchedRecord.id,
                                targetUser: receiver,
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.chat_bubble_outline_rounded, size: 14),
                        label: Text(
                          'Chat',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Unlike ${receiver.name}',
                      onPressed: _isUnliking
                          ? null
                          : () async {
                              setState(() => _isUnliking = true);
                              try {
                                final repo = ref.read(interactionRepositoryProvider);
                                await repo.unlikeUser(
                                  currentUserId: widget.currentUserId,
                                  targetUserId: receiver.uid,
                                );
                                if (context.mounted) {
                                  AppFeedback.showInfo(
                                    context,
                                    'Unliked ${receiver.name}.',
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  AppFeedback.showError(
                                    context,
                                    'Couldn\'t unlike ${receiver.name}. Please try again.',
                                  );
                                }
                              } finally {
                                if (mounted) {
                                  setState(() => _isUnliking = false);
                                }
                              }
                            },
                      icon: _isUnliking
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.close_rounded, size: 18),
                    ),
                  ] else
                    SizedBox(
                      height: 44,
                      child: OutlinedButton.icon(
                        style: AppButtons.secondary(borderRadius: 14, fontSize: 13),
                        onPressed: _isUnliking
                            ? null
                            : () async {
                                setState(() => _isUnliking = true);
                                try {
                                  final repo = ref.read(interactionRepositoryProvider);
                                  await repo.unlikeUser(
                                    currentUserId: widget.currentUserId,
                                    targetUserId: receiver.uid,
                                  );
                                  if (context.mounted) {
                                    AppFeedback.showInfo(
                                      context,
                                      'Unliked ${receiver.name}.',
                                    );
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    AppFeedback.showError(
                                      context,
                                      'Couldn\'t unlike ${receiver.name}. Please try again.',
                                    );
                                  }
                                } finally {
                                  if (mounted) {
                                    setState(() => _isUnliking = false);
                                  }
                                }
                              },
                        icon: _isUnliking
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.close_rounded, size: 14),
                        label: Text(
                          _isUnliking ? 'Unliking...' : 'Unlike',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Divider(
              color: widget.theme.colorScheme.outline,
              height: 1,
              thickness: 1.0,
            ),
          ],
        );
      },
      loading: () => const SizedBox(height: 56),
      error: (e, s) => const SizedBox.shrink(),
    );
  }
}
