import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/message_model.dart';

class MessageReactionBar extends StatelessWidget {
  final MessageModel message;
  final bool isMe;
  final String? currentUserId;
  final bool canReply;
  final Function(String emoji) onReactionSelected;
  final VoidCallback onReply;
  final VoidCallback onDelete;
  final VoidCallback? onStar;

  const MessageReactionBar({
    super.key,
    required this.message,
    required this.isMe,
    this.currentUserId,
    this.canReply = true,
    required this.onReactionSelected,
    required this.onReply,
    required this.onDelete,
    this.onStar,
  });

  static const List<String> defaultEmojis = ['👍', '❤️', '😂', '😮', '😢', '🔥'];

  static void show({
    required BuildContext context,
    required MessageModel message,
    required bool isMe,
    String? currentUserId,
    bool canReply = true,
    required Function(String emoji) onReactionSelected,
    required VoidCallback onReply,
    required VoidCallback onDelete,
    VoidCallback? onStar,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => MessageReactionBar(
        message: message,
        isMe: isMe,
        currentUserId: currentUserId,
        canReply: canReply,
        onReactionSelected: onReactionSelected,
        onReply: onReply,
        onDelete: onDelete,
        onStar: onStar,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const cardBg = AppTheme.darkGray;
    const borderBg = AppTheme.borderGray;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (defaultEmojis.isNotEmpty && !message.isDeleted) ...[
              // Emoji Reaction Bar Floating Pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: borderBg, width: 0.8),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: defaultEmojis.map((emoji) {
                    final uid = currentUserId?.trim() ?? '';
                    final isSelected = uid.isNotEmpty
                        ? message.reactions[uid] == emoji
                        : message.reactions.containsValue(emoji);
                    return GestureDetector(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        Navigator.pop(context);
                        onReactionSelected(emoji);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? Colors.white.withValues(alpha: 0.15)
                              : Colors.transparent,
                          shape: BoxShape.circle,
                        ),
                        child: Text(emoji, style: const TextStyle(fontSize: 26)),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 14),
            ],

            // Actions Container
            Container(
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: borderBg, width: 0.8),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Material(
                type: MaterialType.transparency,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                  if (canReply && !message.isDeleted)
                    ListTile(
                      leading: const Icon(Icons.reply_rounded, color: Colors.white70),
                      title: Text(
                        'Reply',
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                          fontSize: 15,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        onReply();
                      },
                    ),
                  if (!message.isDeleted && message.text.trim().isNotEmpty)
                    ListTile(
                      leading: const Icon(Icons.copy_rounded, color: Colors.white70),
                      title: Text(
                        'Copy Text',
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                          fontSize: 15,
                        ),
                      ),
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: message.text));
                        Navigator.pop(context);
                        AppFeedback.showInfo(
                          context,
                          'Copied',
                        );
                      },
                    ),
                  if (onStar != null)
                    ListTile(
                      leading: Icon(
                        message.isStarred
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color: message.isStarred ? Colors.amber : Colors.white70,
                      ),
                      title: Text(
                        message.isStarred ? 'Unstar Message' : 'Star Message',
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                          fontSize: 15,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        onStar!();
                      },
                    ),
                  if (isMe && !message.isDeleted)
                    ListTile(
                      leading: const Icon(
                        Icons.delete_outline_rounded,
                        color: Color(0xFFFF6B6B),
                      ),
                      title: Text(
                        'Delete Message',
                        style: GoogleFonts.inter(
                          color: const Color(0xFFFF6B6B),
                          fontWeight: FontWeight.w500,
                          fontSize: 15,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        onDelete();
                      },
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

class MessageReactionDisplay extends StatelessWidget {
  final Map<String, String> reactions;
  final VoidCallback? onTap;

  const MessageReactionDisplay({
    super.key,
    required this.reactions,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (reactions.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    // Aggregate unique emojis and count
    final uniqueEmojis = reactions.values.toSet().toList();

    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF263238) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outline.withValues(alpha: 0.3),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(uniqueEmojis.join(' '), style: const TextStyle(fontSize: 12)),
          if (reactions.length > 1) ...[
            const SizedBox(width: 4),
            Text(
              '${reactions.length}',
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return badge;
    return GestureDetector(onTap: onTap, child: badge);
  }
}
