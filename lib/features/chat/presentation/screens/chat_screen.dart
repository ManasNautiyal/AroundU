import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/widgets/bottom_padding.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/services/storage_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../connections/data/models/interaction_model.dart';
import '../../../connections/data/repositories/interaction_repository.dart';
import '../../../connections/presentation/controllers/chat_indicators_provider.dart';
import '../../../discovery/data/models/nearby_user.dart';
import '../../../discovery/presentation/controllers/user_providers.dart';
import '../../../discovery/presentation/widgets/profile_detail_sheet.dart';
import '../../../safety/data/repositories/block_service.dart';
import '../../../safety/presentation/widgets/user_moderation_dialogs.dart';
import '../../data/models/message_model.dart';
import '../../data/repositories/chat_repository.dart';
import '../controllers/chat_history_pager.dart';
import '../widgets/chat_common_widgets.dart';
import '../widgets/delete_chat_dialog.dart';
import '../widgets/message_reaction_bar.dart';
import '../widgets/quoted_message_preview.dart';
import '../widgets/voice_note_widget.dart';
import '../../../../core/utils/string_extensions.dart';

class _PendingOutgoingMessage {
  final String localId;
  final String text;
  final MessageType type;
  final String? mediaUrl;
  final int? durationSeconds;
  final ReplyToModel? replyTo;
  final DateTime createdAt;
  bool isFailed = false;

  _PendingOutgoingMessage({
    required this.localId,
    required this.text,
    required this.type,
    required this.createdAt,
    this.mediaUrl,
    this.durationSeconds,
    this.replyTo,
  });

