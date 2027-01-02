import 'package:material_ui/material_ui.dart';
import '../../../../core/widgets/bottom_padding.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../../../core/config/supabase_config.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../data/repositories/block_service.dart';

/// Standard report reasons shared across profile sheets, discovery reels, and chats.
const List<String> kStandardReportReasons = [
  'Inappropriate photos or content',
  'Harassment or bullying',
  'Spam or scam',
  'Fake profile or impersonation',
  'Underage user',
  'Other',
];

/// Shows a destructive confirmation dialog and blocks [targetUserId] if confirmed.
///
/// Returns `true` when the block succeeded, `false` when cancelled, or `null` if
/// an error occurred.
Future<bool> confirmAndBlockUser(
  BuildContext context,
  WidgetRef ref, {
  required String currentUserId,
  required String targetUserId,
  required String targetName,
  String content =
      'They won\'t be able to see your profile or message you. You can unblock them anytime in Settings.',
  Future<void> Function()? onBeforeComplete,
}) async {
  if (currentUserId.isEmpty || targetUserId.isEmpty) return false;

  final confirmed = await AppDialogs.showConfirmDialog(
    context: context,
    title: 'Block $targetName?',
    content: content,
    cancelText: 'Cancel',
    confirmText: 'Block',
    isDestructive: true,
  );

  if (confirmed != true || !context.mounted) return false;

  try {
    await ref.read(blockServiceProvider).blockUser(
          blockerId: currentUserId,
          blockedId: targetUserId,
        );
    if (onBeforeComplete != null) {
      await onBeforeComplete();
    }
    if (context.mounted) {
      AppFeedback.showInfo(context, '$targetName has been blocked.');
    }
    return true;
  } catch (e) {
    appLog('[UserModeration] blockUser error: $e');
    if (context.mounted) {
      AppFeedback.showError(
        context,
        'Could not block $targetName right now. Please try again.',
      );
    }
    return false;
  }
}

