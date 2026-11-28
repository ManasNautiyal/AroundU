import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../connections/data/repositories/interaction_repository.dart';

/// Prompts the user to confirm and permanently delete the conversation for
/// [matchId]. Returns `true` when deleted, or `false` when cancelled/failed.
Future<bool> confirmAndDeleteChat(
  BuildContext context,
  WidgetRef ref, {
  required String matchId,
  required String peerLabel,
}) async {
  final trimmedMatchId = matchId.trim();
  if (trimmedMatchId.isEmpty) return false;

  final confirmed = await AppDialogs.showConfirmDialog(
    context: context,
    title: 'Delete Chat?',
    content: 'Delete your chat with $peerLabel? This removes all messages.',
    cancelText: 'Cancel',
    confirmText: 'Delete',
    isDestructive: true,
  );
  if (confirmed != true || !context.mounted) return false;

  try {
    await ref.read(interactionRepositoryProvider).deleteChat(
          matchId: trimmedMatchId,
        );
    if (context.mounted) {
      AppFeedback.showInfo(context, 'Chat deleted');
    }
    return true;
  } catch (e) {
    appLog('[DeleteChat] deleteChat error: $e');
    if (context.mounted) {
      AppFeedback.showError(
        context,
        'Could not delete chat right now. Please try again.',
      );
    }
    return false;
  }
}
