import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../discovery/data/models/nearby_user.dart';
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

  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (modalContext) {
      return StatefulBuilder(
        builder: (builderContext, setModalState) {
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(builderContext).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Container(
                    decoration: AppDecorations.bottomSheet(),
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                    child: SafeArea(
                      top: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppDecorations.dragHandle(),
                          Row(
                            children: [
                              ClipOval(
                                child: getUserImageWidget(
                                  targetUser.profilePicture,
                                  width: 40,
                                  height: 40,
                                  fit: BoxFit.cover,
                                ),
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
                                      style: GoogleFonts.inter(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 17,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                    Text(
                                      'Send a friendly intro!',
                                      style: GoogleFonts.inter(
                                        color: AppTheme.textSecondary,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: AppTheme.textSecondary,
                                  size: 20,
                                ),
                                tooltip: 'Close',
                                onPressed: isSending
                                    ? null
                                    : () => Navigator.pop(modalContext, false),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          TextField(
                            controller: textController,
                            autofocus: true,
                            enabled: !isSending,
                            maxLines: 4,
                            minLines: 2,
                            maxLength: 500,
                            textCapitalization: TextCapitalization.sentences,
                            onChanged: (_) {
                              if (errorText != null) {
                                setModalState(() => errorText = null);
                              }
                            },
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                            decoration: AppDecorations.input(
                              label: 'Intro Message',
                              hint: 'Say something nice to break the ice...',
                            ).copyWith(
                              alignLabelWithHint: true,
                              errorText: errorText,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            style: AppButtons.primary(
                              borderRadius: AppTheme.radiusMd,
                            ),
                            onPressed: isSending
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
                                          msg = 'Please enter a valid intro message.';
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
                            child: isSending
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.black,
                                    ),
                                  )
                                : const Text('Send Request'),
                          ),
                        ],
                      ),
                    ),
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
      'Chat request sent to ${targetUser.name}!',
    );
    return true;
  }
  return false;
}
