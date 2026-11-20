import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../discovery/data/models/nearby_user.dart';
import '../../../discovery/presentation/widgets/profile_detail_sheet.dart';
import '../../data/models/interaction_model.dart';
import '../../data/models/message_request_model.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../chat/presentation/screens/local_room_screen.dart';
import '../../data/repositories/interaction_repository.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../discovery/presentation/controllers/user_providers.dart';
import '../../../chat/data/models/proximity_room_model.dart';
import 'package:intl/intl.dart';
import '../../../chat/data/repositories/chat_repository.dart';
import '../../../chat/presentation/controllers/proximity_rooms_controller.dart';
import '../../../chat/presentation/widgets/create_room_sheet.dart';
import '../../../safety/data/repositories/block_service.dart';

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
  String? _selectedMatchId;
  UserModel? _selectedTargetUser;
  ProximityRoomModel? _selectedRoom;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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
    final activeConnectionsAsync = ref.watch(
      matchesStreamProvider(currentUserId: currentUserId),
    );
    final pendingRequestsAsync = ref.watch(
      connectionRequestsStreamProvider(currentUserId: currentUserId),
    );
    final blockedUsers = ref.watch(
      blockedUsersStreamProvider(currentUserId: currentUserId),
    ).valueOrNull ?? const [];

    List<MatchModel> filterBlockedMatches(List<MatchModel> list) {
      if (blockedUsers.isEmpty) return list;
      return list.where((m) {
        final otherId = m.user1Id == currentUserId ? m.user2Id : m.user1Id;
        return !blockedUsers.contains(otherId);
      }).toList();
    }

    List<MessageRequestModel> filterBlockedRequests(List<MessageRequestModel> list) {
      if (blockedUsers.isEmpty) return list;
      return list.where((r) {
        final otherId = r.senderId == currentUserId ? r.receiverId : r.senderId;
        return !blockedUsers.contains(otherId);
      }).toList();
    }

    List<InteractionModel> filterBlockedLikes(List<InteractionModel> list) {
      if (blockedUsers.isEmpty) return list;
      return list.where((l) {
        final otherId = l.senderId == currentUserId ? l.receiverId : l.senderId;
        return !blockedUsers.contains(otherId);
      }).toList();
    }

    final decoration = BoxDecoration(color: theme.scaffoldBackgroundColor);

    // If split navigation overrides the view, render only the specific tab list
    if (widget.selectedTabOverride != null) {
      if (widget.selectedTabOverride == 0) {
        final requests = filterBlockedRequests(pendingRequestsAsync.valueOrNull ?? []);
        final connections = filterBlockedMatches(activeConnectionsAsync.valueOrNull ?? []);
        final proximityRoomsAsync = ref.watch(proximityRoomsProvider);
        final List<ProximityRoomModel> proximityRooms =
            proximityRoomsAsync.valueOrNull ?? [];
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
                                fontWeight: FontWeight.w800,
                                fontSize: 22,
                                color: Colors.white,
                                letterSpacing: -0.4,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              icon: const Icon(Icons.add_circle_outline_rounded),
                              tooltip: 'Create Chat Room',
                              color: Colors.white,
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
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        child: Container(
                          height: 38,
                          decoration: BoxDecoration(
                            color: AppTheme.darkGray,
                            borderRadius: BorderRadius.circular(12),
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
                      ),
                      const SizedBox(height: 6),
                      // Filter Choice Chips
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
                        child: Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                label: Center(
                                  child: Text(
                                    'Primary (${connections.length})',
                                    style: GoogleFonts.inter(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 11.5,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                selected: _chatsSubTab == 0,
                                onSelected: (selected) {
                                  if (selected) setState(() => _chatsSubTab = 0);
                                },
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: ChoiceChip(
                                label: Center(
                                  child: Text(
                                    'Rooms (${proximityRooms.length})',
                                    style: GoogleFonts.inter(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 11.5,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                selected: _chatsSubTab == 1,
                                onSelected: (selected) {
                                  if (selected) setState(() => _chatsSubTab = 1);
                                },
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: ChoiceChip(
                                label: Center(
                                  child: Text(
                                    'Requests (${requests.length})',
                                    style: GoogleFonts.inter(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 11.5,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                selected: _chatsSubTab == 2,
                                onSelected: (selected) {
                                  if (selected) setState(() => _chatsSubTab = 2);
                                },
                              ),
                            ),
                          ],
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
                                error: (err, _) => Center(
                                  child: Text('We couldn\'t load your messages. Pull down to try again.'),
                                ),
                                loading: () => const Center(child: CircularProgressIndicator()),
                              )
                            : _chatsSubTab == 1
                            ? proximityRoomsAsync.when(
                                data: (roomsList) => _buildProximityRoomsList(
                                  roomsList,
                                  theme,
                                  isDesktop: true,
                                ),
                                error: (err, _) => Center(
                                  child: Text('We couldn\'t load chat rooms. Pull down to try again.'),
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
                // Choice Chips filter
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 12.0,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: Center(
                            child: Text(
                              'Primary (${connections.length})',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          selected: _chatsSubTab == 0,
                          onSelected: (selected) {
                            if (selected) {
                              setState(() {
                                _chatsSubTab = 0;
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ChoiceChip(
                          avatar: Icon(
                            Icons.forum_rounded,
                            size: 16,
                            color: _chatsSubTab == 1
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.primary,
                          ),
                          label: Center(
                            child: Text(
                              'Chatrooms (${proximityRooms.length})',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          selected: _chatsSubTab == 1,
                          onSelected: (selected) {
                            if (selected) {
                              setState(() {
                                _chatsSubTab = 1;
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ChoiceChip(
                          label: Center(
                            child: Text(
                              'Requests (${requests.length})',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          selected: _chatsSubTab == 2,
                          onSelected: (selected) {
                            if (selected) {
                              setState(() {
                                _chatsSubTab = 2;
                              });
                            }
                          },
                        ),
                      ),
                    ],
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
                          error: (err, _) => Center(
                            child: Text('We couldn\'t load your messages. Pull down to try again.'),
                          ),
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                        )
                      : _chatsSubTab == 1
                      ? proximityRoomsAsync.when(
                          data: (roomsList) =>
                              _buildProximityRoomsList(roomsList, theme),
                          error: (err, _) => Center(
                            child: Text('We couldn\'t load chat rooms. Pull down to try again.'),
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
                // Choice Chips filter
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 12.0,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: Center(
                            child: Text(
                              'Likes (${filterBlockedLikes(receivedLikesAsync.valueOrNull ?? []).length})',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          selected: _showReceivedLikes,
                          onSelected: (selected) {
                            if (selected) {
                              setState(() {
                                _showReceivedLikes = true;
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ChoiceChip(
                          label: Center(
                            child: Text(
                              'Liked (${filterBlockedLikes(sentLikesAsync.valueOrNull ?? []).length})',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          selected: !_showReceivedLikes,
                          onSelected: (selected) {
                            if (selected) {
                              setState(() {
                                _showReceivedLikes = false;
                              });
                            }
                          },
                        ),
                      ),
                    ],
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
                  data: (list) => 'Messages (${filterBlockedMatches(list).length})',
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
                    error: (err, _) =>
                        Center(child: Text('We couldn\'t load your messages. Pull down to try again.')),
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
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.darkGray,
                  border: Border.all(color: AppTheme.borderGray, width: 1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.white.withValues(alpha: 0.05),
                      blurRadius: 30,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 36,
                  color: Colors.white70,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Your Conversations',
                style: GoogleFonts.inter(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Text(
                  'Select a conversation on the left to start chatting. Every great connection starts with a simple "hello"!',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 14,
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
    final filteredConnections = _searchQuery.isEmpty
        ? connections
        : connections.where((c) {
            final lastMsg = c.lastMessage?.text.toLowerCase() ?? '';
            final user1 = c.user1Id.toLowerCase();
            final user2 = c.user2Id.toLowerCase();
            return lastMsg.contains(_searchQuery) ||
                user1.contains(_searchQuery) ||
                user2.contains(_searchQuery);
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
        body:
            'Your 1-on-1 matched connections and accepted text requests will appear here. Explore the Discover tab to connect with people around you!',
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
            ? 'There are no active proximity chat rooms within your range right now. Tap below to create one and start the conversation!'
            : 'Try searching for something else or create a new room for people nearby.',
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
    final borderBg = theme.colorScheme.outline;
    final subTextColor = theme.colorScheme.onSurface.withValues(alpha: 0.7);
    final proximityRoomsAsync = ref.watch(proximityRoomsProvider);
    final List<ProximityRoomModel> proximityRooms =
        proximityRoomsAsync.valueOrNull ?? [];

    if (connections.isEmpty && proximityRooms.isEmpty) {
      return _buildEmptyState(
        theme: theme,
        icon: Icons.chat_bubble_outline_rounded,
        title: 'No Chats Yet',
        body:
            'Your matched connections and nearby proximity rooms will appear here. Explore the Map tab to discover people around you!',
      );
    }

    final int totalCount = connections.length + proximityRooms.length;

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      itemCount: totalCount,
      itemBuilder: (context, index) {
        if (index < proximityRooms.length) {
          final room = proximityRooms[index];
          return Column(
            children: [
              _buildProximityRoomTile(room, theme, borderBg, subTextColor),
              if (index < proximityRooms.length - 1 || connections.isNotEmpty)
                Divider(color: borderBg, height: 1, thickness: 1.0),
            ],
          );
        }

        final int connectionIndex = index - proximityRooms.length;
        return Column(
          children: [
            MatchTile(
              connection: connections[connectionIndex],
              currentUserId: currentUserId,
              theme: theme,
            ),
            if (connectionIndex < connections.length - 1)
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
    final currentUserId = ref.watch(authRepositoryProvider).currentUser?.uid;
    return Container(
      decoration: BoxDecoration(
        color: isSelected
            ? Colors.white.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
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
              CircleAvatar(
                radius: 28,
                backgroundColor: theme.colorScheme.primary.withAlpha(20),
                child: Icon(
                  Icons.store_rounded,
                  color: theme.colorScheme.primary,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      room.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          height: 6,
                          width: 6,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.green,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Proximity Chat Room',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: subTextColor,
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
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderBg, width: 1.0),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.location_on_rounded,
                      size: 12,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Nearby',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.bold,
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
        // Sent / Received Choice Chips Toggle
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 16.0,
            vertical: 10.0,
          ),
          child: Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: Center(
                    child: Text(
                      'Received (${receivedRequests.length})',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  selected: _showReceivedRequests,
                  onSelected: (selected) {
                    if (selected) {
                      setState(() {
                        _showReceivedRequests = true;
                      });
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  label: Center(
                    child: Text(
                      'Sent (${sentRequests.length})',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  selected: !_showReceivedRequests,
                  onSelected: (selected) {
                    if (selected) {
                      setState(() {
                        _showReceivedRequests = false;
                      });
                    }
                  },
                ),
              ),
            ],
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
        body:
            'You are all caught up! New intro message requests from nearby users will appear here.',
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
        body:
            'Intro requests you send to nearby people will be listed here until they respond.',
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
        body:
            'Check out the radar and scan for nearby profiles. People who like you will appear here!',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      itemCount: likes.length,
      itemBuilder: (context, index) {
        final like = likes[index];
        return ReceivedLikeTile(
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
        body:
            'Likes you send to nearby people will be listed here. You can unlike them at any time.',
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
  final MatchModel connection;
  final String currentUserId;
  final ThemeData theme;
  final bool isSelected;
  final void Function(UserModel user)? onTap;

  const MatchTile({
    super.key,
    required this.connection,
    required this.currentUserId,
    required this.theme,
    this.isSelected = false,
    this.onTap,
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
        ? DateFormat('h:mm a').format(lastMsgTimestamp)
        : '';

    Widget buildTileContent(UserModel? user, {bool isFallback = false}) {
      final isDeleted = !isFallback && (user == null || user.isAccountDeleted);
      final effectiveUser = user ??
          UserModel(
            uid: targetUserId,
            name: isFallback ? 'Connection' : 'Deleted User',
            bio: isFallback ? '' : 'This account has been deleted.',
            profilePictures: const [],
            isGhostMode: true,
            lastActive: DateTime.now(),
            isDeleted: isDeleted,
          );
      final displayName = isDeleted ? 'Deleted User' : effectiveUser.name;
      final avatarUrl = isDeleted ? '' : effectiveUser.profilePicture;

      return Container(
        decoration: BoxDecoration(
          color: isSelected
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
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
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 8.0),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: AppTheme.mediumGray,
                    backgroundImage: getUserImageProvider(avatarUrl),
                  ),
                  const SizedBox(width: 16),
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
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: hasUnread
                                      ? FontWeight.bold
                                      : FontWeight.w600,
                                  color: isDeleted ? AppTheme.textSecondary : null,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (formattedTime.isNotEmpty)
                              Text(
                                formattedTime,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: hasUnread
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.onSurfaceVariant,
                                  fontWeight: hasUnread
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  fontSize: 11,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (isOutgoing) ...[
                              Icon(
                                Icons.done_all_rounded,
                                size: 16,
                                color: lastMsgIsRead
                                    ? Colors.blue
                                    : theme.colorScheme.onSurfaceVariant
                                          .withValues(alpha: 0.6),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: Text(
                                lastMsgText != null
                                    ? (lastMsgType == 'image'
                                            ? 'Photo'
                                            : (lastMsgType == 'voiceNote'
                                                ? 'Voice Note'
                                                : lastMsgText))
                                    : 'Start chatting...',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: hasUnread
                                      ? theme.colorScheme.onSurface
                                      : theme.colorScheme.onSurfaceVariant
                                            .withValues(alpha: 0.7),
                                  fontWeight: hasUnread
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                  fontSize: 13.5,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (hasUnread) ...[
                              const SizedBox(width: 8),
                              Container(
                                width: 10,
                                height: 10,
                                decoration: const BoxDecoration(
                                  color: Colors.green,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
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

class MessageRequestTile extends ConsumerWidget {
  final MessageRequestModel request;
  final ThemeData theme;
  final Function(BuildContext, UserModel) onShowProfile;

  const MessageRequestTile({
    super.key,
    required this.request,
    required this.theme,
    required this.onShowProfile,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cardBg = theme.colorScheme.surface;
    final borderBg = theme.colorScheme.outline;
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
        return Material(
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
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: borderBg, width: 1.0),
                  ),
                  child: Text(
                    request.introMessage,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontStyle: FontStyle.italic,
                      height: 1.4,
                      color: subTextColor,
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
                          onPressed: () async {
                            final repo = ref.read(
                              interactionRepositoryProvider,
                            );
                            try {
                              await repo.declineConnectionRequest(request.id);
                              ref.invalidate(
                                connectionRequestsStreamProvider(
                                  currentUserId: currentUserId,
                                ),
                              );
                              if (context.mounted) {
                                AppFeedback.showInfo(
                                  context,
                                  'Cancelled request to ${user.name}.',
                                );
                              }
                            } catch (e) {
                              if (context.mounted) {
                                AppFeedback.showError(
                                  context,
                                  'Couldn\'t cancel this request. Please try again.',
                                );
                              }
                            }
                          },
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
                          onPressed: () async {
                            final repo = ref.read(
                              interactionRepositoryProvider,
                            );
                            try {
                              await repo.declineConnectionRequest(request.id);
                              ref.invalidate(
                                connectionRequestsStreamProvider(
                                  currentUserId: currentUserId,
                                ),
                              );
                              if (context.mounted) {
                                AppFeedback.showInfo(
                                  context,
                                  'Declined request from ${user.name}.',
                                );
                              }
                            } catch (e) {
                              if (context.mounted) {
                                AppFeedback.showError(
                                  context,
                                  'Couldn\'t decline this request. Please try again.',
                                );
                              }
                            }
                          },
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
                          onPressed: () async {
                            final repo = ref.read(
                              interactionRepositoryProvider,
                            );
                            try {
                              await repo.acceptConnectionRequest(request);
                              ref.invalidate(
                                connectionRequestsStreamProvider(
                                  currentUserId: currentUserId,
                                ),
                              );
                              ref.invalidate(
                                matchesStreamProvider(
                                  currentUserId: currentUserId,
                                ),
                              );
                              if (context.mounted) {
                                final matchId =
                                    currentUserId.compareTo(user.uid) < 0
                                        ? '${currentUserId}_${user.uid}'
                                        : '${user.uid}_$currentUserId';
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
                            } catch (e) {
                              if (context.mounted) {
                                AppFeedback.showError(
                                  context,
                                  'Couldn\'t accept this request. Please try again.',
                                );
                              }
                            }
                          },
                          icon: const Icon(Icons.check, size: 16),
                          label: Text(
                            'Accept',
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
        if (sender == null || sender.isAccountDeleted) {
          // Permanently scrub the orphan like from Firestore so it disappears from lists and counts
          Future.microtask(() async {
            try {
              await FirebaseFirestore.instance
                  .collection('likes')
                  .doc(widget.like.id)
                  .delete();
            } catch (_) {}
          });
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
                                      final matchId = widget.currentUserId.compareTo(sender.uid) < 0
                                          ? '${widget.currentUserId}_${sender.uid}'
                                          : '${sender.uid}_${widget.currentUserId}';
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => ChatScreen(
                                            matchId: matchId,
                                            targetUser: sender,
                                          ),
                                        ),
                                      );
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
                                } catch (e) {
                                  if (context.mounted) {
                                    AppFeedback.showError(
                                      context,
                                      'Couldn\'t like ${sender.name}. Please try again.',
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
                        onPressed: () {
                          final matchId =
                              widget.currentUserId.compareTo(sender.uid) < 0
                                  ? '${widget.currentUserId}_${sender.uid}'
                                  : '${sender.uid}_${widget.currentUserId}';
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ChatScreen(
                                matchId: matchId,
                                targetUser: sender,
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

    return receiverAsync.when(
      data: (receiver) {
        if (receiver == null || receiver.isAccountDeleted) {
          // Permanently scrub the orphan sent like from Firestore
          Future.microtask(() async {
            try {
              await FirebaseFirestore.instance
                  .collection('likes')
                  .doc(widget.like.id)
                  .delete();
            } catch (_) {}
          });
          return const SizedBox.shrink();
        }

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