/// Shows a unified report dialog matching [AppDialogs] tokens with optional context
/// details, inline failure handling, and automatic blocking on submission.
///
/// Returns `true` only when the report request succeeded.
Future<bool> showReportUserDialog(
  BuildContext context,
  WidgetRef ref, {
  required String currentUserId,
  required String targetUserId,
  required String targetName,
  required String reportSource,
  bool blockAfterReport = true,
  Future<void> Function()? onAfterReportAndBlock,
}) async {
  if (currentUserId.isEmpty || targetUserId.isEmpty) return false;

  final detailsController = TextEditingController();
  String? selectedReason;
  String? errorMessage;
  bool isSubmitting = false;

  final submitted = await AppDialogs.showAppDialog<bool>(
    context: context,
    builder: (dialogCtx, style, animation) => StatefulBuilder(
      builder: (ctx, setDialogState) => FDialog(
          animation: animation,
          constraints: const BoxConstraints(minWidth: 300, maxWidth: 440),
          builder: (innerCtx, dialogStyle) => Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Report $targetName',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: dialogStyle.titleTextStyle,
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.only(
                        bottom: BottomPadding.of(context, minimum: 16),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Select a reason for reporting this user:',
                            style: AppTheme.sora(
                              color: AppTheme.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ...kStandardReportReasons.map((reason) {
                            final isSelected = selectedReason == reason;
                            return AroundUPressScale(
                              enableHaptics: true,
                              onTap: isSubmitting
                                  ? null
                                  : () => setDialogState(() {
                                        selectedReason = reason;
                                        errorMessage = null;
                                      }),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                margin: const EdgeInsets.only(bottom: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? AppTheme.darkGray
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(
                                    AppTheme.radiusSm,
                                  ),
                                   border: Border.all(
                                     color: isSelected
                                         ? AppTheme.textPrimaryColor(dialogCtx).withValues(alpha: 0.35)
                                         : AppTheme.borderColor(dialogCtx),
                                     width: 0.8,
                                   ),
                                 ),
                                 child: Row(
                                   children: [
                                     Icon(
                                       isSelected
                                           ? FLucideIcons.circleCheck
                                           : FLucideIcons.circle,
                                       size: 16,
                                       color: isSelected
                                           ? AppTheme.textPrimaryColor(dialogCtx)
                                           : AppTheme.textTertiaryColor(dialogCtx),
                                     ),
                                     const SizedBox(width: 10),
                                     Expanded(
                                       child: Text(
                                         reason,
                                         style: AppTheme.sora(
                                           color: isSelected
                                               ? AppTheme.textPrimaryColor(dialogCtx)
                                               : AppTheme.textSecondaryColor(dialogCtx),
                                           fontSize: 13,
                                           fontWeight: isSelected
                                               ? FontWeight.w600
                                               : FontWeight.w400,
                                         ),
                                       ),
                                     ),
                                   ],
                                 ),
                              ),
                            );
                          }),
                          const SizedBox(height: 8),
                          FTextField.multiline(
                            control: .managed(controller: detailsController),
                            enabled: !isSubmitting,
                            maxLines: 3,
                            minLines: 2,
                            maxLength: 300,
                            textCapitalization: .sentences,
                            label: const Text('Additional details (optional)'),
                            hint: 'Tell us what happened',
                          ),
                          if (blockAfterReport) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Submitting will also block $targetName.',
                              style: AppTheme.sora(
                                color: AppTheme.textTertiary,
                                fontSize: 11.5,
                                height: 1.4,
                              ),
                            ),
                          ],
                          if (errorMessage != null) ...[
                            const SizedBox(height: 10),
                            FAlert(
                              variant: .destructive,
                              icon: const Icon(
                                FLucideIcons.triangleAlert,
                                size: 15,
                              ),
                              title: Text(errorMessage!),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    spacing: 10,
                    children: [
                      FButton(
                        variant: .outline,
                        mainAxisSize: .min,
                        onPress: isSubmitting
                            ? null
                            : () => Navigator.pop(dialogCtx, false),
                        child: const Text('Cancel'),
                      ),
                      FButton(
                        variant: .destructive,
                        mainAxisSize: .min,
                        prefix: isSubmitting
                            ? const FCircularProgress(size: .sm)
                            : null,
                        onPress: (selectedReason == null || isSubmitting)
                            ? null
                            : () async {
                                setDialogState(() {
                                  isSubmitting = true;
                                  errorMessage = null;
                                });
                                final extra = detailsController.text.trim();
                                final fullDetails = extra.isEmpty
                                    ? reportSource
                                    : '$reportSource | $extra';
                                try {
                                  await SupabaseConfig.client
                                      .from('reports')
                                      .insert({
                                        'reporter_id': currentUserId,
                                        'reported_user_id': targetUserId,
                                        'reason': selectedReason,
                                        'details': fullDetails.length > 1000
                                            ? fullDetails.substring(0, 1000)
                                            : fullDetails,
                                        'created_at': nowUtcIsoString(),
                                      });
                                  if (blockAfterReport) {
                                    await ref.read(blockServiceProvider).blockUser(
                                          blockerId: currentUserId,
                                          blockedId: targetUserId,
                                        );
                                  }
                                  if (onAfterReportAndBlock != null) {
                                    await onAfterReportAndBlock();
                                  }
                                  if (dialogCtx.mounted) {
                                    Navigator.pop(dialogCtx, true);
                                  }
                                } catch (e) {
                                  appLog('[UserModeration] reportUser error: $e');
                                  if (ctx.mounted) {
                                    setDialogState(() {
                                      isSubmitting = false;
                                      errorMessage =
                                          'Could not submit report right now. Please try again.';
                                    });
                                  }
                                }
                              },
                        child: const Text('Submit Report'),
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

  Future.delayed(const Duration(milliseconds: 300), () {
    detailsController.dispose();
  });

  if (submitted == true && context.mounted) {
    AppFeedback.showInfo(
      context,
      blockAfterReport
          ? 'Report submitted. $targetName has been reported and blocked.'
          : 'Thanks. We will review your report.',
    );
    return true;
  }
  return false;
}


