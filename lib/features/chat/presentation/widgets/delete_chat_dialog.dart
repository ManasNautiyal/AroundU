import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../connections/data/repositories/interaction_repository.dart';
import '../../../connections/presentation/controllers/chat_indicators_provider.dart';

/// Prompts the user to confirm and delete the conversation for [matchId] on
/// their side only. Returns `true` when deleted, or `false` when cancelled/failed.
Future<bool> confirmAndDeleteChat(
  BuildContext context,
  WidgetRef ref, {
  required String matchId,
  required String peerLabel,
  String currentUserId = '',
  bool isPeerDeleted = false,
}) async {
  final trimmedMatchId = matchId.trim();
  if (trimmedMatchId.isEmpty) return false;

  final confirmed = await AppDialogs.showConfirmDialog(
    context: context,
    title: 'Delete Chat?',
    content: isPeerDeleted
        ? 'Remove this chat with Deleted User from your inbox?'
        : 'Delete your chat with $peerLabel? This removes the chat on your side only.',
    cancelText: 'Cancel',
    confirmText: 'Delete',
    isDestructive: true,
  );
  if (confirmed != true || !context.mounted) return false;

  try {
    final repo = ref.read(interactionRepositoryProvider);
    await repo.deleteChat(matchId: trimmedMatchId);
    if (currentUserId.isNotEmpty) {
      await ref
          .read(hiddenChatsProvider(currentUserId).notifier)
          .markChatDeleted(
            trimmedMatchId,
            repo.lastDeletedAtForMatch(trimmedMatchId),
          );
    }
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