  MessageModel toMessageModel(String senderId) => MessageModel(
        id: localId,
        senderId: senderId,
        text: text,
        timestamp: createdAt,
        isRead: false,
        type: type,
        mediaUrl: mediaUrl,
        durationSeconds: durationSeconds,
        replyTo: replyTo,
      );
}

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
  static final Map<String, String> _draftCache = {};
  static int _pendingCounter = 0;

  final _messageController = TextEditingController();
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  final _historyPager = ChatHistoryPager();
  final Map<String, GlobalKey> _messageKeys = {};
  final List<_PendingOutgoingMessage> _pendingMessages = [];

  late final FocusNode _composerFocusNode;
  late final ChatRepository _chatRepository;
  late final String _currentUserId;

  ReplyToModel? _replyTo;
  bool _isUploadingImage = false;
  String? _lastMarkedLatestUnreadId;
  bool _lastTypingState = false;
  bool _hasText = false;
  bool _isScrolledUp = false;
  int _unseenIncomingCount = 0;
  String? _lastKnownIncomingTopId;

  bool _isSearching = false;
  String _searchQuery = '';
  int _activeSearchMatchIdx = 0;
  String? _highlightedMessageId;
  String? _hoveredMessageId;
  DateTime? _latestEffectiveDeletedAt;
  bool _isClosing = false;

  Timer? _typingTimer;
  Timer? _typingDebounce;
  Timer? _highlightTimer;

  @override
  void initState() {
    super.initState();
    _chatRepository = ref.read(chatRepositoryProvider);
    _currentUserId = ref.read(authRepositoryProvider).currentUser?.uid ?? '';

    final savedDraft = _draftCache[widget.matchId];
    if (savedDraft != null && savedDraft.isNotEmpty) {
      _messageController.text = savedDraft;
      _hasText = savedDraft.trim().isNotEmpty;
    }

    _composerFocusNode = FocusNode(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.escape) {
            if (_replyTo != null) {
              setState(() => _replyTo = null);
              return KeyEventResult.handled;
            }
            if (_isSearching) {
              _closeSearch();
              return KeyEventResult.handled;
            }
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

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _markAsRead();
    });

    _messageController.addListener(_onTextChanged);
    _scrollController.addListener(_onScrollChanged);
    _historyPager.attachScrollTrigger(_scrollController, () {
      final live = ref
              .read(messagesStreamProvider(matchId: widget.matchId))
              .valueOrNull ??
          const <MessageModel>[];
      _historyPager.loadMore(
        repository: ref.read(chatRepositoryProvider),
        targetId: widget.matchId,
        liveMessages: live,
        minAfter: _latestEffectiveDeletedAt,
      );
    });
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final scrolledUp = _scrollController.offset > 180;
    if (scrolledUp != _isScrolledUp) {
      setState(() {
        _isScrolledUp = scrolledUp;
        if (!scrolledUp) {
          _unseenIncomingCount = 0;
        }
      });
    }
  }

  void _onTextChanged() {
    final text = _messageController.text;
    if (text.trim().isEmpty) {
      _draftCache.remove(widget.matchId);
    } else {
      _draftCache[widget.matchId] = text;
    }

    final hasText = text.trim().isNotEmpty;
    if (hasText != _hasText) {
      setState(() => _hasText = hasText);
    }

    final isTyping = hasText;
    _typingTimer?.cancel();
    if (isTyping) {
      _typingTimer = Timer(const Duration(seconds: 5), () {
        _setTyping(false);
      });
    }

    if (isTyping == _lastTypingState) return;
    _typingDebounce?.cancel();
    if (isTyping) {
      _typingDebounce = Timer(const Duration(milliseconds: 300), () {
        _setTyping(true);
      });
    } else {
      _setTyping(false);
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
    _highlightTimer?.cancel();
    if (_lastTypingState && _currentUserId.isNotEmpty) {
      _chatRepository.setTypingStatus(
        matchId: widget.matchId,
        userId: _currentUserId,
        isTyping: false,
      );
    }
    _messageController.removeListener(_onTextChanged);
    _scrollController.removeListener(_onScrollChanged);
    _composerFocusNode.dispose();
    _messageController.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    _historyPager.dispose();
    super.dispose();
  }

  Future<void> _deleteChat() async {
    final targetUser = _effectiveTargetUser();
    final isPeerDeleted = targetUser.isAccountDeleted;
    final peerLabel = isPeerDeleted ? 'Deleted User' : targetUser.displayName;
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    final deleted = await confirmAndDeleteChat(
      context,
      ref,
      matchId: widget.matchId,
      peerLabel: peerLabel,
      currentUserId: currentUserId,
      isPeerDeleted: isPeerDeleted,
    );
    if (deleted && mounted) {
      _draftCache.remove(widget.matchId);
      _pendingMessages.clear();
      _historyPager.reset();
      _closeChat();
    }
  }

  void _closeChat() {
    if (!mounted || _isClosing) return;
    _isClosing = true;
    if (widget.isEmbedded) {
      widget.onClose?.call();
    } else {
      Navigator.pop(context);
    }
  }

  UserModel _effectiveTargetUser({bool watch = false}) {
    if (widget.targetUser.uid.isEmpty) return widget.targetUser;
    final asyncVal = watch
        ? ref.watch(userProfileProvider(widget.targetUser.uid))
        : ref.read(userProfileProvider(widget.targetUser.uid));
    return asyncVal.valueOrNull ?? widget.targetUser;
  }

  bool _isTargetBlocked({bool watch = false}) {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    final targetId = _effectiveTargetUser(watch: watch).uid;
    if (currentUserId.isEmpty || targetId.isEmpty) return false;
    final blockedUsers = (watch
            ? ref.watch(blockedUsersStreamProvider(currentUserId: currentUserId))
            : ref.read(blockedUsersStreamProvider(currentUserId: currentUserId)))
        .valueOrNull;
    return blockedUsers?.contains(targetId) ?? false;
  }

  Future<void> _blockUser() async {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    if (currentUserId.isEmpty) return;

    final targetUser = _effectiveTargetUser();
    final blocked = await confirmAndBlockUser(
      context,
      ref,
      currentUserId: currentUserId,
      targetUserId: targetUser.uid,
      targetName: targetUser.displayName,
      content:
          'They won\'t be able to message or find you. You can unblock them anytime in Settings.',
    );
    if (blocked && mounted) {
      _closeChat();
    }
  }

  Future<void> _reportUser() async {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    if (currentUserId.isEmpty) return;

    final targetUser = _effectiveTargetUser();
    final reported = await showReportUserDialog(
      context,
      ref,
      currentUserId: currentUserId,
      targetUserId: targetUser.uid,
      targetName: targetUser.displayName,
      reportSource: 'chat report: ${widget.matchId}',
      blockAfterReport: true,
    );
    if (reported && mounted) {
      _closeChat();
    }
  }

  void _markAsRead() {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    if (currentUserId.isNotEmpty) {
      ref.read(chatRepositoryProvider).markMessagesAsRead(
            matchId: widget.matchId,
            currentUserId: currentUserId,
          );
    }
  }

  void _scrollToBottom({bool animated = true}) {
    if (!_scrollController.hasClients) return;
    setState(() {
      _unseenIncomingCount = 0;
      _isScrolledUp = false;
    });
    if (animated) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scrollController.jumpTo(0.0);
    }
  }

  void _closeSearch() {
    setState(() {
      _isSearching = false;
      _searchController.clear();
      _searchQuery = '';
      _activeSearchMatchIdx = 0;
      _highlightedMessageId = null;
    });
  }

  void _startReply(MessageModel message, bool isMe) {
    if (_effectiveTargetUser().isAccountDeleted || message.isDeleted) return;
    HapticFeedback.selectionClick();
    setState(() {
      _replyTo = ReplyToModel(
        messageId: message.id,
        senderName: isMe ? 'You' : _effectiveTargetUser().displayName,
        text: message.text,
      );
    });
    _composerFocusNode.requestFocus();
  }

  void _sendMessage({
    MessageType type = MessageType.text,
    String? mediaUrl,
    int? durationSeconds,
    String? overrideText,
  }) {
    if (_isTargetBlocked()) return;
    final text = overrideText?.trim() ?? _messageController.text.trim();
    if (text.isEmpty && type == MessageType.text && mediaUrl == null) return;

    if (overrideText == null) {
      _messageController.clear();
      _draftCache.remove(widget.matchId);
    }
    final replyPayload = _replyTo;
    final pendingText = type == MessageType.text
        ? text
        : (type == MessageType.image
            ? (text.isNotEmpty ? text : 'Photo')
            : 'Voice Note');

    final ensureAfter = _latestEffectiveDeletedAt;
    var sendCreatedAt = DateTime.now();
    if (ensureAfter != null && !sendCreatedAt.isAfter(ensureAfter)) {
      sendCreatedAt = ensureAfter.add(const Duration(milliseconds: 1));
    }

    final pending = _PendingOutgoingMessage(
      localId: 'pending_${++_pendingCounter}_${sendCreatedAt.microsecondsSinceEpoch}',
      text: pendingText,
      type: type,
      mediaUrl: mediaUrl,
      durationSeconds: durationSeconds,
      replyTo: replyPayload,
      createdAt: sendCreatedAt,
    );

    setState(() {
      if (overrideText == null) _hasText = false;
      _replyTo = null;
      _pendingMessages.insert(0, pending);
    });
    _setTyping(false);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToBottom();
    });

    unawaited(_deliverPendingMessage(pending, ensureAfter: ensureAfter));
  }

  Future<void> _deliverPendingMessage(
    _PendingOutgoingMessage pending, {
    DateTime? ensureAfter,
  }) async {
    try {
      final repo = ref.read(chatRepositoryProvider);
      final currentUserId =
          ref.read(authRepositoryProvider).currentUser?.uid ?? 'me';
      await repo.sendMessage(
        matchId: widget.matchId,
        senderId: currentUserId,
        text: pending.text,
        type: pending.type,
        mediaUrl: pending.mediaUrl,
        durationSeconds: pending.durationSeconds,
        replyTo: pending.replyTo,
        ensureAfter: ensureAfter,
      );
      try {
        ref.read(interactionRepositoryProvider).notifyMatchesChanged();
      } catch (_) {}
    } catch (e) {
      if (e.toString().toLowerCase().contains('blocked')) {
        try {
          ref.read(interactionRepositoryProvider).notifyInteractionsChanged();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        pending.isFailed = true;
      });
      AppFeedback.showError(
        context,
        'Message not sent. Tap the message to retry.',
      );
    }
  }

  void _retryPendingMessage(_PendingOutgoingMessage pending) {
    setState(() {
      pending.isFailed = false;
    });
    unawaited(
      _deliverPendingMessage(pending, ensureAfter: _latestEffectiveDeletedAt),
    );
  }

  void _removePendingMessage(_PendingOutgoingMessage pending) {
    setState(() {
      _pendingMessages.removeWhere((p) => p.localId == pending.localId);
    });
  }

  List<_PendingOutgoingMessage> _unreconciledPending(
    List<MessageModel> serverMessages,
    String currentUserId,
  ) {
    if (_pendingMessages.isEmpty) return const [];
    final consumedServerIds = <String>{};
    final remaining = <_PendingOutgoingMessage>[];

    for (final p in _pendingMessages) {
      if (p.isFailed) {
        remaining.add(p);
        continue;
      }
      final minTime = p.createdAt.subtract(const Duration(seconds: 15));
      MessageModel? matched;
      for (final s in serverMessages) {
        if (consumedServerIds.contains(s.id)) continue;
        if (s.senderId == currentUserId &&
            s.type == p.type &&
            s.text == p.text &&
            s.mediaUrl == p.mediaUrl &&
            !s.timestamp.isBefore(minTime)) {
          matched = s;
          break;
        }
      }
      if (matched != null) {
        consumedServerIds.add(matched.id);
      } else {
        remaining.add(p);
      }
    }
    // Drop reconciled entries so the pending list stays bounded and future
    // builds do not re-scan messages that are already on the server.
    if (remaining.length != _pendingMessages.length) {
      _pendingMessages
        ..clear()
        ..addAll(remaining);
    }
    return remaining;
  }

  Future<void> _pickAndSendImage() async {
    if (_isUploadingImage) return;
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
        recipientLabel: _effectiveTargetUser().displayName,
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

      if (!mounted) return;
      _sendMessage(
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
              : 'Could not send the photo. Please try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUploadingImage = false);
      }
    }
  }

  void _flashMessageHighlight(String messageId) {
    _highlightTimer?.cancel();
    setState(() => _highlightedMessageId = messageId);
    _highlightTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) {
        setState(() => _highlightedMessageId = null);
      }
    });
  }

  void _jumpToMessageById(
    String targetId,
    List<MessageModel> loadedMessages, {
    required List<MessageModel> liveMessages,
  }) {
    final idx = loadedMessages.indexWhere((m) => m.id == targetId);
    if (idx < 0) {
      if (_historyPager.canLoadMore(
        liveMessages,
        minAfter: _latestEffectiveDeletedAt,
      )) {
        _historyPager.loadMore(
          repository: ref.read(chatRepositoryProvider),
          targetId: widget.matchId,
          liveMessages: liveMessages,
          minAfter: _latestEffectiveDeletedAt,
        );
        AppFeedback.showInfo(context, 'Loading earlier messages...');
      } else {
        AppFeedback.showInfo(context, 'That message is gone.');
      }
      return;
    }

    _flashMessageHighlight(targetId);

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

  void _toggleReaction(MessageModel message, String emoji) {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    if (currentUserId.isEmpty || message.isDeleted) return;
    ref.read(chatRepositoryProvider).toggleReaction(
          matchId: widget.matchId,
          messageId: message.id,
          userId: currentUserId,
          emoji: emoji,
        );
  }

  void _openReactionSheet(MessageModel message, bool isMe, bool isDeleted) {
    final currentUserId =
        ref.read(authRepositoryProvider).currentUser?.uid ?? '';
    MessageReactionBar.show(
      context: context,
      message: message,
      isMe: isMe,
      currentUserId: currentUserId,
      canReply: !isDeleted,
      onReactionSelected: (emoji) => _toggleReaction(message, emoji),
      onReply: () => _startReply(message, isMe),
      onDelete: () {
        ref.read(chatRepositoryProvider).deleteMessage(
              matchId: widget.matchId,
              messageId: message.id,
              mediaUrl: message.mediaUrl,
            );
      },
    );
  }

  GlobalKey _keyForMessage(String id) =>
      _messageKeys.putIfAbsent(id, () => GlobalKey());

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

    final matchesList = currentUserId.isEmpty
        ? const <MatchModel>[]
        : (ref
                .watch(matchesStreamProvider(currentUserId: currentUserId))
                .valueOrNull ??
            const <MatchModel>[]);
    final currentMatch = matchesList.cast<MatchModel?>().firstWhere(
          (m) => m?.id == widget.matchId,
          orElse: () => null,
        );
    final hiddenChats = currentUserId.isEmpty
        ? const <String, DateTime>{}
        : ref.watch(hiddenChatsProvider(currentUserId));
    final effectiveDeletedAt = effectiveMatchDeletedAt(
      match: currentMatch,
      matchId: widget.matchId,
      currentUserId: currentUserId,
      hiddenChats: hiddenChats,
    );
    _latestEffectiveDeletedAt = effectiveDeletedAt;

    final targetUser = _effectiveTargetUser(watch: true);
    final isTargetBlocked = _isTargetBlocked(watch: true);
    if (isTargetBlocked && !_isClosing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _closeChat();
      });
    }
    final isTargetTyping =
        typingStatusAsync.valueOrNull?[targetUser.uid] ?? false;

    final isDeleted = targetUser.isAccountDeleted;
    final displayName = isDeleted
        ? 'Deleted User'
        : targetUser.displayName.orPlaceholder('Deleted User');
    final avatarUrl = isDeleted ? '' : targetUser.profilePicture;

    return Title(title: 'Chat · AroundU', color: AppTheme.black, child: AppTheme.ensureForuiTheme(
      context,
      PrimaryScrollController(controller: _scrollController, child: FScaffold(
        scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
        childPad: false,
        header: FHeader.nested(
          titleAlignment: Alignment.centerLeft,
          prefixes: [
            if (widget.isEmbedded && widget.onClose != null)
              Tooltip(
                message: 'Close chat',
                child: FHeaderAction.x(onPress: widget.onClose),
              )
            else if (!widget.isEmbedded)
              FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
          ],
          title: MouseRegion(
            cursor: isDeleted
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (isDeleted) return;
                FocusManager.instance.primaryFocus?.unfocus();
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (context) =>
                      ProfileDetailSheet(userModel: targetUser),
                );
              },
              child: Row(
                children: [
                  AroundUAvatar(
                    imageUrl: avatarUrl,
                    size: 36,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                       children: [
                         Text(
                           displayName,
                           maxLines: 1,
                           overflow: TextOverflow.ellipsis,
style: AppTheme.sora(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                              color: isDeleted
                                  ? AppTheme.textSecondaryColor(context)
                                  : AppTheme.textPrimaryColor(context),
                            ),
                         ),
if (isDeleted)
                            Text(
                              'Account Deleted',
                              style: AppTheme.sora(
                                fontSize: 11,
                                color: AppTheme.textTertiaryColor(context),
                              ),
                            )
else if (isTargetTyping)
                            Text(
                              'typing...',
                              style: AppTheme.sora(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textSecondaryColor(context).withValues(alpha: 0.78),
                              ),
                            ),
                       ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          suffixes: [
            if (!isDeleted)
              Tooltip(
                message: _isSearching ? 'Close search' : 'Search chat',
                child: FHeaderAction(
                  icon: Icon(
                    _isSearching ? FLucideIcons.searchX : FLucideIcons.search,
                  ),
                  onPress: () {
                    if (_isSearching) {
                      _closeSearch();
                    } else {
                      setState(() => _isSearching = true);
                    }
                  },
                ),
              ),
            FPopoverMenu.tiles(
              menuAnchor: Alignment.topRight,
              childAnchor: Alignment.bottomRight,
              menuBuilder: (menuCtx, controller, _) => [
                FTileGroup(
                  children: [
                    if (!isDeleted)
                      FTile(
                        prefix: Icon(
                          FLucideIcons.userRound,
                          color: AppTheme.textPrimaryColor(context),
                          size: 17,
                        ),
                        title: Text(
                          'View Profile',
                          style: AppTheme.sora(
                            color: AppTheme.textPrimaryColor(context),
                            fontSize: 13.5,
                          ),
                        ),
                        onPress: () {
                          controller.hide();
                          FocusManager.instance.primaryFocus?.unfocus();
                          showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (context) =>
                                ProfileDetailSheet(userModel: targetUser),
                          );
                        },
                      ),
                    FTile(
                      prefix: Icon(
                        FLucideIcons.flag,
                        color: AppTheme.textSecondaryColor(context),
                        size: 17,
                      ),
                      title: Text(
                        'Report User',
                        style: AppTheme.sora(
                          color: AppTheme.textPrimaryColor(context),
                          fontSize: 13.5,
                        ),
                      ),
                      onPress: () {
                        controller.hide();
                        _reportUser();
                      },
                    ),
                    FTile(
                      variant: .destructive,
                      prefix: const Icon(
                        FLucideIcons.ban,
                        color: AppTheme.heartRed,
                        size: 17,
                      ),
                      title: Text(
                        'Block User',
                        style: AppTheme.sora(
                          color: AppTheme.heartRed,
                          fontSize: 13.5,
                        ),
                      ),
                      onPress: () {
                        controller.hide();
                        _blockUser();
                      },
                    ),
                    FTile(
                      variant: .destructive,
                      prefix: const Icon(
                        FLucideIcons.trash2,
                        color: AppTheme.heartRed,
                        size: 17,
                      ),
                      title: Text(
                        'Delete Chat',
                        style: AppTheme.sora(
                          color: AppTheme.heartRed,
                          fontSize: 13.5,
                        ),
                      ),
                      onPress: () {
                        controller.hide();
                        _deleteChat();
                      },
                    ),
                  ],
                ),
              ],
              builder: (btnCtx, controller, _) => Tooltip(
                message: 'Chat options',
                child: FHeaderAction(
                  icon: const Icon(FLucideIcons.ellipsisVertical),
                  onPress: controller.toggle,
                ),
              ),
            ),
          ],
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              children: [
                if (_isSearching)
                  _buildSearchBar(
                    messagesAsync.valueOrNull ?? const <MessageModel>[],
                    effectiveDeletedAt,
                  ),

                // Messages List Stream
                Expanded(
                  child: messagesAsync.when(
                    data: (rawMessages) {
                      final visibleLive = effectiveDeletedAt == null
                          ? rawMessages
                          : rawMessages
                              .where((m) => m.timestamp.isAfter(effectiveDeletedAt))
                              .toList();

                      // Mark incoming visible unread messages as read.
                      String? latestUnreadId;
                      for (final m in visibleLive) {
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

                      // Track new incoming messages while scrolled up.
                      final topIncoming = visibleLive.cast<MessageModel?>().firstWhere(
                            (m) => m != null && m.senderId != currentUserId,
                            orElse: () => null,
                          );
                      if (topIncoming != null) {
                        if (_lastKnownIncomingTopId == null) {
                          _lastKnownIncomingTopId = topIncoming.id;
                        } else if (topIncoming.id != _lastKnownIncomingTopId) {
                          _lastKnownIncomingTopId = topIncoming.id;
                          if (_isScrolledUp) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) {
                                setState(() => _unseenIncomingCount++);
                              }
                            });
                          }
                        }
                      }

                      final pendingList = _unreconciledPending(
                        visibleLive,
                        currentUserId,
                      );
                      final pendingModels = pendingList
                          .map((p) => p.toMessageModel(currentUserId))
                          .toList();
                      final pendingById = {
                        for (final p in pendingList) p.localId: p,
                      };

                      return ListenableBuilder(
                        listenable: _historyPager,
                        builder: (context, _) {
                          final combinedServer = _historyPager.mergeWithLive(
                            rawMessages,
                            minAfter: effectiveDeletedAt,
                          );
                          final combined = [
                            ...pendingModels,
                            ...combinedServer,
                          ];

                          if (combined.isEmpty && !isTargetTyping) {
                            return _buildHumanEmptyChat(theme);
                          }

                          final showLoadMore = _historyPager.canLoadMore(
                            rawMessages,
                            minAfter: effectiveDeletedAt,
                          );
                          final typingOffset = isTargetTyping ? 1 : 0;
                          final totalCount =
                              combined.length + typingOffset + (showLoadMore ? 1 : 0);

                          return Stack(
                            children: [
                              ListView.builder(
                                controller: _scrollController,
                                reverse: true,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 16,
                                ),
                                itemCount: totalCount,
                                itemBuilder: (context, rawIndex) {
                                  if (isTargetTyping && rawIndex == 0) {
                                    return const ChatTypingBubble();
                                  }
                                  final index = rawIndex - typingOffset;
                                  if (showLoadMore && index == combined.length) {
                                    return _historyPager.buildLoadMoreIndicator(
                                      onPressed: () => _historyPager.loadMore(
                                        repository: ref.read(chatRepositoryProvider),
                                        targetId: widget.matchId,
                                        liveMessages: rawMessages,
                                        minAfter: effectiveDeletedAt,
                                      ),
                                    );
                                  }

                                  final message = combined[index];
                                  final isMe = message.senderId == currentUserId;
                                  final pendingObj = pendingById[message.id];

                                  final prevOlder = index + 1 < combined.length
                                      ? combined[index + 1]
                                      : null;
                                  final nextNewer = index - 1 >= 0
                                      ? combined[index - 1]
                                      : null;

                                  bool sameCluster(MessageModel a, MessageModel? b) {
                                    if (b == null) return false;
                                    if (a.senderId != b.senderId) return false;
                                    if (isDifferentLocalDay(a.timestamp, b.timestamp)) {
                                      return false;
                                    }
                                    return a.timestamp
                                            .difference(b.timestamp)
                                            .inMinutes
                                            .abs() <
                                        2;
                                  }

                                  final isClusterWithOlder = sameCluster(message, prevOlder);
                                  final isClusterWithNewer = sameCluster(message, nextNewer);

                                  final messageWidget = _buildMessageItem(
                                    message,
                                    isMe: isMe,
                                    isDeletedChat: isDeleted,
                                    theme: theme,
                                    pending: pendingObj,
                                    isClusterWithOlder: isClusterWithOlder,
                                    isClusterWithNewer: isClusterWithNewer,
                                    onTapQuote: message.replyTo != null
                                        ? () => _jumpToMessageById(
                                              message.replyTo!.messageId,
                                              combined,
                                              liveMessages: rawMessages,
                                            )
                                        : null,
                                  );

                                  final isFirstOfDay = index == combined.length - 1 ||
                                      isDifferentLocalDay(
                                        message.timestamp,
                                        combined[index + 1].timestamp,
                                      );

                                  if (isFirstOfDay) {
                                    return Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        ChatDateDivider(timestamp: message.timestamp),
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
                                    unseenCount: _unseenIncomingCount,
                                    onPressed: _scrollToBottom,
                                  ),
                                ),
                            ],
                          );
                        },
                      );
                    },
                    error: (err, stack) => ChatStreamErrorView(
                      message: 'Couldn\'t load messages right now.',
                      onRetry: () => ref.invalidate(
                        messagesStreamProvider(matchId: widget.matchId),
                      ),
                    ),
                    loading: () => Container(
                      color: AppTheme.offBlack,
                      child: const AroundULoadingView(),
                    ),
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
                _buildInputArea(theme, isTargetBlocked: isTargetBlocked),
              ],
            ),
          ),
        ),
      )),
    ));
  }

  Widget _buildSearchBar(
    List<MessageModel> liveMessages,
    DateTime? effectiveDeletedAt,
  ) {
    final loaded = _historyPager.mergeWithLive(
      liveMessages,
      minAfter: effectiveDeletedAt,
    );
    final q = _searchQuery.trim().toLowerCase();
    final matchingIds = q.isEmpty
        ? const <String>[]
        : loaded
            .where((m) => !m.isDeleted && m.text.toLowerCase().contains(q))
            .map((m) => m.id)
            .toList();

    final clampedIdx = matchingIds.isEmpty
        ? 0
        : _activeSearchMatchIdx.clamp(0, matchingIds.length - 1);

    void goToMatch(int nextIdx) {
      if (matchingIds.isEmpty) return;
      final wrapped = (nextIdx % matchingIds.length + matchingIds.length) %
          matchingIds.length;
      setState(() => _activeSearchMatchIdx = wrapped);
      _jumpToMessageById(
        matchingIds[wrapped],
        loaded,
        liveMessages: liveMessages,
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: AppTheme.cardBackgroundColor(context),
        border: Border(
          bottom: BorderSide(color: AppTheme.borderColor(context), width: 0.8),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: FTextField(
              control: .managed(
                controller: _searchController,
                onChange: (val) {
                  final nextQ = val.text.trim().toLowerCase();
                  setState(() {
                    _searchQuery = nextQ;
                    _activeSearchMatchIdx = 0;
                  });
                  if (nextQ.isNotEmpty) {
                    final matches = loaded
                        .where(
                          (m) =>
                              !m.isDeleted &&
                              m.text.toLowerCase().contains(nextQ),
                        )
                        .map((m) => m.id)
                        .toList();
                    if (matches.isNotEmpty) {
                      _jumpToMessageById(
                        matches.first,
                        loaded,
                        liveMessages: liveMessages,
                      );
                    }
                  }
                },
              ),
              autofocus: true,
              hint: 'Search messages...',
              prefixBuilder: (ctx, style, variants) =>
                  FTextField.prefixIconBuilder(
                ctx,
                style,
                variants,
                const Icon(FLucideIcons.search, size: 15),
              ),
            ),
          ),
          if (q.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(
              matchingIds.isEmpty
                  ? '0/0'
                  : '${clampedIdx + 1}/${matchingIds.length}',
              style: AppTheme.sora(
                color: AppTheme.textSecondaryColor(context),
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message: 'Older match',
              child: FButton.icon(
                variant: .ghost,
                size: .xs,
                onPress:
                    matchingIds.isEmpty ? null : () => goToMatch(clampedIdx + 1),
                child: const Icon(FLucideIcons.chevronUp, size: 16),
              ),
            ),
            Tooltip(
              message: 'Newer match',
              child: FButton.icon(
                variant: .ghost,
                size: .xs,
                onPress:
                    matchingIds.isEmpty ? null : () => goToMatch(clampedIdx - 1),
                child: const Icon(FLucideIcons.chevronDown, size: 16),
              ),
            ),
          ],
          const SizedBox(width: 2),
          Tooltip(
            message: 'Close search',
            child: FButton.icon(
              variant: .ghost,
              size: .xs,
              onPress: _closeSearch,
              child: Icon(
                FLucideIcons.x,
                size: 16,
                color: AppTheme.textSecondaryColor(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageItem(
    MessageModel message, {
    required bool isMe,
    required bool isDeletedChat,
    required ThemeData theme,
    _PendingOutgoingMessage? pending,
    bool isClusterWithOlder = false,
    bool isClusterWithNewer = false,
    VoidCallback? onTapQuote,
  }) {
    final isPending = pending != null;
    final canInteract = !isPending && !message.isDeleted;
    final isWide = MediaQuery.sizeOf(context).width >= 768;
    final isHovered = _hoveredMessageId == message.id;

    final bubble = _buildMessageBubble(
      message,
      isMe: isMe,
      theme: theme,
      pending: pending,
      isClusterWithOlder: isClusterWithOlder,
      isClusterWithNewer: isClusterWithNewer,
      isHighlighted: _highlightedMessageId == message.id,
      onTapQuote: onTapQuote,
    );

    Widget interactive = MouseRegion(
      onEnter: isWide && canInteract
          ? (_) => setState(() => _hoveredMessageId = message.id)
          : null,
      onExit: isWide
          ? (_) {
              if (_hoveredMessageId == message.id) {
                setState(() => _hoveredMessageId = null);
              }
            }
          : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: isPending
            ? null
            : () => _openReactionSheet(message, isMe, isDeletedChat),
        onSecondaryTapUp: isPending
            ? null
            : (_) => _openReactionSheet(message, isMe, isDeletedChat),
        onDoubleTap: canInteract
            ? () {
                HapticFeedback.lightImpact();
                _toggleReaction(message, '❤️');
              }
            : null,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          children: [
            bubble,
             if (isWide && isHovered && canInteract)
               Positioned(
                 top: 4,
                 right: isMe ? null : 16,
                 left: isMe ? 16 : null,
                 child: Container(
                   decoration: BoxDecoration(
                     color: AppTheme.cardBackgroundColor(context),
                     borderRadius: BorderRadius.circular(18),
                     border: Border.all(color: AppTheme.borderColor(context), width: 0.8),
                   ),
                   child: Row(
                     mainAxisSize: MainAxisSize.min,
                     children: [
                       if (!isDeletedChat)
                         Tooltip(
                           message: 'Reply',
child: FButton.icon(
                              variant: .ghost,
                              size: .xs,
                              onPress: () => _startReply(message, isMe),
                              child: Icon(
                                FLucideIcons.reply,
                                size: 14,
                                color: AppTheme.textSecondaryColor(context),
                              ),
                            ),
                         ),
                       Tooltip(
                         message: 'React',
child: FButton.icon(
                            variant: .ghost,
                            size: .xs,
                            onPress: () =>
                                _openReactionSheet(message, isMe, isDeletedChat),
                            child: Icon(
                              FLucideIcons.smilePlus,
                              size: 14,
                              color: AppTheme.textSecondaryColor(context),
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

    if (!isPending && !isDeletedChat && !message.isDeleted) {
      interactive = Dismissible(
        key: Key('reply_${message.id}'),
        direction: DismissDirection.startToEnd,
        confirmDismiss: (_) async {
          HapticFeedback.lightImpact();
          _startReply(message, isMe);
          return false;
        },
        background: Container(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.only(left: 16),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.cardBackgroundColor(context),
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.borderColor(context), width: 0.8),
            ),
            child: Icon(FLucideIcons.reply, color: AppTheme.textPrimaryColor(context), size: 16),
          ),
        ),
        child: interactive,
      );
    }

    return KeyedSubtree(
      key: _keyForMessage(message.id),
      child: interactive,
    );
  }

  Widget _buildMessageBubble(
    MessageModel message, {
    required bool isMe,
    required ThemeData theme,
    _PendingOutgoingMessage? pending,
    bool isClusterWithOlder = false,
    bool isClusterWithNewer = false,
    bool isHighlighted = false,
    VoidCallback? onTapQuote,
  }) {
    final failedPending = (pending != null && pending.isFailed) ? pending : null;
    final isFailed = failedPending != null;
    final isPending = pending != null;

    final bubbleColor = isMe ? AppTheme.accentWhite : AppTheme.componentSurfaceColor(context);
    final textColor = isMe ? AppTheme.black : AppTheme.textPrimaryColor(context);

    final align = isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final margin = isMe
        ? EdgeInsets.only(
            left: 64,
            top: isClusterWithOlder ? 1.5 : 4,
            bottom: isClusterWithNewer ? 1.5 : 4,
          )
        : EdgeInsets.only(
            right: 64,
            top: isClusterWithOlder ? 1.5 : 4,
            bottom: isClusterWithNewer ? 1.5 : 4,
          );

    final formattedTime = formatLocalTime(message.timestamp);
    final isJumbo = !message.isDeleted &&
        message.type == MessageType.text &&
        message.replyTo == null &&
        isJumboEmojiMessage(message.text);

    final topLeftRadius = !isMe && isClusterWithOlder ? 8.0 : AppTheme.radiusLg;
    final topRightRadius = isMe && isClusterWithOlder ? 8.0 : AppTheme.radiusLg;
    final bottomLeftRadius = isMe
        ? AppTheme.radiusLg
        : (isClusterWithNewer ? 8.0 : AppTheme.radiusXs);
    final bottomRightRadius = isMe
        ? (isClusterWithNewer ? 8.0 : AppTheme.radiusXs)
        : AppTheme.radiusLg;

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
                               ? AppTheme.warningAmber.withValues(alpha: 0.16)
                               : Colors.transparent,
                           borderRadius: BorderRadius.circular(14),
                         )
                       : BoxDecoration(
                           color: message.isDeleted
                               ? AppTheme.subtleGray
                               : bubbleColor,
                           borderRadius: BorderRadius.only(
                             topLeft: Radius.circular(topLeftRadius),
                             topRight: Radius.circular(topRightRadius),
                             bottomLeft: Radius.circular(bottomLeftRadius),
                             bottomRight: Radius.circular(bottomRightRadius),
                           ),
                           border: isHighlighted
                               ? Border.all(color: AppTheme.warningAmber, width: 1.8)
                               : isFailed
                                   ? Border.all(
                                       color: AppTheme.errorRed,
                                       width: 1.3,
                                     )
                                   : (isMe
                                       ? null
                                       : Border.all(
                                           color: AppTheme.borderColor(context),
                                           width: 0.8,
                                         )),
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
                          onTap: onTapQuote,
                        ),

                      // Deleted message notice
                      if (message.isDeleted)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              FLucideIcons.ban,
                              size: 13.5,
                              color: textColor.withValues(alpha: 0.6),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'This message was deleted',
                              style: AppTheme.sora(
                                color: textColor.withValues(alpha: 0.6),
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
                                  width: 210,
                                  height: 210,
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
                              buildChatMessageTextWidget(
                                text: message.text,
                                style: AppTheme.sora(
                                  color: textColor,
                                  fontSize: 14.5,
                                  height: 1.35,
                                ),
                                searchQuery: _searchQuery,
                                isMe: isMe,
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
                      // Jumbo Emoji Message
                      else if (isJumbo)
                        Text(
                          message.text.trim(),
                          style: const TextStyle(fontSize: 32, height: 1.15),
                        )
                      // Normal Text Message
                      else
                        buildChatMessageTextWidget(
                          text: message.text,
                          style: AppTheme.sora(
                            color: textColor,
                            fontSize: 15,
                            height: 1.4,
                          ),
                          searchQuery: _searchQuery,
                          isMe: isMe,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),

                // Delivery Failure Actions OR Timestamp & Read Ticks Row
                if (failedPending != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _retryPendingMessage(failedPending),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                FLucideIcons.circleAlert,
                                size: 13,
                                color: AppTheme.errorRed,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Not sent · Tap to retry',
                                style: AppTheme.sora(
                                  color: AppTheme.errorRed,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _removePendingMessage(failedPending),
                          child: Text(
                            'Dismiss',
                            style: AppTheme.sora(
                              color: AppTheme.textTertiary,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                     else
                       Padding(
                         padding: const EdgeInsets.symmetric(horizontal: 4.0),
                         child: Row(
                           mainAxisSize: MainAxisSize.min,
                           children: [
                             Text(
                               formattedTime,
                               style: AppTheme.sora(
                                 fontSize: 10.5,
                                 color: AppTheme.textTertiaryColor(context),
                               ),
                             ),
                             if (isMe) ...[
                               const SizedBox(width: 4),
                               Icon(
                                 isPending
                                     ? FLucideIcons.clock
                                     : FLucideIcons.checkCheck,
                                 size: isPending ? 11.5 : 13.5,
                                 color: !isPending && message.isRead
                                     ? AppTheme.textPrimaryColor(context)
                                     : AppTheme.textTertiaryColor(context).withValues(
                                         alpha: 0.5,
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
                child: MessageReactionDisplay(
                  reactions: message.reactions,
                  onTap: isPending
                      ? null
                      : () => _openReactionSheet(
                            message,
                            isMe,
                            _effectiveTargetUser().isAccountDeleted,
                          ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputArea(ThemeData theme, {bool isTargetBlocked = false}) {
    if (isTargetBlocked) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: AppTheme.cardBackgroundColor(context),
          border: Border(top: BorderSide(color: AppTheme.borderColor(context), width: 0.8)),
        ),
        child: SafeArea(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                FLucideIcons.ban,
                size: 16,
                color: AppTheme.textSecondary,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'You blocked this user. Unblock them in Settings to chat.',
                  style: AppTheme.sora(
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

    if (_effectiveTargetUser(watch: true).isAccountDeleted) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: AppTheme.cardBackgroundColor(context),
          border: Border(top: BorderSide(color: AppTheme.borderColor(context), width: 0.8)),
        ),
        child: SafeArea(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                FLucideIcons.info,
                size: 16,
                color: AppTheme.textSecondary,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  "You can't reply to a deleted account.",
                  style: AppTheme.sora(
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
      decoration: BoxDecoration(
        color: AppTheme.cardBackgroundColor(context),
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
                      onPress: _isUploadingImage ? null : _pickAndSendImage,
                      child: _isUploadingImage
                          ? const FCircularProgress(size: .sm)
                          : const Icon(
                              FLucideIcons.imagePlus,
                              color: AppTheme.textSecondary,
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
                            hintText: 'Type a message...',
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
                          onTap: _hasText ? () => _sendMessage() : null,
                          child: Tooltip(
                            message: _hasText ? 'Send' : '',
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: _hasText
                                    ? AppTheme.textPrimaryColor(context)
                                    : AppTheme.textPrimaryColor(context).withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                FLucideIcons.arrowUp,
                                color: _hasText
                                    ? AppTheme.scaffoldBackgroundColor(context)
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

  Widget _buildHumanEmptyChat(ThemeData theme) {
    final targetUser = _effectiveTargetUser(watch: true);
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          top: 32,
          bottom: BottomPadding.of(context, minimum: 32),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AroundUAvatar(
              imageUrl: targetUser.profilePicture,
              size: 84,
              ringColor: AppTheme.borderColor(context).withValues(alpha: 0.16),
              borderWidth: 2,
            ),
            const SizedBox(height: 16),
            Text(
              'Start a conversation with ${targetUser.displayName}',
              textAlign: TextAlign.center,
              style: AppTheme.sora(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimaryColor(context),
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                'Say hello or pick a starter below.',
                textAlign: TextAlign.center,
                style: AppTheme.sora(
                  fontSize: 13,
                  color: AppTheme.textSecondaryColor(context),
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
                _buildIcebreakerChip('Hey, how is your day going?'),
                _buildIcebreakerChip('Hi there, great to connect.'),
                _buildIcebreakerChip('What brings you around here?'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIcebreakerChip(String starter) {
    return AroundUPressScale(
      enableHaptics: true,
      child: FButton(
        variant: .outline,
        size: .sm,
        mainAxisSize: .min,
        onPress: () {
          _messageController.text = starter;
          _messageController.selection = TextSelection.fromPosition(
            TextPosition(offset: starter.length),
          );
          _composerFocusNode.requestFocus();
        },
        child: Text(
          starter,
          style: AppTheme.sora(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: AppTheme.textPrimaryColor(context),
          ),
        ),
      ),
    );
  }
}

