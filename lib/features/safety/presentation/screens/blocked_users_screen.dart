import 'package:material_ui/material_ui.dart';
import '../../../../core/widgets/bottom_padding.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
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

    return Title(title: 'Blocked Users · AroundU', color: AppTheme.black, child: AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
        childPad: false,
        header: FHeader.nested(
          titleAlignment: Alignment.centerLeft,
          prefixes: [
            FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
          ],
          title: Text(
            'Blocked Users',
            style: AppTheme.sora(
              fontWeight: FontWeight.w600,
              fontSize: 18,
              color: AppTheme.textPrimaryColor(context),
            ),
          ),
        ),
        child: blockedIdsAsync.when(
          loading: () => const AroundULoadingView(),
          error: (_, _) => const AroundUEmptyState(
            icon: FLucideIcons.wifiOff,
            title: 'Couldn\'t Load List',
            description: 'Could not load blocked users right now.',
          ),
          data: (blockedIds) {
            if (blockedIds.isEmpty) {
              return const AroundUEmptyState(
                icon: FLucideIcons.ban,
                title: 'No Blocked Users',
                description: 'Users you block will appear here.',
              );
            }

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView.separated(
                  padding: EdgeInsets.only(
                    left: 16,
                    right: 16,
                    top: 12,
                    bottom: BottomPadding.of(context, minimum: 12),
                  ),
                  itemCount: blockedIds.length,
                  separatorBuilder: (context, index) => Divider(
                    color: AppTheme.borderColor(context),
                    height: 1,
                    thickness: 0.8,
                  ),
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
      ),
    ));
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
    return AroundUPressScale(
      enableHaptics: true,
      child: FButton(
        variant: .outline,
        size: .sm,
        mainAxisSize: .min,
        prefix: _isUnblocking ? const FCircularProgress(size: .sm) : null,
        onPress: _isUnblocking ? null : () => _confirmAndUnblock(displayName),
        child: Text(_isUnblocking ? 'Unblocking...' : 'Unblock'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(userProfileProvider(widget.blockedId));

    return userAsync.when(
      data: (user) {
        final loadedName = user?.name.trim() ?? '';
        final name = loadedName.isEmpty ? 'Blocked User' : loadedName;
        final avatarUrl = user?.profilePicture ?? '';

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              AroundUAvatar(imageUrl: avatarUrl, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.sora(
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimaryColor(context),
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    SelectableText(
                      'ID: ${widget.blockedId}',
                      style: AppTheme.sora(
                        color: AppTheme.textSecondaryColor(context),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _buildUnblockButton(name),
            ],
          ),
        );
      },
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppTheme.componentSurfaceColor(context),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 14),
            Text(
              'Loading...',
              style: AppTheme.sora(
                color: AppTheme.textSecondaryColor(context),
                fontSize: 13.5,
              ),
            ),
          ],
        ),
      ),
      error: (error, stack) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppTheme.componentSurfaceColor(context),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Blocked User',
                    style: AppTheme.sora(
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimaryColor(context),
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  SelectableText(
                    'ID: ${widget.blockedId}',
                    style: AppTheme.sora(
                      color: AppTheme.textSecondaryColor(context),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _buildUnblockButton('Blocked User'),
          ],
        ),
      ),
    );
  }
}


