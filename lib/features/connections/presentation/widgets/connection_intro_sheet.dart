import 'package:material_ui/material_ui.dart';
import '../../../../core/widgets/bottom_padding.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../chat/presentation/screens/chat_screen.dart';
import '../../../discovery/data/models/nearby_user.dart';
import '../../data/models/message_request_model.dart';
import '../../data/repositories/interaction_repository.dart';

/// Shows the unified intro message sheet when sending a connection request.
///
/// Displays inline validation and error messages directly inside the sheet so
/// feedback is never obscured by the soft keyboard or modal barrier.
/// Returns `true` when the request was successfully sent.
Future<bool> showConnectionIntroSheet(
  BuildContext context,
  WidgetRef ref, {
  required String currentUserId,
  required UserModel targetUser,
}) async {
  final textController = TextEditingController();
  bool isSending = false;
  String? errorText;

    final sent = await showAroundUModalSheet<bool>(
      context: context,
      maxWidth: 480,
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (builderContext, setModalState) {
            final isNarrow = MediaQuery.sizeOf(builderContext).width < 720;
            return Material(
              color: AppTheme.bottomSheetBackgroundColor(builderContext),
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(builderContext).bottom,
                ),
                child: SingleChildScrollView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    BottomPadding.of(context, minimum: 24),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (isNarrow) AppDecorations.dragHandle(modalContext),
                        Row(
                          children: [
                            AroundUAvatar(
                              imageUrl: targetUser.profilePicture,
                              size: 42,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Text ${targetUser.name}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTheme.sora(
                                      color: AppTheme.textPrimaryColor(builderContext),
                                      fontWeight: FontWeight.w600,
                                      fontSize: 17,
                                    ),
                                  ),
                                  Text(
                                    'Say hello first.',
                                    style: AppTheme.sora(
                                      color: AppTheme.textSecondaryColor(builderContext),
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          Tooltip(
                            message: 'Close',
                            child: FButton.icon(
                              variant: .ghost,
                              size: .sm,
                              onPress: isSending
                                  ? null
                                  : () => Navigator.pop(modalContext, false),
                              child: const Icon(
                                FLucideIcons.x,
                                color: AppTheme.textSecondary,
                                size: 18,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      FTextField.multiline(
                        control: .managed(
                          controller: textController,
                          onChange: (_) {
                            if (errorText != null) {
                              setModalState(() => errorText = null);
                            }
                          },
                        ),
                        autofocus: true,
                        enabled: !isSending,
                        maxLines: 4,
                        minLines: 2,
                        maxLength: 500,
                        textCapitalization: .sentences,
                        label: const Text('Message'),
                        hint: 'Write a short message',
                      ),
                      if (errorText != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(
                                FLucideIcons.circleAlert,
                                size: 14,
                                color: AppTheme.errorRed,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                errorText!,
                                style: AppTheme.sora(
                                  color: AppTheme.errorRed,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 16),
                      AroundUPressScale(
                        enableHaptics: true,
                        child: FButton(
                          variant: .primary,
                          size: .lg,
                          onPress: isSending
                              ? null
                              : () async {
                                  final message = textController.text.trim();
                                  if (message.isEmpty) {
                                    setModalState(() {
                                      errorText =
                                          'Please type a short intro message first.';
                                    });
                                    return;
                                  }

                                  setModalState(() {
                                    isSending = true;
                                    errorText = null;
                                  });
                                  try {
                                    final repo = ref.read(
                                      interactionRepositoryProvider,
                                    );
                                    await repo.sendConnectionRequest(
                                      currentUserId: currentUserId,
                                      targetUserId: targetUser.uid,
                                      introMessage: message,
                                    );
                                    if (builderContext.mounted) {
                                      Navigator.pop(builderContext, true);
                                    }
                                  } catch (e, st) {
                                    appLog(
                                      '[ConnectionIntroSheet] sendConnectionRequest error: $e\n$st',
                                    );
                                    if (builderContext.mounted) {
                                      final String msg;
                                      if (e is PostgrestException) {
                                        final lower = e.message.toLowerCase();
                                        if (lower.contains('declined')) {
                                          msg = 'This connection request was already declined.';
                                        } else if (lower.contains('already connected')) {
                                          msg = 'You are already connected with this user.';
                                        } else if (lower.contains('pending')) {
                                          msg = 'You already have a pending request with this user.';
                                        } else if (lower.contains('cannot send')) {
                                          msg = 'Cannot send a connection request to this user.';
                                        } else {
                                          msg = 'Couldn\'t send your request right now. Please try again.';
                                        }
                                      } else if (e is ArgumentError) {
                                        msg = 'Please write a message.';
                                      } else if (e is Exception) {
                                        final raw = e
                                            .toString()
                                            .replaceFirst('Exception: ', '')
                                            .trim();
                                        final lower = raw.toLowerCase();
                                        final looksInternal = lower.contains('socketexception') ||
                                            lower.contains('clientexception') ||
                                            lower.contains('sql') ||
                                            lower.contains('relation ') ||
                                            lower.contains('postgres');
                                        msg = (!looksInternal && raw.isNotEmpty && raw.length <= 140)
                                            ? raw
                                            : 'Couldn\'t send your request. Please try again.';
                                      } else {
                                        msg = 'Couldn\'t send your request. Please try again.';
                                      }
                                      setModalState(() {
                                        isSending = false;
                                        errorText = msg;
                                      });
                                    }
                                  }
                                },
                          prefix: isSending
                              ? const FCircularProgress(size: .sm)
                              : const Icon(FLucideIcons.send, size: 16),
                          child: Text(isSending ? 'Sending...' : 'Send Request'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );

  // Defer disposal until exit animation completes so rebuilding TextField won't fail.
  Future.delayed(const Duration(milliseconds: 300), () {
    textController.dispose();
  });

  if (sent == true && context.mounted) {
    AppFeedback.showSuccess(
      context,
      'Chat request sent to ${targetUser.name}',
    );
    return true;
  }
  return false;
}

/// Shared modal sheet for reviewing and responding to an incoming connection request.
Future<void> showIncomingConnectionRequestSheet(
  BuildContext context,
  WidgetRef ref, {
  required UserModel senderUser,
  required MessageRequestModel request,
  bool popParentBeforeChat = false,
}) async {
  bool isProcessing = false;

  await showAroundUModalSheet<void>(
    context: context,
    maxWidth: 480,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (builderContext, setSheetState) {
          final isNarrow = MediaQuery.sizeOf(builderContext).width < 720;
          return Material(
            color: AppTheme.bottomSheetBackgroundColor(builderContext),
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(builderContext).bottom,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isNarrow) AppDecorations.dragHandle(sheetContext),
                      Row(
                        children: [
                          AroundUAvatar(
                            imageUrl: senderUser.profilePicture,
                            size: 46,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  senderUser.name,
                                  style: AppTheme.sora(
                                    color: AppTheme.textPrimaryColor(builderContext),
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  'Sent you a chat request',
                                  style: AppTheme.sora(
                                    color: AppTheme.textSecondaryColor(builderContext),
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Tooltip(
                            message: 'Close',
                            child: FButton.icon(
                              variant: .ghost,
                              size: .sm,
                              onPress: isProcessing
                                  ? null
                                  : () => Navigator.pop(sheetContext),
                              child: Icon(
                                FLucideIcons.x,
                                color: AppTheme.textSecondaryColor(builderContext),
                                size: 18,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      FCard(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Text(
                            '"${request.introMessage}"',
                            style: AppTheme.sora(
                              color: AppTheme.textPrimaryColor(builderContext),
                              fontSize: 14,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: AroundUPressScale(
                              enableHaptics: true,
                              child: FButton(
                                variant: .outline,
                                size: .lg,
                                onPress: isProcessing
                                    ? null
                                    : () async {
                                        setSheetState(() => isProcessing = true);
                                        try {
                                          await ref
                                              .read(
                                                interactionRepositoryProvider,
                                              )
                                              .declineConnectionRequest(
                                                request.id,
                                              );
                                          if (sheetContext.mounted) {
                                            Navigator.pop(sheetContext);
                                          }
                                          if (context.mounted) {
                                            AppFeedback.showInfo(
                                              context,
                                              'Declined request from ${senderUser.name}.',
                                            );
                                          }
                                        } catch (_) {
                                          if (sheetContext.mounted) {
                                            setSheetState(
                                              () => isProcessing = false,
                                            );
                                          }
                                        }
                                      },
                                child: const Text('Decline'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: AroundUPressScale(
                              enableHaptics: true,
                              child: FButton(
                                variant: .primary,
                                size: .lg,
                                onPress: isProcessing
                                    ? null
                                    : () async {
                                        setSheetState(() => isProcessing = true);
                                        try {
                                          final matchId = await ref
                                              .read(
                                                interactionRepositoryProvider,
                                              )
                                              .acceptConnectionRequest(request);
                                          if (sheetContext.mounted) {
                                            Navigator.pop(sheetContext);
                                          }
                                          if (context.mounted &&
                                              matchId.isNotEmpty) {
                                            if (popParentBeforeChat) {
                                              Navigator.pop(context);
                                            }
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => ChatScreen(
                                                  matchId: matchId,
                                                  targetUser: senderUser,
                                                ),
                                              ),
                                            );
                                          }
                                        } catch (_) {
                                          if (sheetContext.mounted) {
                                            setSheetState(
                                              () => isProcessing = false,
                                            );
                                          }
                                        }
                                      },
                                prefix: isProcessing
                                    ? const FCircularProgress(size: .sm)
                                    : null,
                                child: Text(
                                  isProcessing
                                      ? 'Accepting...'
                                      : 'Accept & Chat',
                                ),
                              ),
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
    },
  );
}


