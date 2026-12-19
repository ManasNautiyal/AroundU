import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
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
    showAroundUModalSheet<void>(
      context: context,
      maxWidth: 420,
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
    return AppTheme.ensureForuiTheme(
      context,
      Material(
        color: AppTheme.bottomSheetBackgroundColor(context),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Tooltip(
                    message: 'Close',
                    child: FButton.icon(
                      variant: .ghost,
                      size: .sm,
                      onPress: () => Navigator.pop(context),
                      child: Icon(
                        FLucideIcons.x,
                        color: AppTheme.textSecondaryColor(context),
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
              if (defaultEmojis.isNotEmpty && !message.isDeleted) ...[
                // Emoji Reaction Bar Floating Pill
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.darkGray,
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(color: AppTheme.borderGray, width: 0.9),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: defaultEmojis.map((emoji) {
                      final uid = currentUserId?.trim() ?? '';
                      final isSelected = uid.isNotEmpty
                          ? message.reactions[uid] == emoji
                          : message.reactions.containsValue(emoji);
                      return AroundUPressScale(
                        enableHaptics: true,
                        pressedScale: 0.85,
                        onTap: () {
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
                                 ? AppTheme.textPrimaryColor(context).withValues(alpha: 0.16)
                                 : Colors.transparent,
                             shape: BoxShape.circle,
                           ),
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: 24),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              FTileGroup(
                children: [
                  if (canReply && !message.isDeleted)
                    FTile(
                      prefix: Icon(
                        FLucideIcons.reply,
                        color: AppTheme.textSecondaryColor(context).withValues(alpha: 0.7),
                        size: 18,
                      ),
                      title: Text(
                        'Reply',
                        style: AppTheme.sora(
                          color: AppTheme.textPrimaryColor(context),
                          fontWeight: FontWeight.w500,
                          fontSize: 15,
                        ),
                      ),
                      onPress: () {
                        Navigator.pop(context);
                        onReply();
                      },
                    ),
                  if (!message.isDeleted && message.text.trim().isNotEmpty)
                    FTile(
                      prefix: Icon(
                        FLucideIcons.copy,
                        color: AppTheme.textSecondaryColor(context).withValues(alpha: 0.7),
                        size: 18,
                      ),
                      title: Text(
                        'Copy Text',
                        style: AppTheme.sora(
                          color: AppTheme.textPrimaryColor(context),
                          fontWeight: FontWeight.w500,
                          fontSize: 15,
                        ),
                      ),
                      onPress: () {
                        Clipboard.setData(ClipboardData(text: message.text));
                        Navigator.pop(context);
                        AppFeedback.showInfo(
                          context,
                          'Copied',
                        );
                      },
                    ),
                  if (onStar != null)
                    FTile(
                      prefix: Icon(
                        FLucideIcons.star,
                        color: message.isStarred ? AppTheme.warningAmber : AppTheme.textSecondaryColor(context).withValues(alpha: 0.7),
                        size: 18,
                      ),
                      title: Text(
                        message.isStarred ? 'Unstar Message' : 'Star Message',
                        style: AppTheme.sora(
                          color: AppTheme.textPrimaryColor(context),
                          fontWeight: FontWeight.w500,
                          fontSize: 15,
                        ),
                      ),
                      onPress: () {
                        Navigator.pop(context);
                        onStar!();
                      },
                    ),
                  if (isMe && !message.isDeleted)
                    FTile(
                      variant: .destructive,
                      prefix: const Icon(
                        FLucideIcons.trash2,
                        color: AppTheme.errorRed,
                        size: 18,
                      ),
                      title: Text(
                        'Delete Message',
                        style: AppTheme.sora(
                          color: AppTheme.errorRed,
                          fontWeight: FontWeight.w500,
                          fontSize: 15,
                        ),
                      ),
                      onPress: () {
                        Navigator.pop(context);
                        onDelete();
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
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
        color: isDark ? AppTheme.componentSurfaceColor(context) : AppTheme.cardBackgroundColor(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outline.withValues(alpha: 0.3),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.scrimColor(context).withValues(alpha: 0.1),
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


