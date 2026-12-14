import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';

class VoiceNoteBubblePlayer extends StatelessWidget {
  final String? audioUrl;
  final int durationSeconds;
  final bool isMe;

  const VoiceNoteBubblePlayer({
    super.key,
    this.audioUrl,
    required this.durationSeconds,
    required this.isMe,
  });

  String _formatDuration(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primaryColor = widgetColor(theme);
    final subTextColor = isMe
        ? theme.colorScheme.onPrimary.withValues(alpha: 0.7)
        : theme.colorScheme.onSurface.withValues(alpha: 0.6);

    final totalSecs = durationSeconds > 0 ? durationSeconds : 5;

    return AroundUPressScale(
      enableHaptics: true,
      onTap: () {
        AppFeedback.showInfo(
          context,
          'Voice message playback is currently not supported.',
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 2.0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: primaryColor,
              ),
              child: Icon(
                FLucideIcons.mic,
                color: isMe
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onPrimary,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Voice Note',
                  style: AppTheme.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isMe
                        ? theme.colorScheme.onPrimary
                        : theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatDuration(totalSecs),
                  style: AppTheme.inter(
                    fontSize: 11,
                    color: subTextColor,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 16),
          ],
        ),
      ),
    );
  }

  Color widgetColor(ThemeData theme) {
    return isMe
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.primary;
  }
}
