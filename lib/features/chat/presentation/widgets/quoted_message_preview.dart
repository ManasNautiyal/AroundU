import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../data/models/message_model.dart';

/// Rendered above input text field when drafting a reply to a specific message.
class QuotedMessageInputPreview extends StatelessWidget {
  final ReplyToModel replyTo;
  final VoidCallback onCancel;

  const QuotedMessageInputPreview({
    super.key,
    required this.replyTo,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cardBg = theme.colorScheme.surface;
    final primaryColor = theme.colorScheme.primary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cardBg,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outline.withValues(alpha: 0.3),
            width: 1.0,
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 38,
            decoration: BoxDecoration(
              color: primaryColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Replying to ${replyTo.senderName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: primaryColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  replyTo.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
          FButton.icon(
            variant: .ghost,
            size: .xs,
            semanticsLabel: 'Cancel reply',
            onPress: onCancel,
            child: const Icon(FLucideIcons.x, size: 16),
          ),
        ],
      ),
    );
  }
}

/// Rendered inside a message bubble when the message is a reply to another message.
class QuotedMessageBubbleCard extends StatelessWidget {
  final ReplyToModel replyTo;
  final bool isMe;
  final VoidCallback? onTap;

  const QuotedMessageBubbleCard({
    super.key,
    required this.replyTo,
    required this.isMe,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final accentColor = isMe
        ? theme.colorScheme.onPrimary.withValues(alpha: 0.9)
        : theme.colorScheme.primary;

    final containerBg = isMe
        ? (isDark
              ? AppTheme.black.withValues(alpha: 0.2)
              : AppTheme.black.withValues(alpha: 0.08))
        : (isDark
              ? AppTheme.white.withValues(alpha: 0.08)
              : AppTheme.black.withValues(alpha: 0.05));

    final textColor = isMe
        ? theme.colorScheme.onPrimary.withValues(alpha: 0.85)
        : theme.colorScheme.onSurface.withValues(alpha: 0.8);

    final card = Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: containerBg,
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: accentColor, width: 3.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            replyTo.senderName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: accentColor,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            replyTo.text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.sora(fontSize: 12.5, color: textColor, height: 1.25),
          ),
        ],
      ),
    );

    if (onTap == null) return card;
    return AroundUPressScale(
      pressedScale: 0.98,
      onTap: onTap,
      child: card,
    );
  }
}


