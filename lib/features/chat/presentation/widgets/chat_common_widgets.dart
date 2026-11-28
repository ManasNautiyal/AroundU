import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/date_time_utils.dart';

/// Date separator pill shared by 1-on-1 chats and proximity rooms.
class ChatDateDivider extends StatelessWidget {
  final DateTime timestamp;

  const ChatDateDivider({super.key, required this.timestamp});

  @override
  Widget build(BuildContext context) {
    final text = formatLocalDateLabel(timestamp);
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
    return Material(
      color: AppTheme.darkGray,
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: AppTheme.borderLight, width: 0.9),
      ),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: unseenCount > 0 ? 12 : 9,
            vertical: 9,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: Colors.white,
                size: 20,
              ),
              if (unseenCount > 0) ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.activeGreen,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    unseenCount > 99 ? '99+' : '$unseenCount',
                    style: GoogleFonts.inter(
                      color: Colors.black,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ],
          ),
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
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.wifi_off_rounded,
              size: 32,
              color: AppTheme.textTertiary,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 13.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              style: AppButtons.secondary(borderRadius: 12, fontSize: 13),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Try Again'),
            ),
          ],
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
          color: AppTheme.darkGray,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(AppTheme.radiusLg),
            topRight: Radius.circular(AppTheme.radiusLg),
            bottomLeft: Radius.circular(AppTheme.radiusXs),
            bottomRight: Radius.circular(AppTheme.radiusLg),
          ),
          border: Border.all(color: AppTheme.borderGray, width: 0.8),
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
                        color: Colors.white.withValues(alpha: 0.45 + 0.45 * pulse),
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
          backgroundColor: isMe
              ? Colors.amber.withValues(alpha: 0.45)
              : Colors.amber.withValues(alpha: 0.35),
          color: isMe ? Colors.black : Colors.white,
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
  return showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      decoration: AppDecorations.bottomSheet(),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppDecorations.dragHandle(),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: Colors.white),
              title: Text(
                'Photo Library',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            const Divider(color: AppTheme.borderGray, height: 1),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined, color: Colors.white),
              title: Text(
                'Take Photo',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Previews a selected image and allows attaching an optional caption before send.
Future<({bool send, String caption})?> showChatPhotoPreviewSheet(
  BuildContext context, {
  required Uint8List imageBytes,
  String? recipientLabel,
}) async {
  final captionController = TextEditingController();
  final result = await showModalBottomSheet<({bool send, String caption})>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(ctx).viewInsets.bottom,
      ),
      child: Container(
        decoration: AppDecorations.bottomSheet(),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppDecorations.dragHandle(),
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white70),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                    Expanded(
                      child: Text(
                        recipientLabel != null && recipientLabel.isNotEmpty
                            ? 'Send to $recipientLabel'
                            : 'Send Photo',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 48),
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
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppTheme.darkGray,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: AppTheme.borderGray,
                            width: 0.8,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: TextField(
                          controller: captionController,
                          textCapitalization: TextCapitalization.sentences,
                          maxLength: 500,
                          style: GoogleFonts.inter(
                            color: Colors.white,
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: 'Add a caption...',
                            hintStyle: GoogleFonts.inter(
                              color: AppTheme.textTertiary,
                              fontSize: 14,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 44,
                      child: FilledButton.icon(
                        style: AppButtons.primary(borderRadius: 22),
                        onPressed: () => Navigator.pop(
                          ctx,
                          (send: true, caption: captionController.text.trim()),
                        ),
                        icon: const Icon(Icons.send_rounded, size: 17),
                        label: const Text('Send'),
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
  Future.delayed(const Duration(milliseconds: 300), captionController.dispose);
  return result;
}
