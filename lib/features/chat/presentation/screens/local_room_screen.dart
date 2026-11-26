import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:geolocator/geolocator.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../../core/services/storage_service.dart';
import 'package:image_picker/image_picker.dart';
import '../../data/models/message_model.dart';
import '../../data/models/proximity_room_model.dart';
import '../../data/repositories/chat_repository.dart';
import '../controllers/chat_history_pager.dart';
import '../controllers/proximity_room_chat_controller.dart';
import '../controllers/proximity_rooms_controller.dart';
import '../../../discovery/presentation/controllers/user_providers.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../../core/services/location_service.dart';
import '../../../discovery/data/models/nearby_user.dart';
import '../../../safety/data/repositories/block_service.dart';
import '../widgets/message_reaction_bar.dart';
import '../widgets/quoted_message_preview.dart';
import '../widgets/voice_note_widget.dart';

class LocalRoomScreen extends ConsumerStatefulWidget {
  final ProximityRoomModel room;
  final bool isEmbedded;
  final VoidCallback? onClose;

  const LocalRoomScreen({
    super.key,
    required this.room,
    this.isEmbedded = false,
    this.onClose,
  });

  @override
  ConsumerState<LocalRoomScreen> createState() => _LocalRoomScreenState();
}

class _LocalRoomScreenState extends ConsumerState<LocalRoomScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final _historyPager = ChatHistoryPager();
  late final FocusNode _composerFocusNode;
  ReplyToModel? _replyTo;
  bool _isSending = false;
  bool _isUploadingImage = false;
  bool _isLeaving = false;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _composerFocusNode = FocusNode(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.enter) {
          if (HardwareKeyboard.instance.isShiftPressed) {
            return KeyEventResult.ignored;
          }
          if (_hasText) {
            _sendMessage();
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
    _messageController.addListener(_onTextChanged);
    _historyPager.attachScrollTrigger(_scrollController, () {
      final live = ref
              .read(proximityRoomMessagesProvider(roomId: widget.room.id))
              .valueOrNull ??
          const <MessageModel>[];
      _historyPager.loadMore(
        repository: ref.read(chatRepositoryProvider),
        targetId: widget.room.id,
        liveMessages: live,
        isProximityRoom: true,
      );
    });
  }

  void _onTextChanged() {
    final hasText = _messageController.text.trim().isNotEmpty;
    if (hasText != _hasText) {
      setState(() => _hasText = hasText);
    }
  }

  ({double lat, double lng})? _roomCoordinates() {
    final loc = widget.room.location;
    final geopoint = loc['geopoint'];
    final lat = (loc['latitude'] as num?)?.toDouble() ??
        (geopoint is Map ? (geopoint['latitude'] as num?)?.toDouble() : null);
    final lng = (loc['longitude'] as num?)?.toDouble() ??
        (geopoint is Map ? (geopoint['longitude'] as num?)?.toDouble() : null);
    if (lat == null || lng == null) return null;
    return (lat: lat, lng: lng);
  }

  bool _isPositionInRange(Position? position) {
    if (position == null) return true;
    final coords = _roomCoordinates();
    if (coords == null) return true;
    final distance = Geolocator.distanceBetween(
      position.latitude,
      position.longitude,
      coords.lat,
      coords.lng,
    );
    // 150m buffer prevents GPS jitter and indoor drift from kicking users out
    return distance <= (widget.room.radiusInMeters + 150.0);
  }

  void _exitRoom(String feedbackMessage, {bool isSuccess = false}) {
    if (!mounted) return;
    if (isSuccess) {
      AppFeedback.showSuccess(context, feedbackMessage);
    } else {
      AppFeedback.showInfo(context, feedbackMessage);
    }
    if (widget.isEmbedded) {
      widget.onClose?.call();
    } else {
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop();
      }
    }
  }

  Future<void> _handleOutOfRange(bool isCreator) async {
    if (_isLeaving) return;
    _isLeaving = true;

    final chatRepo = ref.read(chatRepositoryProvider);

    // If message send is in-flight, wait briefly for it to complete
    if (_isSending) {
      await Future.delayed(const Duration(milliseconds: 500));
    }

    if (isCreator) {
      await chatRepo.deleteProximityRoom(widget.room.id);
      if (!mounted) return;
      ref.invalidate(proximityRoomsProvider);
    }

    _exitRoom(
      isCreator
          ? 'You moved out of range. "${widget.room.name}" was deleted.'
          : 'You moved out of this proximity room\'s range.',
    );
  }

  void _handleRoomDeletedRemotely() {
    if (_isLeaving) return;
    _isLeaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.invalidate(proximityRoomsProvider);
      _exitRoom(
        '"${widget.room.name}" was closed because the owner moved out of range.',
      );
    });
  }

  Future<void> _sendMessage({
    MessageType type = MessageType.text,
    String? mediaUrl,
    int? durationSeconds,
  }) async {
    if (_isLeaving || _isSending) return;
    final text = _messageController.text.trim();
    if (text.isEmpty && type == MessageType.text && mediaUrl == null) return;

    _messageController.clear();
    final replyPayload = _replyTo;
    setState(() {
      _hasText = false;
      _replyTo = null;
      _isSending = true;
    });

    try {
      final currentUserId =
          ref.read(authRepositoryProvider).currentUser?.uid ?? 'me';
      await ref
          .read(chatRepositoryProvider)
          .sendProximityRoomMessage(
            roomId: widget.room.id,
            senderId: currentUserId,
            text: type == MessageType.text
                ? text
                : (type == MessageType.image ? 'Photo' : 'Voice Note'),
            type: type,
            mediaUrl: mediaUrl,
            durationSeconds: durationSeconds,
            replyTo: replyPayload,
          );

      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showError(
          context,
          'Your message couldn\'t be sent. Please check your connection and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  Future<void> _pickAndSendImage() async {
    if (_isLeaving || _isUploadingImage || _isSending) return;
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: StorageService.chatImageMaxDim,
        maxHeight: StorageService.chatImageMaxDim,
        imageQuality: StorageService.uploadImageQuality,
      );
      if (!mounted || picked == null) return;

      setState(() => _isUploadingImage = true);

      final bytes = await picked.readAsBytes();
      XFileCache.set(picked.path, bytes);

      final storage = ref.read(storageServiceProvider);
      final mediaUrl = await storage.uploadImage(
        filePath: picked.path,
        fileBytes: bytes,
        fileName: picked.name,
        folder: 'chats',
        target: StorageTarget.cloudflareR2,
      );

      await _sendMessage(
        type: MessageType.image,
        mediaUrl: mediaUrl,
      );
    } catch (e) {
      if (mounted) {
        AppFeedback.showError(
          context,
          e is StorageUploadException
              ? e.message
              : 'Failed to upload image. Please try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUploadingImage = false);
      }
    }
  }

  @override
  void dispose() {
    _messageController.removeListener(_onTextChanged);
    _composerFocusNode.dispose();
    _messageController.dispose();
    _scrollController.dispose();
    _historyPager.dispose();
    super.dispose();
  }

  Future<void> _confirmDeleteRoom() async {
    final confirm = await AppDialogs.showConfirmDialog(
      context: context,
      title: 'Delete Chat Zone?',
      content:
          'Are you sure you want to delete "${widget.room.name}"? This will permanently close the chat room for everyone nearby.',
      cancelText: 'Cancel',
      confirmText: 'Delete',
      isDestructive: true,
    );

    if (confirm == true && mounted) {
      _isLeaving = true;
      final chatRepo = ref.read(chatRepositoryProvider);
      await chatRepo.deleteProximityRoom(widget.room.id);
      if (!mounted) return;
      ref.invalidate(proximityRoomsProvider);
      _exitRoom('Proximity room deleted.', isSuccess: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';
    final isCreator = widget.room.creatorId == currentUserId;

    ref.listen<AsyncValue<Position>>(userPositionProvider, (previous, next) {
      final position = next.valueOrNull;
      if (position != null && !_isPositionInRange(position)) {
        _handleOutOfRange(isCreator);
      }
    });

    ref.listen<AsyncValue<bool>>(
      proximityRoomExistsProvider(widget.room.id),
      (previous, next) {
        if (next.valueOrNull == false && !_isLeaving) {
          _handleRoomDeletedRemotely();
        }
      },
    );

    final positionAsync = ref.watch(userPositionProvider);
    final isInRange = _isPositionInRange(positionAsync.valueOrNull);
    if (!isInRange && !_isLeaving) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _handleOutOfRange(isCreator);
      });
    }

    final isInRoom = isInRange;
    final messagesAsync = ref.watch(
      proximityRoomMessagesProvider(roomId: widget.room.id),
    );

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isEmbedded,
        leading: widget.isEmbedded && widget.onClose != null
            ? IconButton(
                icon: const Icon(Icons.close_rounded, size: 20),
                tooltip: 'Close room',
                onPressed: widget.onClose,
              )
            : null,
        titleSpacing: widget.isEmbedded ? (widget.onClose != null ? 0 : 16) : 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.room.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            Text(
              'Proximity Chat Room',
              style: GoogleFonts.inter(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          if (isCreator)
            IconButton(
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: AppTheme.heartRed,
              ),
              tooltip: 'Delete Room',
              onPressed: _confirmDeleteRoom,
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(color: theme.scaffoldBackgroundColor),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              children: [
                AnimatedContainer(
              duration: const Duration(milliseconds: 350),
              height: isInRoom ? 0 : 70,
              curve: Curves.easeInOut,
              color: isDark
                  ? Colors.white.withValues(alpha: 0.07)
                  : Colors.black.withValues(alpha: 0.05),
              child: isInRoom
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                      child: Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'You left the ${widget.room.name} zone.',
                              style: GoogleFonts.inter(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),

            Expanded(
              child: !isInRoom
                  ? _buildLeftZoneState(theme)
                  : messagesAsync.when(
                      data: (rawRoomMessages) {
                        final blockedUsers = ref
                                .watch(
                                  blockedUsersStreamProvider(
                                    currentUserId: currentUserId,
                                  ),
                                )
                                .valueOrNull ??
                            const <String>[];
                        final roomMessages = blockedUsers.isEmpty
                            ? rawRoomMessages
                            : rawRoomMessages
                                .where((m) => !blockedUsers.contains(m.senderId))
                                .toList();
                        if (roomMessages.isEmpty) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 24.0),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(18),
                                    decoration: BoxDecoration(
                                      color: AppTheme.darkGray,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: AppTheme.borderGray, width: 0.8),
                                    ),
                                    child: const Icon(Icons.forum_outlined, size: 36, color: Colors.white70),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    'Welcome to ${widget.room.name}',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.inter(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 17,
                                      color: Colors.white,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Anyone within ${widget.room.radiusInMeters.round()}m can chat here in real time.\nBe the first to say hello.',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.inter(
                                      color: AppTheme.textSecondary,
                                      fontSize: 13,
                                      height: 1.4,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  MouseRegion(
                                    cursor: SystemMouseCursors.click,
                                    child: ActionChip(
                                      label: Text(
                                        'Hey everyone!',
                                        style: GoogleFonts.inter(
                                          fontSize: 12.5,
                                          color: Colors.white,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      backgroundColor: AppTheme.darkGray,
                                      side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
                                      onPressed: () {
                                        _messageController.text = 'Hey everyone!';
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                        return ListenableBuilder(
                          listenable: _historyPager,
                          builder: (context, _) {
                            final combined = _historyPager.mergeWithLive(roomMessages);
                            final showLoadMore =
                                _historyPager.canLoadMore(rawRoomMessages);
                            return ListView.builder(
                              controller: _scrollController,
                              reverse: true,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 16,
                              ),
                              itemCount:
                                  combined.length + (showLoadMore ? 1 : 0),
                              itemBuilder: (context, index) {
                                if (showLoadMore && index == combined.length) {
                                  return _historyPager.buildLoadMoreIndicator(
                                    onPressed: () => _historyPager.loadMore(
                                      repository:
                                          ref.read(chatRepositoryProvider),
                                      targetId: widget.room.id,
                                      liveMessages: rawRoomMessages,
                                      isProximityRoom: true,
                                    ),
                                  );
                                }
                                final message = combined[index];
                                final currentUserId =
                                    ref
                                        .watch(authRepositoryProvider)
                                        .currentUser
                                        ?.uid ??
                                    '';
                                final isMe = message.senderId == currentUserId;

                                final isConsecutive = index + 1 < combined.length &&
                                    combined[index + 1].senderId ==
                                        message.senderId &&
                                    message.timestamp
                                            .difference(
                                              combined[index + 1].timestamp,
                                            )
                                            .inMinutes
                                            .abs() <
                                        2;

                                final isFirstOfDay =
                                    index == combined.length - 1 ||
                                        _isDifferentDay(
                                          message.timestamp,
                                          combined[index + 1].timestamp,
                                        );

                                final messageWidget = _buildGroupMessageItem(
                                  message,
                                  isMe,
                                  message.senderId,
                                  theme,
                                  isConsecutive: isConsecutive,
                                );

                                if (isFirstOfDay) {
                                  return Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _buildDateDivider(message.timestamp),
                                      messageWidget,
                                    ],
                                  );
                                }
                                return messageWidget;
                              },
                            );
                          },
                        );
                      },
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (err, _) =>
                          Center(child: Text('We couldn\'t load messages right now. Please try again.')),
                    ),
            ),

            if (_replyTo != null)
              QuotedMessageInputPreview(
                replyTo: _replyTo!,
                onCancel: () {
                  setState(() {
                    _replyTo = null;
                  });
                },
              ),

            if (isInRoom) _buildInputArea(theme),
          ],
        ),
      ),
    ),
  ),
);
}

  Widget _buildLeftZoneState(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isDark
                    ? Colors.white.withValues(alpha: 0.07)
                    : Colors.black.withValues(alpha: 0.05),
              ),
              child: Icon(
                Icons.location_off_rounded,
                size: 64,
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.5,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Out of Range',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'This room is only active within ${widget.room.radiusInMeters.round()} meters. Move back within range to continue chatting.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _isDifferentDay(DateTime date1, DateTime date2) {
    return date1.year != date2.year ||
        date1.month != date2.month ||
        date1.day != date2.day;
  }

  Widget _buildDateDivider(DateTime timestamp) {
    final now = DateTime.now();
    final isToday = timestamp.year == now.year &&
        timestamp.month == now.month &&
        timestamp.day == now.day;
    final yesterday = now.subtract(const Duration(days: 1));
    final isYesterday = timestamp.year == yesterday.year &&
        timestamp.month == yesterday.month &&
        timestamp.day == yesterday.day;

    final text = isToday
        ? 'Today'
        : (isYesterday
            ? 'Yesterday'
            : DateFormat('MMMM d, yyyy').format(timestamp));

    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 14),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(
          color: AppTheme.darkGray,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.borderGray, width: 0.8),
        ),
        child: Text(
          text,
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildGroupMessageItem(
    MessageModel message,
    bool isMe,
    String senderId,
    ThemeData theme, {
    bool isConsecutive = false,
  }) {
    return Consumer(
      builder: (context, ref, child) {
        final senderAsync = ref.watch(userProfileProvider(senderId));
        final sender = senderAsync.valueOrNull;
        final senderName = isMe ? 'You' : (sender?.name ?? 'Member');

        return Dismissible(
          key: Key('preply_${message.id}'),
          direction: DismissDirection.startToEnd,
          confirmDismiss: (_) async {
            HapticFeedback.lightImpact();
            setState(() {
              _replyTo = ReplyToModel(
                messageId: message.id,
                senderName: senderName,
                text: message.text,
              );
            });
            return false;
          },
          background: Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.only(left: 16),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.darkGray,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.borderGray, width: 0.8),
              ),
              child: const Icon(Icons.reply_rounded, color: Colors.white, size: 18),
            ),
          ),
          child: GestureDetector(
            onLongPress: () {
              MessageReactionBar.show(
                context: context,
                message: message,
                isMe: isMe,
                onReactionSelected: (emoji) {
                  final currentUserId =
                      ref.read(authRepositoryProvider).currentUser?.uid ?? '';
                  ref
                      .read(chatRepositoryProvider)
                      .toggleReaction(
                        matchId: widget.room.id,
                        messageId: message.id,
                        userId: currentUserId,
                        emoji: emoji,
                        isProximityRoom: true,
                      );
                },
                onReply: () {
                  setState(() {
                    _replyTo = ReplyToModel(
                      messageId: message.id,
                      senderName: senderName,
                      text: message.text,
                    );
                  });
                },
                onDelete: () {
                  ref
                      .read(chatRepositoryProvider)
                      .deleteMessage(
                        matchId: widget.room.id,
                        messageId: message.id,
                        isProximityRoom: true,
                        mediaUrl: message.mediaUrl,
                      );
                },
              );
            },
            child: _buildGroupMessageBubble(
              message,
              isMe,
              senderId,
              sender,
              theme,
              isConsecutive: isConsecutive,
            ),
          ),
        );
      },
    );
  }

  Widget _buildGroupMessageBubble(
    MessageModel message,
    bool isMe,
    String senderId,
    UserModel? sender,
    ThemeData theme, {
    bool isConsecutive = false,
  }) {
    final bubbleColor = isMe ? Colors.white : AppTheme.darkGray;
    final textColor = isMe ? Colors.black : Colors.white;

    final align = isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final margin = isMe
        ? EdgeInsets.only(
            left: 64,
            top: isConsecutive ? 1.5 : 4,
            bottom: isConsecutive ? 1.5 : 3,
          )
        : EdgeInsets.only(
            right: 64,
            top: isConsecutive ? 1.5 : 4,
            bottom: isConsecutive ? 1.5 : 3,
          );

    final formattedTime = DateFormat('h:mm a').format(message.timestamp);
    final avatarUrl = sender?.profilePicture ?? '';

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: margin,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isMe) ...[
                  if (!isConsecutive)
                    CircleAvatar(
                      radius: 16,
                      backgroundImage: getUserImageProvider(avatarUrl),
                    )
                  else
                    const SizedBox(width: 32),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Column(
                    crossAxisAlignment: align,
                    children: [
                      if (!isConsecutive)
                        Padding(
                          padding: EdgeInsets.only(
                            left: isMe ? 0 : 4.0,
                            right: isMe ? 4.0 : 0,
                            bottom: 3.0,
                          ),
                          child: Text(
                            isMe ? 'You' : (sender?.name ?? 'Member'),
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: message.isDeleted
                              ? AppTheme.subtleGray
                              : bubbleColor,
                          borderRadius: BorderRadius.only(
                            topLeft: const Radius.circular(AppTheme.radiusLg),
                            topRight: const Radius.circular(AppTheme.radiusLg),
                            bottomLeft: Radius.circular(isMe ? AppTheme.radiusLg : AppTheme.radiusXs),
                            bottomRight: Radius.circular(isMe ? AppTheme.radiusXs : AppTheme.radiusLg),
                          ),
                          border: isMe
                              ? null
                              : Border.all(
                                  color: AppTheme.borderGray,
                                  width: 0.8,
                                ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (message.replyTo != null)
                              QuotedMessageBubbleCard(
                                replyTo: message.replyTo!,
                                isMe: isMe,
                              ),

                            if (message.isDeleted)
                              Text(
                                'This message was deleted',
                                style: GoogleFonts.inter(
                                  color: textColor.withValues(alpha: 0.6),
                                  fontStyle: FontStyle.italic,
                                  fontSize: 13.5,
                                ),
                              )
                            else if (message.type == MessageType.image &&
                                message.mediaUrl != null)
                              GestureDetector(
                                onTap: () => showFullScreenPhotoViewer(
                                  context,
                                  [message.mediaUrl!],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: SizedBox(
                                    width: 200,
                                    height: 200,
                                    child: Image(
                                      image: getUserImageProvider(
                                        message.mediaUrl!,
                                      ),
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                              )
                            else if (message.type == MessageType.voiceNote)
                              VoiceNoteBubblePlayer(
                                audioUrl: message.mediaUrl,
                                durationSeconds: message.durationSeconds ?? 5,
                                isMe: isMe,
                              )
                            else
                              Text(
                                message.text,
                                style: GoogleFonts.inter(
                                  color: textColor,
                                  fontSize: 15,
                                  height: 1.35,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4.0),
                        child: Text(
                          formattedTime,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 10,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            if (message.reactions.isNotEmpty)
              Positioned(
                bottom: 14,
                right: isMe ? null : -8,
                left: isMe ? -8 : null,
                child: MessageReactionDisplay(reactions: message.reactions),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputArea(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: const BoxDecoration(
        color: AppTheme.black,
        border: Border(top: BorderSide(color: AppTheme.borderGray, width: 0.8)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // Media Attachment Button
            Container(
              margin: const EdgeInsets.only(bottom: 2),
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppTheme.darkGray,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.borderGray, width: 0.8),
              ),
              child: IconButton(
                icon: _isUploadingImage
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(
                        Icons.add_photo_alternate_outlined,
                        color: AppTheme.textSecondary,
                        size: 20,
                      ),
                onPressed: (_isUploadingImage || _isSending || _isLeaving)
                    ? null
                    : _pickAndSendImage,
                tooltip: 'Attach photo',
                padding: EdgeInsets.zero,
              ),
            ),
            const SizedBox(width: 10),

            // Message Input Capsule
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                decoration: BoxDecoration(
                  color: AppTheme.darkGray,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AppTheme.borderGray, width: 0.8),
                ),
                padding: const EdgeInsets.only(
                  left: 16,
                  right: 6,
                  top: 2,
                  bottom: 2,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        focusNode: _composerFocusNode,
                        controller: _messageController,
                        textCapitalization: TextCapitalization.sentences,
                        maxLines: 5,
                        minLines: 1,
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontSize: 14,
                          height: 1.4,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Share something with the room...',
                          hintStyle: GoogleFonts.inter(
                            color: AppTheme.textTertiary,
                            fontSize: 14,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          errorBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 11,
                          ),
                          filled: false,
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Circular Send Button
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: _hasText
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: IconButton(
                          onPressed: _hasText && !_isSending && !_isLeaving
                              ? () => _sendMessage()
                              : null,
                          tooltip: _hasText ? 'Send' : null,
                          padding: EdgeInsets.zero,
                          icon: _isSending
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.black,
                                  ),
                                )
                              : Icon(
                                  Icons.arrow_upward_rounded,
                                  color: _hasText
                                      ? Colors.black
                                      : AppTheme.textTertiary,
                                  size: 18,
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
