import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../chat/presentation/controllers/proximity_rooms_controller.dart';
import '../../../connections/data/repositories/interaction_repository.dart';
import '../../../discovery/data/repositories/discovery_repository.dart';
import '../../../discovery/presentation/controllers/user_providers.dart';
import '../../data/repositories/block_service.dart';

class BlockedUsersScreen extends ConsumerWidget {
  const BlockedUsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';
    final blockedIdsAsync = ref.watch(
      blockedUsersStreamProvider(currentUserId: currentUserId),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Blocked Users',
          style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 18),
        ),
      ),
      body: blockedIdsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: Text(
            'Could not load blocked users right now.',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: AppTheme.textSecondary,
            ),
          ),
        ),
        data: (blockedIds) {
          if (blockedIds.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: const BoxDecoration(
                      color: AppTheme.darkGray,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.block_outlined,
                      size: 44,
                      color: AppTheme.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No Blocked Users',
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Users you block will appear here.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            );
          }

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                itemCount: blockedIds.length,
                separatorBuilder: (context, index) =>
                    const Divider(color: AppTheme.borderGray, height: 1),
                itemBuilder: (context, index) {
                  final blockedId = blockedIds[index];
                  return _BlockedUserTile(
                    key: ValueKey('blocked_user_$blockedId'),
                    blockedId: blockedId,
                    currentUserId: currentUserId,
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BlockedUserTile extends ConsumerStatefulWidget {
  final String blockedId;
  final String currentUserId;

  const _BlockedUserTile({
    super.key,
    required this.blockedId,
    required this.currentUserId,
  });

  @override
  ConsumerState<_BlockedUserTile> createState() => _BlockedUserTileState();
}

class _BlockedUserTileState extends ConsumerState<_BlockedUserTile> {
  bool _isUnblocking = false;

  Future<void> _confirmAndUnblock(String displayName) async {
    if (_isUnblocking) return;
    final confirmed = await AppDialogs.showConfirmDialog(
      context: context,
      title: 'Unblock $displayName?',
      content:
          'They\'ll be able to see you nearby and interact with you again.',
      cancelText: 'Cancel',
      confirmText: 'Unblock',
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isUnblocking = true);
    try {
      await ref.read(blockServiceProvider).unblockUser(
            blockerId: widget.currentUserId,
            blockedId: widget.blockedId,
          );
      ref.invalidate(userProfileProvider(widget.blockedId));
      try {
        ref.read(interactionRepositoryProvider).notifyInteractionsChanged();
      } catch (_) {}
      ref.invalidate(
        rawNearbyUsersProvider(currentUserId: widget.currentUserId),
      );
      ref.invalidate(proximityRoomsProvider);

      if (mounted) {
        AppFeedback.showInfo(context, '$displayName has been unblocked.');
      }
    } catch (_) {
      if (mounted) {
        AppFeedback.showError(
          context,
          'Could not unblock $displayName right now. Please try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUnblocking = false);
      }
    }
  }

  Widget _buildUnblockButton(String displayName) {
    return OutlinedButton(
      style: AppButtons.secondary(
        borderRadius: 12,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        fontSize: 12,
      ),
      onPressed: _isUnblocking ? null : () => _confirmAndUnblock(displayName),
      child: _isUnblocking
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Text(
              'Unblock',
              style: GoogleFonts.inter(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(userProfileProvider(widget.blockedId));

    return userAsync.when(
      data: (user) {
        final name = user?.name ?? 'Blocked User';
        final avatarUrl = user?.profilePicture ?? '';

        return ListTile(
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          leading: CircleAvatar(
            radius: 22,
            backgroundColor: AppTheme.darkGray,
            backgroundImage: getUserImageProvider(avatarUrl),
          ),
          title: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          trailing: _buildUnblockButton(name),
        );
      },
      loading: () => ListTile(
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        leading: Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(
            color: AppTheme.darkGray,
            shape: BoxShape.circle,
          ),
        ),
        title: Text(
          'Loading...',
          style: GoogleFonts.inter(
            color: AppTheme.textSecondary,
            fontSize: 13.5,
          ),
        ),
      ),
      error: (error, stack) => ListTile(
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        leading: const CircleAvatar(
          radius: 22,
          backgroundColor: AppTheme.darkGray,
          child: Icon(Icons.person_outline_rounded, color: AppTheme.textTertiary),
        ),
        title: Text(
          'Blocked User',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        trailing: _buildUnblockButton('Blocked User'),
      ),
    );
  }
}
