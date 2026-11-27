import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/config/supabase_config.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/utils/input_sanitizer.dart';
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
      'They will not be able to see your profile or send you messages. You can unblock them anytime from Settings.',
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

  final submitted = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        backgroundColor: AppTheme.offBlack,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusXl),
          side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        title: Text(
          'Report $targetName',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            color: Colors.white,
            fontSize: 17,
            letterSpacing: -0.2,
          ),
        ),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Select a reason for reporting this user:',
                  style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 8),
                ...kStandardReportReasons.map((reason) {
                  final isSelected = selectedReason == reason;
                  return InkWell(
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    onTap: isSubmitting
                        ? null
                        : () => setDialogState(() {
                              selectedReason = reason;
                              errorMessage = null;
                            }),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isSelected
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 19,
                            color: isSelected
                                ? Colors.white
                                : AppTheme.textTertiary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              reason,
                              style: GoogleFonts.inter(
                                color: isSelected
                                    ? Colors.white
                                    : AppTheme.textSecondary,
                                fontSize: 13.5,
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
                const SizedBox(height: 10),
                TextField(
                  controller: detailsController,
                  enabled: !isSubmitting,
                  maxLines: 2,
                  maxLength: 300,
                  textCapitalization: TextCapitalization.sentences,
                  style: GoogleFonts.inter(color: Colors.white, fontSize: 13),
                  decoration: AppDecorations.input(
                    label: 'Additional details (optional)',
                    hint: 'Share helpful context for moderators...',
                  ),
                ),
                if (blockAfterReport) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Submitting will also block $targetName so they can no longer view your profile or message you.',
                    style: GoogleFonts.inter(
                      color: AppTheme.textTertiary,
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                  ),
                ],
                if (errorMessage != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.errorRed.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      border: Border.all(
                        color: AppTheme.errorRed.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      errorMessage!,
                      style: GoogleFonts.inter(
                        color: AppTheme.errorRed,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: isSubmitting ? null : () => Navigator.pop(dialogCtx, false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
                fontSize: 13.5,
              ),
            ),
          ),
          FilledButton(
            style: AppButtons.destructive(borderRadius: AppTheme.radiusMd),
            onPressed: (selectedReason == null || isSubmitting)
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
                      await SupabaseConfig.client.from('reports').insert({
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
            child: isSubmitting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Submit Report'),
          ),
        ],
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
          : 'Report submitted. Thank you for helping keep AroundU safe.',
    );
    return true;
  }
  return false;
}
