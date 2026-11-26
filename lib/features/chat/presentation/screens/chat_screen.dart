import 'dart:async';
import '../../../../core/config/supabase_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../../core/services/storage_service.dart';
import 'package:image_picker/image_picker.dart';
import '../../../discovery/data/models/nearby_user.dart';
import '../../data/models/message_model.dart';
import '../../data/repositories/chat_repository.dart';
import '../controllers/chat_history_pager.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../connections/data/repositories/interaction_repository.dart';
import '../../../safety/data/repositories/block_service.dart';
import '../widgets/message_reaction_bar.dart';
import '../widgets/quoted_message_preview.dart';
import '../widgets/voice_note_widget.dart';
import '../../../discovery/presentation/widgets/profile_detail_sheet.dart';

class ChatScreen extends ConsumerStatefulWidget {
  final String matchId;
  final UserModel targetUser;
  final bool isEmbedded;
  final VoidCallback? onClose;

  const ChatScreen({
    super.key,
    required this.matchId,
    required this.targetUser,
    this.isEmbedded = false,
    this.onClose,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final _historyPager = ChatHistoryPager();
  late final FocusNode _composerFocusNode;
  ReplyToModel? _replyTo;
  bool _isSending = false;
  bool _isUploadingImage = false;
  String? _lastMarkedLatestUnreadId;
  bool _lastTypingState = false; // Track previous typing state to avoid redundant writes
  bool _hasText = false;
  Timer? _typingTimer; // Auto-clear typing indicator after inactivity
  Timer? _typingDebounce; // Debounce "start typing" writes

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
    // Mark incoming messages as read when chat opens
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _markAsRead();
    });

