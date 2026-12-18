import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import '../../../../core/utils/date_time_utils.dart';
import 'package:geolocator/geolocator.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../../core/services/storage_service.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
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
import '../widgets/chat_common_widgets.dart';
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
  final Map<String, GlobalKey> _messageKeys = {};
  late final FocusNode _composerFocusNode;
  ReplyToModel? _replyTo;
  bool _isSending = false;
  bool _isUploadingImage = false;
  bool _isLeaving = false;
  bool _hasText = false;
  bool _isScrolledUp = false;
  String? _highlightedMessageId;
  Timer? _highlightTimer;

  @override
  void initState() {
    super.initState();
    _composerFocusNode = FocusNode(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.escape &&
              _replyTo != null) {
            setState(() => _replyTo = null);
            return KeyEventResult.handled;
          } else if (event.logicalKey == LogicalKeyboardKey.enter) {
            if (HardwareKeyboard.instance.isShiftPressed) {
              return KeyEventResult.ignored;
            }
            if (_hasText) {
              _sendMessage();
            }
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
    );
    _messageController.addListener(_onTextChanged);
    _scrollController.addListener(_onScrollChanged);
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

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final scrolledUp = _scrollController.offset > 180;
    if (scrolledUp != _isScrolledUp) {
      setState(() => _isScrolledUp = scrolledUp);
    }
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
    if (widget.isEmbedded) {
      widget.onClose?.call();
      if (isSuccess) {
        AppFeedback.showSuccess(context, feedbackMessage);
      } else {
        AppFeedback.showInfo(context, feedbackMessage);
      }
      return;
    }

    final navigator = Navigator.of(context);
    final targetContext = navigator.context;
    if (navigator.canPop()) {
      navigator.pop();
    }
    if (targetContext.mounted) {
      if (isSuccess) {
        AppFeedback.showSuccess(targetContext, feedbackMessage);
      } else {
        AppFeedback.showInfo(targetContext, feedbackMessage);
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
          ? 'You left the area, so "${widget.room.name}" closed.'
          : 'You moved out of range for this room.',
    );
  }

  void _handleRoomDeletedRemotely() {
    if (_isLeaving) return;
    _isLeaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.invalidate(proximityRoomsProvider);
      _exitRoom(
        '"${widget.room.name}" closed because its owner left the area.',
      );
    });
  }

  Future<void> _sendMessage({
    MessageType type = MessageType.text,
    String? mediaUrl,
    int? durationSeconds,
    String? overrideText,
  }) async {
    if (_isLeaving || _isSending) return;
    final text = overrideText?.trim() ?? _messageController.text.trim();
    if (text.isEmpty && type == MessageType.text && mediaUrl == null) return;

    if (overrideText == null) {
      _messageController.clear();
    }
    final replyPayload = _replyTo;
    setState(() {
      if (overrideText == null) _hasText = false;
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
                : (type == MessageType.image
                    ? (text.isNotEmpty ? text : 'Photo')
                    : 'Voice Note'),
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
        if (overrideText == null && type == MessageType.text) {
          _messageController.text = text;
          _messageController.selection = TextSelection.fromPosition(
            TextPosition(offset: text.length),
          );
          setState(() {
            _hasText = true;
            _replyTo ??= replyPayload;
          });
        }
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
      ImageSource? source = ImageSource.gallery;
      if (!kIsWeb) {
        source = await showChatImageSourceSheet(context);
        if (!mounted || source == null) return;
      }

      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        maxWidth: StorageService.chatImageMaxDim,
        maxHeight: StorageService.chatImageMaxDim,
        imageQuality: StorageService.uploadImageQuality,
      );
      if (!mounted || picked == null) return;

      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      XFileCache.set(picked.path, bytes);

      final preview = await showChatPhotoPreviewSheet(
        context,
        imageBytes: bytes,
        recipientLabel: widget.room.name,
      );
      if (!mounted || preview == null || !preview.send) return;

      setState(() => _isUploadingImage = true);

      final storage = ref.read(storageServiceProvider);
      final rawName = picked.name.trim().isEmpty ? 'image.jpg' : picked.name.trim();
      final mediaUrl = await storage.uploadImage(
        filePath: picked.path,
        fileBytes: bytes,
        fileName: '${const Uuid().v4()}_$rawName',
        folder: 'chats',
        target: StorageTarget.cloudflareR2,
      );

      await _sendMessage(
        type: MessageType.image,
        mediaUrl: mediaUrl,
        overrideText: preview.caption.isEmpty ? 'Photo' : preview.caption,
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

  void _jumpToMessageById(
    String targetId,
    List<MessageModel> loadedMessages, {
    required List<MessageModel> liveMessages,
  }) {
    final idx = loadedMessages.indexWhere((m) => m.id == targetId);
    if (idx < 0) {
      if (_historyPager.canLoadMore(liveMessages)) {
        _historyPager.loadMore(
          repository: ref.read(chatRepositoryProvider),
          targetId: widget.room.id,
          liveMessages: liveMessages,
          isProximityRoom: true,
        );
        AppFeedback.showInfo(context, 'Loading earlier messages...');
      }
      return;
    }

    _highlightTimer?.cancel();
    setState(() => _highlightedMessageId = targetId);
    _highlightTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _highlightedMessageId = null);
    });

    final ctx = _messageKeys[targetId]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.45,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
      return;
    }

    if (_scrollController.hasClients && loadedMessages.length > 1) {
      final maxExtent = _scrollController.position.maxScrollExtent;
      final approxOffset = (idx / (loadedMessages.length - 1)) * maxExtent;
      _scrollController.jumpTo(approxOffset.clamp(0.0, maxExtent));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final delayedCtx = _messageKeys[targetId]?.currentContext;
        if (delayedCtx != null) {
          Scrollable.ensureVisible(
            delayedCtx,
            alignment: 0.45,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _messageController.removeListener(_onTextChanged);
    _scrollController.removeListener(_onScrollChanged);
    _composerFocusNode.dispose();
    _messageController.dispose();
    _scrollController.dispose();
    _historyPager.dispose();
    super.dispose();
  }

  Future<void> _confirmDeleteRoom() async {
    final confirm = await AppDialogs.showConfirmDialog(
      context: context,
      title: 'Close Room?',
      content: 'Close "${widget.room.name}" for everyone here?',
      cancelText: 'Cancel',
      confirmText: 'Close',
      isDestructive: true,
    );

    if (confirm == true && mounted) {
      _isLeaving = true;
      final chatRepo = ref.read(chatRepositoryProvider);
      await chatRepo.deleteProximityRoom(widget.room.id);
      if (!mounted) return;
      ref.invalidate(proximityRoomsProvider);
      _exitRoom('Room closed.', isSuccess: true);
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

    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        scaffoldStyle: .delta(backgroundColor: AppTheme.black),
        childPad: false,
        header: FHeader.nested(
          titleAlignment: Alignment.centerLeft,
          prefixes: [
            if (widget.isEmbedded && widget.onClose != null)
              Tooltip(
                message: 'Close room',
                child: FHeaderAction.x(onPress: widget.onClose),
              )
            else if (!widget.isEmbedded)
              FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
          ],
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.room.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.sora(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: AppTheme.textPrimaryColor(context),
                ),
              ),
              Text(
                'Chat Room',
                style: AppTheme.sora(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          suffixes: [
            if (isCreator)
              Tooltip(
                message: 'Delete Room',
                child: FHeaderAction(
                  icon: const Icon(
                    FLucideIcons.trash2,
                    color: AppTheme.heartRed,
                  ),
                  onPress: _confirmDeleteRoom,
                ),
              ),
          ],
        ),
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
                      ? AppTheme.textPrimaryColor(context).withValues(alpha: 0.07)
                      : AppTheme.scaffoldBackgroundColor(context).withValues(alpha: 0.05),
                  child: isInRoom
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16.0),
                          child: Row(
                            children: [
                              Icon(
                                FLucideIcons.triangleAlert,
                                size: 18,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'You left the ${widget.room.name} zone.',
                                  style: AppTheme.sora(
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
                                    .where(
                                      (m) => !blockedUsers.contains(m.senderId),
                                    )
                                    .toList();
                            if (roomMessages.isEmpty) {
                              return Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24.0,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 68,
                                        height: 68,
                                        decoration: BoxDecoration(
                                          color: AppTheme.darkGray,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: AppTheme.borderGray,
                                            width: 0.9,
                                          ),
                                        ),
                                        child: Icon(
                                          FLucideIcons.messagesSquare,
                                          size: 30,
                                          color: AppTheme.textTertiaryColor(context),
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        'Welcome to ${widget.room.name}',
                                        textAlign: TextAlign.center,
                                        style: AppTheme.sora(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 17,
                                          color: AppTheme.textPrimaryColor(context),
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Anyone within ${widget.room.radiusInMeters.round()}m can chat here.\nSay hello first.',
                                        textAlign: TextAlign.center,
                                        style: AppTheme.sora(
                                          color: AppTheme.textSecondary,
                                          fontSize: 13,
                                          height: 1.4,
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      AroundUPressScale(
                                        enableHaptics: true,
                                        child: FButton(
                                          variant: .outline,
                                          size: .sm,
                                          mainAxisSize: .min,
                                          onPress: () {
                                            _messageController.text =
                                                'Hey everyone!';
                                          },
                                          child: Text(
                                            'Hey everyone!',
                                          style: AppTheme.sora(
                                            fontSize: 12.5,
                                            color: AppTheme.textPrimaryColor(context),
                                            fontWeight: FontWeight.w500,
                                          ),
                                          ),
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
                                final combined = _historyPager.mergeWithLive(
                                  roomMessages,
                                );
                                final showLoadMore =
                                    _historyPager.canLoadMore(rawRoomMessages);
                                return Stack(
                                  children: [
                                    ListView.builder(
                                      controller: _scrollController,
                                      reverse: true,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 16,
                                      ),
                                      itemCount:
                                          combined.length + (showLoadMore ? 1 : 0),
                                      itemBuilder: (context, index) {
                                        if (showLoadMore &&
                                            index == combined.length) {
                                          return _historyPager
                                              .buildLoadMoreIndicator(
                                            onPressed: () =>
                                                _historyPager.loadMore(
                                              repository: ref.read(
                                                chatRepositoryProvider,
                                              ),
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
                                        final isMe =
                                            message.senderId == currentUserId;

                                        final isConsecutive =
                                            index + 1 < combined.length &&
                                                combined[index + 1].senderId ==
                                                    message.senderId &&
                                                message.timestamp
                                                        .difference(
                                                          combined[index + 1]
                                                              .timestamp,
                                                        )
                                                        .inMinutes
                                                        .abs() <
                                                    2;

                                        final isFirstOfDay =
                                            index == combined.length - 1 ||
                                                isDifferentLocalDay(
                                                  message.timestamp,
                                                  combined[index + 1].timestamp,
                                                );

                                        final messageWidget =
                                            _buildGroupMessageItem(
                                          message,
                                          isMe,
                                          message.senderId,
                                          theme,
                                          isConsecutive: isConsecutive,
                                          onTapQuote: message.replyTo != null
                                              ? () => _jumpToMessageById(
                                                    message.replyTo!.messageId,
                                                    combined,
                                                    liveMessages: rawRoomMessages,
                                                  )
                                              : null,
                                        );

                                        if (isFirstOfDay) {
                                          return Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              ChatDateDivider(
                                                timestamp: message.timestamp,
                                              ),
                                              messageWidget,
                                            ],
                                          );
                                        }
                                        return messageWidget;
                                      },
                                    ),
                                    if (_isScrolledUp)
                                      Positioned(
                                        right: 16,
                                        bottom: 14,
                                        child: ChatScrollToBottomButton(
                                          onPressed: () {
                                            if (_scrollController.hasClients) {
                                              _scrollController.animateTo(
                                                0.0,
                                                duration: const Duration(
                                                  milliseconds: 260,
                                                ),
                                                curve: Curves.easeOutCubic,
                                              );
                                            }
                                          },
                                        ),
                                      ),
                                  ],
                                );
                              },
                            );
                          },
                          loading: () => const AroundULoadingView(),
                          error: (err, _) => ChatStreamErrorView(
                            message: 'Couldn\'t load room messages right now.',
                            onRetry: () => ref.invalidate(
                              proximityRoomMessagesProvider(
                                roomId: widget.room.id,
                              ),
                            ),
                          ),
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
    return AroundUEmptyState(
      icon: FLucideIcons.mapPinOff,
      title: 'Out of Range',
      description:
          'Move back within ${widget.room.radiusInMeters.round()}m to keep chatting.',
    );
  }

  Widget _buildGroupMessageItem(
    MessageModel message,
    bool isMe,
    String senderId,
    ThemeData theme, {
    bool isConsecutive = false,
    VoidCallback? onTapQuote,
  }) {
    return Consumer(
      builder: (context, ref, child) {
        final senderAsync = ref.watch(userProfileProvider(senderId));
        final sender = senderAsync.valueOrNull;
        final senderName = isMe ? 'You' : (sender?.name ?? 'Member');
        final currentUserId =
            ref.watch(authRepositoryProvider).currentUser?.uid ?? '';

        void openSheet() {
          MessageReactionBar.show(
            context: context,
            message: message,
            isMe: isMe,
            currentUserId: currentUserId,
            onReactionSelected: (emoji) {
              ref.read(chatRepositoryProvider).toggleReaction(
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
              _composerFocusNode.requestFocus();
            },
            onDelete: () {
              ref.read(chatRepositoryProvider).deleteMessage(
                    matchId: widget.room.id,
                    messageId: message.id,
                    isProximityRoom: true,
                    mediaUrl: message.mediaUrl,
                  );
            },
          );
        }

        return KeyedSubtree(
          key: _messageKeys.putIfAbsent(message.id, () => GlobalKey()),
          child: Dismissible(
            key: Key('preply_${message.id}'),
            direction: message.isDeleted
                ? DismissDirection.none
                : DismissDirection.startToEnd,
            confirmDismiss: (_) async {
              HapticFeedback.lightImpact();
              setState(() {
                _replyTo = ReplyToModel(
                  messageId: message.id,
                  senderName: senderName,
                  text: message.text,
                );
              });
              _composerFocusNode.requestFocus();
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
                child: Icon(FLucideIcons.reply, color: AppTheme.textPrimaryColor(context), size: 16),
              ),
            ),
            child: GestureDetector(
              onLongPress: openSheet,
              onSecondaryTapUp: (_) => openSheet(),
              onDoubleTap: message.isDeleted
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      ref.read(chatRepositoryProvider).toggleReaction(
                            matchId: widget.room.id,
                            messageId: message.id,
                            userId: currentUserId,
                            emoji: '❤️',
                            isProximityRoom: true,
                          );
                    },
              child: _buildGroupMessageBubble(
                message,
                isMe,
                senderId,
                sender,
                theme,
                isConsecutive: isConsecutive,
                isHighlighted: _highlightedMessageId == message.id,
                onTapQuote: onTapQuote,
                onTapReaction: openSheet,
              ),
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
    bool isHighlighted = false,
    VoidCallback? onTapQuote,
    VoidCallback? onTapReaction,
  }) {
    final bubbleColor = isMe
        ? AppTheme.textPrimaryColor(context)
        : AppTheme.cardBackgroundColor(context);
    final textColor = isMe
        ? AppTheme.scaffoldBackgroundColor(context)
        : AppTheme.textPrimaryColor(context);
    final isJumbo = !message.isDeleted &&
        message.type == MessageType.text &&
        message.replyTo == null &&
        isJumboEmojiMessage(message.text);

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

    final formattedTime = formatLocalTime(message.timestamp);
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
                    AroundUAvatar(
                      imageUrl: avatarUrl,
                      size: 32,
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
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        padding: isJumbo
                            ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
                            : const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                        decoration: isJumbo
                            ? BoxDecoration(
                                color: isHighlighted
                                    ? Colors.amber.withValues(alpha: 0.16)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                              )
                            : BoxDecoration(
                                color: message.isDeleted
                                    ? AppTheme.subtleGray
                                    : bubbleColor,
                                borderRadius: BorderRadius.only(
                                  topLeft: const Radius.circular(AppTheme.radiusLg),
                                  topRight: const Radius.circular(AppTheme.radiusLg),
                                  bottomLeft: Radius.circular(isMe ? AppTheme.radiusLg : AppTheme.radiusXs),
                                  bottomRight: Radius.circular(isMe ? AppTheme.radiusXs : AppTheme.radiusLg),
                                ),
                                border: isHighlighted
                                    ? Border.all(color: Colors.amberAccent, width: 1.8)
                                    : isMe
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
                                onTap: onTapQuote,
                              ),

                            if (message.isDeleted)
                              Text(
                                'This message was deleted',
                                style: AppTheme.sora(
                                  color: textColor.withValues(alpha: 0.6),
                                  fontSize: 13.5,
                                ).copyWith(fontStyle: FontStyle.italic),
                              )
                            else if (message.type == MessageType.image &&
                                message.mediaUrl != null)
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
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
                                  ),
                                  if (message.text.trim().isNotEmpty &&
                                      message.text != 'Photo') ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      message.text,
                                      style: AppTheme.sora(
                                        color: textColor,
                                        fontSize: 14.5,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ],
                              )
                            else if (message.type == MessageType.voiceNote)
                              VoiceNoteBubblePlayer(
                                audioUrl: message.mediaUrl,
                                durationSeconds: message.durationSeconds ?? 5,
                                isMe: isMe,
                              )
                            else if (isJumbo)
                              Text(
                                message.text.trim(),
                                style: const TextStyle(fontSize: 32, height: 1.15),
                              )
                            else
                              Text(
                                message.text,
                                style: AppTheme.sora(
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
                child: MessageReactionDisplay(
                  reactions: message.reactions,
                  onTap: onTapReaction,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputArea(ThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.scaffoldBackgroundColor(context),
        border: Border(top: BorderSide(color: AppTheme.borderColor(context), width: 0.8)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Media Attachment Button
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Tooltip(
                  message: 'Attach photo',
                  child: AroundUPressScale(
                    enableHaptics: true,
                    child: FButton.icon(
                      variant: .secondary,
                      size: .md,
                      onPress: (_isUploadingImage || _isSending || _isLeaving)
                          ? null
                          : _pickAndSendImage,
                      child: _isUploadingImage
                          ? const FCircularProgress(size: .sm)
                          : Icon(
                              FLucideIcons.imagePlus,
                              color: AppTheme.textSecondaryColor(context),
                              size: 18,
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),

              // Message Input Capsule
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  decoration: BoxDecoration(
                    color: AppTheme.componentSurfaceColor(context),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: AppTheme.borderColor(context), width: 0.9),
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
                          style: AppTheme.sora(
                            color: AppTheme.textPrimaryColor(context),
                            fontSize: 14,
                            height: 1.4,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Share something with the room...',
                            hintStyle: AppTheme.sora(
                              color: AppTheme.textTertiaryColor(context),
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
                        child: AroundUPressScale(
                          enableHaptics: true,
                          onTap: _hasText && !_isSending && !_isLeaving
                              ? () => _sendMessage()
                              : null,
                          child: Tooltip(
                            message: _hasText ? 'Send' : '',
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: _hasText
                                    ? AppTheme.accentWhite
                                    : AppTheme.borderColor(context).withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: _isSending
                                  ? Center(
                                      child: SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: AppTheme.textPrimaryColor(context),
                                        ),
                                      ),
                                    )
                                  : Icon(
                                      FLucideIcons.arrowUp,
                                      color: _hasText
                                          ? AppTheme.black
                                          : AppTheme.textTertiaryColor(context),
                                      size: 17,
                                    ),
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
      ),
    );
  }
}
