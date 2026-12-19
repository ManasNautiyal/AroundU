import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/widgets/aroundu_ui.dart';

/// Date separator pill shared by 1-on-1 chats and proximity rooms.
class ChatDateDivider extends StatelessWidget {
  final DateTime timestamp;

  const ChatDateDivider({super.key, required this.timestamp});

  @override
  Widget build(BuildContext context) {
    final text = formatLocalDateLabel(timestamp);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: FBadge(
          variant: .secondary,
          child: Text(
            text,
            style: AppTheme.sora(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: AppTheme.textSecondaryColor(context),
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating button rendered when scrolled up in a chat timeline.
class ChatScrollToBottomButton extends StatelessWidget {
  final int unseenCount;
  final VoidCallback onPressed;

  const ChatScrollToBottomButton({
    super.key,
    required this.onPressed,
    this.unseenCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    return AroundUPressScale(
      enableHaptics: true,
      onTap: onPressed,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: unseenCount > 0 ? 12 : 10,
          vertical: 9,
        ),
        decoration: BoxDecoration(
          color: AppTheme.cardBackgroundColor(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusFull),
          border: Border.all(color: AppTheme.borderColor(context), width: 0.9),
            boxShadow: [
              BoxShadow(
                color: AppTheme.scrimColor(context),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              FLucideIcons.chevronDown,
              color: AppTheme.textPrimaryColor(context),
              size: 18,
            ),
            if (unseenCount > 0) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: isLight ? AppTheme.textPrimaryColor(context) : AppTheme.textPrimaryColor(context),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  unseenCount > 99 ? '99+' : '$unseenCount',
                  style: AppTheme.sora(
                    color: AppTheme.textPrimaryColor(context),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Retryable inline error state for chat streams and lists.
class ChatStreamErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const ChatStreamErrorView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return AroundUEmptyState(
      icon: FLucideIcons.wifiOff,
      title: 'Connection interrupted',
      description: message,
      action: AroundUPressScale(
        enableHaptics: true,
        child: FButton(
          variant: .outline,
          mainAxisSize: .min,
          prefix: const Icon(FLucideIcons.refreshCw, size: 15),
          onPress: onRetry,
          child: const Text('Try Again'),
        ),
      ),
    );
  }
}

/// Animated typing indicator bubble shown inside a 1-on-1 conversation.
class ChatTypingBubble extends StatefulWidget {
  const ChatTypingBubble({super.key});

  @override
  State<ChatTypingBubble> createState() => _ChatTypingBubbleState();
}

class _ChatTypingBubbleState extends State<ChatTypingBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(right: 64, top: 4, bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppTheme.cardBackgroundColor(context),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(AppTheme.radiusLg),
            topRight: Radius.circular(AppTheme.radiusLg),
            bottomLeft: Radius.circular(AppTheme.radiusXs),
            bottomRight: Radius.circular(AppTheme.radiusLg),
          ),
          border: Border.all(color: AppTheme.borderColor(context), width: 0.8),
        ),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(3, (i) {
                final phase = (_controller.value - (i * 0.18)) % 1.0;
                final pulse = phase < 0.5 ? phase * 2 : (1.0 - phase) * 2;
                return Padding(
                  padding: EdgeInsets.only(right: i == 2 ? 0 : 4),
                  child: Transform.translate(
                    offset: Offset(0, -3.0 * pulse),
                    child: Container(
                      width: 6.5,
                      height: 6.5,
                      decoration: BoxDecoration(
                        color: AppTheme.textSecondaryColor(context).withValues(alpha: 0.45 + 0.45 * pulse),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                );
              }),
            );
          },
        ),
      ),
    );
  }
}

final RegExp _emojiOnlyPattern = RegExp(
  r'^(?:[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{200D}\u{FE0F}\u{1F3FB}-\u{1F3FF}\s]){1,14}$',
  unicode: true,
);
final RegExp _nonEmojiTextPattern = RegExp(r'[A-Za-z0-9]');

/// Returns `true` when [text] is 1–3 standalone emojis with no regular text.
bool isJumboEmojiMessage(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty || _nonEmojiTextPattern.hasMatch(trimmed)) {
    return false;
  }
  if (!_emojiOnlyPattern.hasMatch(trimmed)) return false;
  final compact = trimmed.replaceAll(RegExp(r'\s+'), '');
  // Count base codepoints excluding variation selectors, ZWJ, and skin tones.
  int baseCount = 0;
  for (final r in compact.runes) {
    if (r == 0x200D ||
        r == 0xFE0F ||
        (r >= 0x1F3FB && r <= 0x1F3FF)) {
      continue;
    }
    baseCount++;
  }
  return baseCount >= 1 && baseCount <= 3;
}

/// Renders chat message text with optional inline search-match highlighting.
Widget buildChatMessageTextWidget({
  required String text,
  required TextStyle style,
  String searchQuery = '',
  bool isMe = false,
}) {
  final q = searchQuery.trim().toLowerCase();
  if (q.isEmpty) {
    return Text(text, style: style);
  }

  final lower = text.toLowerCase();
  if (!lower.contains(q)) {
    return Text(text, style: style);
  }

  final spans = <TextSpan>[];
  int start = 0;
  while (true) {
    final idx = lower.indexOf(q, start);
    if (idx < 0) {
      if (start < text.length) {
        spans.add(TextSpan(text: text.substring(start)));
      }
      break;
    }
    if (idx > start) {
      spans.add(TextSpan(text: text.substring(start, idx)));
    }
      spans.add(
        TextSpan(
          text: text.substring(idx, idx + q.length),
          style: style.copyWith(
            backgroundColor: AppTheme.warningAmber.withValues(alpha: isMe ? 0.45 : 0.35),
            color: isMe ? AppTheme.black : AppTheme.white,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    start = idx + q.length;
  }

  return Text.rich(TextSpan(style: style, children: spans));
}

/// Lets the user pick an image source (`Gallery` or `Camera`).
Future<ImageSource?> showChatImageSourceSheet(BuildContext context) {
  return showAroundUModalSheet<ImageSource>(
    context: context,
    maxWidth: 420,
    builder: (ctx) {
      final isNarrow = MediaQuery.sizeOf(ctx).width < 720;
      return Material(
        color: AppTheme.bottomSheetBackgroundColor(ctx),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isNarrow) AppDecorations.dragHandle(ctx),
                Align(
                  alignment: Alignment.centerRight,
                  child: Tooltip(
                    message: 'Close',
                    child: FButton.icon(
                      variant: .ghost,
                      size: .sm,
                      onPress: () => Navigator.pop(ctx),
                      child: Icon(
                        FLucideIcons.x,
                        color: AppTheme.textSecondaryColor(ctx),
                        size: 18,
                      ),
                    ),
                  ),
                ),
                FTileGroup(
                  children: [
                    FTile(
                      prefix: Icon(
                        FLucideIcons.image,
                        color: AppTheme.textPrimaryColor(ctx),
                        size: 18,
                      ),
                      title: Text(
                        'Photo Library',
                        style: AppTheme.sora(
                          color: AppTheme.textPrimaryColor(ctx),
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                      onPress: () => Navigator.pop(ctx, ImageSource.gallery),
                    ),
                    FTile(
                      prefix: Icon(
                        FLucideIcons.camera,
                        color: AppTheme.textPrimaryColor(ctx),
                        size: 18,
                      ),
                      title: Text(
                        'Take Photo',
                        style: AppTheme.sora(
                          color: AppTheme.textPrimaryColor(ctx),
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                      onPress: () => Navigator.pop(ctx, ImageSource.camera),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Previews a selected image and allows attaching an optional caption before send.
Future<({bool send, String caption})?> showChatPhotoPreviewSheet(
  BuildContext context, {
  required Uint8List imageBytes,
  String? recipientLabel,
}) async {
  final captionController = TextEditingController();
  final result = await showAroundUModalSheet<({bool send, String caption})>(
    context: context,
    maxWidth: 500,
    builder: (ctx) {
      final isNarrow = MediaQuery.sizeOf(ctx).width < 720;
      return Material(
        color: AppTheme.bottomSheetBackgroundColor(ctx),
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isNarrow) AppDecorations.dragHandle(ctx),
                  Row(
                    children: [
                      FButton.icon(
                        variant: .ghost,
                        size: .sm,
                        semanticsLabel: 'Close',
                        onPress: () => Navigator.pop(ctx),
                        child: Icon(
                          FLucideIcons.x,
                          color: AppTheme.textSecondaryColor(ctx),
                          size: 18,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          recipientLabel != null && recipientLabel.isNotEmpty
                              ? 'Send to $recipientLabel'
                              : 'Send Photo',
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.sora(
                            color: AppTheme.textPrimaryColor(ctx),
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const SizedBox(width: 40),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 280),
                      child: Image.memory(
                        imageBytes,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FTextField(
                          control: .managed(controller: captionController),
                          textCapitalization: .sentences,
                          maxLength: 500,
                          hint: 'Add a caption...',
                        ),
                      ),
                      const SizedBox(width: 10),
                      AroundUPressScale(
                        enableHaptics: true,
                        child: FButton(
                          variant: .primary,
                          mainAxisSize: .min,
                          prefix: const Icon(FLucideIcons.send, size: 15),
                          onPress: () => Navigator.pop(
                            ctx,
                            (send: true, caption: captionController.text.trim()),
                          ),
                          child: const Text('Send'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
  Future.delayed(const Duration(milliseconds: 300), captionController.dispose);
  return result;
}