    _messageController.addListener(_onTextChanged);
    _historyPager.attachScrollTrigger(_scrollController, () {
      final live = ref
              .read(messagesStreamProvider(matchId: widget.matchId))
              .valueOrNull ??
          const <MessageModel>[];
      _historyPager.loadMore(
        repository: ref.read(chatRepositoryProvider),
        targetId: widget.matchId,
        liveMessages: live,
      );
    });
  }

  void _onTextChanged() {
    final hasText = _messageController.text.trim().isNotEmpty;
    if (hasText != _hasText) {
      setState(() => _hasText = hasText);
    }

    final isTyping = hasText;

    // Reset the auto-off timer on every keystroke
    _typingTimer?.cancel();
    if (isTyping) {
      // Auto-clear typing after 5 seconds of inactivity
      _typingTimer = Timer(const Duration(seconds: 5), () {
        _setTyping(false);
      });
    }

    // Only write to Firestore when the typing state actually changes
    if (isTyping == _lastTypingState) return;

    // Debounce the "start typing" signal to avoid writes from quick edits
    _typingDebounce?.cancel();
    if (isTyping) {
      _typingDebounce = Timer(const Duration(milliseconds: 300), () {
        _setTyping(true);
      });
    } else {
      _setTyping(false); // "stop typing" is sent immediately
    }
  }

  void _setTyping(bool isTyping) {
    if (isTyping == _lastTypingState) return;
    _lastTypingState = isTyping;
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    if (currentUserId.isNotEmpty) {
      ref.read(chatRepositoryProvider).setTypingStatus(
        matchId: widget.matchId,
        userId: currentUserId,
        isTyping: isTyping,
      );
    }
  }

  @override
  void dispose() {
    _typingTimer?.cancel();
    _typingDebounce?.cancel();
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    if (currentUserId.isNotEmpty) {
      ref.read(chatRepositoryProvider).setTypingStatus(
        matchId: widget.matchId,
        userId: currentUserId,
        isTyping: false,
      );
    }
    _messageController.removeListener(_onTextChanged);
    _composerFocusNode.dispose();
    _messageController.dispose();
    _scrollController.dispose();
    _historyPager.dispose();
    super.dispose();
  }


  Future<void> _blockUser() async {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    if (currentUserId.isEmpty) return;

    final confirmed = await AppDialogs.showConfirmDialog(
      context: context,
      title: 'Block ${widget.targetUser.name}?',
      content:
          'They will not be able to message you or see you nearby. You can unblock them anytime in Settings.',
      cancelText: 'Cancel',
      confirmText: 'Block',
      isDestructive: true,
    );

    if (confirmed == true && mounted) {
      await ref.read(blockServiceProvider).blockUser(
        blockerId: currentUserId,
        blockedId: widget.targetUser.uid,
      );
      // Dissolve the match session
      try {
        await SupabaseConfig.client
            .from('matches')
            .delete()
            .eq('id', widget.matchId);
      } catch (_) {}
      if (mounted) {
        Navigator.pop(context);
        AppFeedback.showInfo(context, '${widget.targetUser.name} has been blocked.');
      }
    }
  }

  Future<void> _reportUser() async {
    String? selectedReason;
    final reasons = [
      'Inappropriate messages',
      'Harassment or bullying',
      'Spam or scam',
      'Impersonation',
      'Other',
    ];

    final reported = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.darkGray,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusSheet),
            side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          title: Text(
            'Report ${widget.targetUser.name}',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w700,
              color: Colors.white,
              fontSize: 18,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Please select a reason for reporting:',
                style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              ...reasons.map((r) => RadioListTile<String>(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeColor: Colors.white,
                    title: Text(r, style: GoogleFonts.inter(color: Colors.white, fontSize: 13)),
                    value: r,
                    // ignore: deprecated_member_use
                    groupValue: selectedReason,
                    // ignore: deprecated_member_use
                    onChanged: (val) {
                      setDialogState(() => selectedReason = val);
                    },
                  )),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(
                  color: AppTheme.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            FilledButton(
              style: AppButtons.primary(borderRadius: 14),
              onPressed: selectedReason == null
                  ? null
                  : () => Navigator.pop(dialogCtx, true),
              child: const Text('Submit Report'),
            ),
          ],
        ),
      ),
    );

    if (reported == true && selectedReason != null && mounted) {
      final currentUserId =
          ref.read(authRepositoryProvider).currentUser?.uid ?? '';
      if (currentUserId.isNotEmpty) {
        try {
          await SupabaseConfig.client.from('reports').insert({
            'reporter_id': currentUserId,
            'reported_user_id': widget.targetUser.uid,
            'reason': selectedReason ?? 'Inappropriate behavior',
            'details': 'chat report: ${widget.matchId}',
            'created_at': DateTime.now().toIso8601String(),
          });
          // Auto-block for immediate safety
          await ref.read(blockServiceProvider).blockUser(
                blockerId: currentUserId,
                blockedId: widget.targetUser.uid,
              );
        } catch (_) {}
      }
      if (mounted) {
        AppFeedback.showInfo(
          context,
          'Report submitted. ${widget.targetUser.name} has been reported and blocked.',
        );
        Navigator.pop(context); // Leave chat after blocking
      }
    }
  }

  void _markAsRead() {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    if (currentUserId.isNotEmpty) {
      ref
          .read(chatRepositoryProvider)
          .markMessagesAsRead(
            matchId: widget.matchId,
            currentUserId: currentUserId,
          );
    }
  }

  void _sendMessage({
    MessageType type = MessageType.text,
    String? mediaUrl,
    int? durationSeconds,
  }) async {
    if (_isSending) return;
    final text = _messageController.text.trim();
    if (text.isEmpty && type == MessageType.text && mediaUrl == null) return;

    _isSending = true;
    _messageController.clear();
    final replyPayload = _replyTo;
    setState(() {
      _hasText = false;
      _replyTo = null;
    });

    try {
      final repo = ref.read(chatRepositoryProvider);
      final currentUserId =
          ref.read(authRepositoryProvider).currentUser?.uid ?? 'me';
      await repo.sendMessage(
        matchId: widget.matchId,
        senderId: currentUserId,
        text: type == MessageType.text
            ? text
            : (type == MessageType.image ? 'Photo' : 'Voice Note'),
        type: type,
        mediaUrl: mediaUrl,
        durationSeconds: durationSeconds,
        replyTo: replyPayload,
      );
      try {
        ref.read(interactionRepositoryProvider).notifyMatchesChanged();
      } catch (_) {}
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
      } else {
        _isSending = false;
      }
    }
  }

  Future<void> _pickAndSendImage() async {
    if (_isUploadingImage || _isSending) return;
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

      _sendMessage(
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';
    final messagesAsync = ref.watch(
      messagesStreamProvider(matchId: widget.matchId),
    );
    final typingStatusAsync = ref.watch(
      typingStatusStreamProvider(matchId: widget.matchId),
    );
    final isTargetTyping =
        typingStatusAsync.valueOrNull?[widget.targetUser.uid] ?? false;

    final isDeleted = widget.targetUser.isAccountDeleted;
    final displayName = isDeleted ? 'Deleted User' : widget.targetUser.displayName;
    final avatarUrl = isDeleted ? '' : widget.targetUser.profilePicture;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isEmbedded,
        leading: widget.isEmbedded && widget.onClose != null
            ? IconButton(
                icon: const Icon(Icons.close_rounded, size: 20),
                tooltip: 'Close chat',
                onPressed: widget.onClose,
              )
            : null,
        titleSpacing: widget.isEmbedded ? (widget.onClose != null ? 0 : 16) : 0,
        title: MouseRegion(
          cursor: isDeleted ? SystemMouseCursors.basic : SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () {
              if (isDeleted) return;
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (context) =>
                    ProfileDetailSheet(userModel: widget.targetUser),
              );
            },
            child: Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.borderGray, width: 1.5),
                  ),
                  child: CircleAvatar(
                    radius: 18,
                    backgroundColor: AppTheme.mediumGray,
                    backgroundImage: getUserImageProvider(avatarUrl),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: isDeleted ? AppTheme.textSecondary : Colors.white,
                        ),
                      ),
                      Text(
                        isDeleted
                            ? 'Account Deleted'
                            : (isTargetTyping ? 'typing...' : 'Tap to view profile'),
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: isTargetTyping ? FontWeight.w600 : FontWeight.w400,
                          color: isTargetTyping
                              ? AppTheme.activeGreen
                              : AppTheme.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
            color: AppTheme.darkGray,
            onSelected: (val) {
              if (val == 'view_profile') {
                if (!isDeleted) {
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (context) =>
                        ProfileDetailSheet(userModel: widget.targetUser),
                  );
                }
              } else if (val == 'block') {
                _blockUser();
              } else if (val == 'report') {
                _reportUser();
              }
            },
            itemBuilder: (ctx) => [
              if (!isDeleted)
                PopupMenuItem(
                  value: 'view_profile',
                  child: Row(
                    children: [
                      const Icon(Icons.person_outline_rounded, color: Colors.white, size: 20),
                      const SizedBox(width: 10),
                      Text('View Profile', style: GoogleFonts.inter(color: Colors.white, fontSize: 13.5)),
                    ],
                  ),
                ),
              PopupMenuItem(
                value: 'report',
                child: Row(
                  children: [
                    const Icon(Icons.flag_outlined, color: Colors.white70, size: 20),
                    const SizedBox(width: 10),
                    Text('Report User', style: GoogleFonts.inter(color: Colors.white, fontSize: 13.5)),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'block',
                child: Row(
                  children: [
                    const Icon(Icons.block_outlined, color: AppTheme.heartRed, size: 20),
                    const SizedBox(width: 10),
                    Text('Block User', style: GoogleFonts.inter(color: AppTheme.heartRed, fontSize: 13.5)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(color: theme.scaffoldBackgroundColor),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              children: [
                // Messages List Stream
                Expanded(
                  child: messagesAsync.when(
                    data: (messages) {
                      String? latestUnreadId;
                      for (final m in messages) {
                        if (m.senderId != currentUserId && !m.isRead) {
                          latestUnreadId = m.id;
                          break;
                        }
                      }
                      if (latestUnreadId != null &&
                          latestUnreadId != _lastMarkedLatestUnreadId) {
                        _lastMarkedLatestUnreadId = latestUnreadId;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _markAsRead();
                        });
                      }

                      if (messages.isEmpty) {
                        return _buildHumanEmptyChat(theme);
                      }
                      return ListenableBuilder(
                        listenable: _historyPager,
                        builder: (context, _) {
                          final combined = _historyPager.mergeWithLive(messages);
                          final showLoadMore = _historyPager.canLoadMore(messages);
                          return ListView.builder(
                            controller: _scrollController,
                            reverse: true,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 16,
                            ),
                            itemCount: combined.length + (showLoadMore ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (showLoadMore && index == combined.length) {
                                return _historyPager.buildLoadMoreIndicator(
                                  onPressed: () => _historyPager.loadMore(
                                    repository: ref.read(chatRepositoryProvider),
                                    targetId: widget.matchId,
                                    liveMessages: messages,
                                  ),
                                );
                              }
                              final message = combined[index];
                              final isMe = message.senderId == currentUserId;
                              final messageWidget =
                                  _buildMessageItem(message, isMe, theme);

                              final isFirstOfDay = index == combined.length - 1 ||
                                  _isDifferentDay(
                                    message.timestamp,
                                    combined[index + 1].timestamp,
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
                    error: (err, stack) =>
                        Center(child: Text('We couldn\'t load messages right now. Please try again.')),
                    loading: () => const Center(child: CircularProgressIndicator()),
                  ),
                ),

                // Reply Preview Banner
                if (_replyTo != null)
                  QuotedMessageInputPreview(
                    replyTo: _replyTo!,
                    onCancel: () {
                      setState(() {
                        _replyTo = null;
                      });
                    },
                  ),

                // Text Input field
                _buildInputArea(theme),
              ],
            ),
          ),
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

  Widget _buildMessageItem(MessageModel message, bool isMe, ThemeData theme) {
    return Dismissible(
      key: Key('reply_${message.id}'),
      direction: DismissDirection.startToEnd,
      confirmDismiss: (_) async {
        HapticFeedback.lightImpact();
        setState(() {
          _replyTo = ReplyToModel(
            messageId: message.id,
            senderName: isMe ? 'You' : widget.targetUser.name,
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
                    matchId: widget.matchId,
                    messageId: message.id,
                    userId: currentUserId,
                    emoji: emoji,
                  );
            },
            onReply: () {
              setState(() {
                _replyTo = ReplyToModel(
                  messageId: message.id,
                  senderName: isMe ? 'You' : widget.targetUser.name,
                  text: message.text,
                );
              });
            },
            onDelete: () {
              ref
                  .read(chatRepositoryProvider)
                  .deleteMessage(
                    matchId: widget.matchId,
                    messageId: message.id,
                    mediaUrl: message.mediaUrl,
                  );
            },
          );
        },
        child: _buildMessageBubble(message, isMe, theme),
      ),
    );
  }

  Widget _buildMessageBubble(MessageModel message, bool isMe, ThemeData theme) {
    final bubbleColor = isMe ? Colors.white : AppTheme.darkGray;
    final textColor = isMe ? Colors.black : Colors.white;

    final align = isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final margin = isMe
        ? const EdgeInsets.only(left: 64, top: 3, bottom: 3)
        : const EdgeInsets.only(right: 64, top: 3, bottom: 3);

    final formattedTime = DateFormat('h:mm a').format(message.timestamp);

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: margin,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              crossAxisAlignment: align,
              children: [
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
                        : Border.all(color: AppTheme.borderGray, width: 0.8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Quoted reply card inside message
                      if (message.replyTo != null)
                        QuotedMessageBubbleCard(
                          replyTo: message.replyTo!,
                          isMe: isMe,
                        ),

                      // Deleted message notice
                      if (message.isDeleted)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.block,
                              size: 14,
                              color: textColor.withValues(alpha: 0.6),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'This message was deleted',
                              style: GoogleFonts.inter(
                                color: textColor.withValues(alpha: 0.6),
                                fontStyle: FontStyle.italic,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        )
                      // Photo Message
                      else if (message.type == MessageType.image &&
                          message.mediaUrl != null)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            GestureDetector(
                              onTap: () => showFullScreenPhotoViewer(context, [
                                message.mediaUrl!,
                              ]),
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
                            if (message.text.isNotEmpty &&
                                message.text != 'Photo' &&
                                !message.text.endsWith('Photo')) ...[
                              const SizedBox(height: 6),
                              Text(
                                message.text,
                                style: GoogleFonts.inter(
                                  color: textColor,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ],
                        )
                      // Voice Note Message
                      else if (message.type == MessageType.voiceNote)
                        VoiceNoteBubblePlayer(
                          audioUrl: message.mediaUrl,
                          durationSeconds: message.durationSeconds ?? 5,
                          isMe: isMe,
                        )
                      // Normal Text Message
                      else
                        Text(
                          message.text,
                          style: GoogleFonts.inter(
                            color: textColor,
                            fontSize: 15,
                            height: 1.4,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),

                // Timestamp & Blue Read Ticks Row
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        formattedTime,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 10.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (isMe) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.done_all_rounded,
                          size: 14,
                          color: message.isRead
                              ? AppTheme.activeGreen
                              : theme.colorScheme.onSurfaceVariant.withValues(
                                  alpha: 0.6,
                                ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),

            // Emoji Reaction Overlay Badge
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
    if (widget.targetUser.isAccountDeleted) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: AppTheme.darkGray,
          border: Border(top: BorderSide(color: AppTheme.borderGray, width: 0.5)),
        ),
        child: SafeArea(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: AppTheme.textSecondary,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'This account has been deleted. You cannot send messages.',
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      );
    }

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
                onPressed: (_isUploadingImage || _isSending)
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
                          hintText: 'Type a message...',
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
                          onPressed: _hasText && !_isSending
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

  Widget _buildHumanEmptyChat(ThemeData theme) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.15),
                  width: 2,
                ),
              ),
              child: CircleAvatar(
                radius: 40,
                backgroundColor: AppTheme.mediumGray,
                backgroundImage: getUserImageProvider(widget.targetUser.profilePicture),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Start a conversation with ${widget.targetUser.name}',
              style: GoogleFonts.inter(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                'You matched with ${widget.targetUser.name}. Say hello or share what you have in common to get things started.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                  height: 1.45,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                _buildIcebreakerChip('Hey! How is your day going?'),
                _buildIcebreakerChip('Hi there! Great to connect.'),
                _buildIcebreakerChip('Hey! What brings you around here?'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIcebreakerChip(String starter) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: ActionChip(
        label: Text(
          starter,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: Colors.white,
          ),
        ),
        backgroundColor: AppTheme.darkGray,
        side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        onPressed: () {
          _messageController.text = starter;
          _messageController.selection = TextSelection.fromPosition(
            TextPosition(offset: starter.length),
          );
        },
      ),
    );
  }
}
