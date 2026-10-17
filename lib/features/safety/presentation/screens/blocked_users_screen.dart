import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../discovery/presentation/controllers/user_providers.dart';
import '../../data/repositories/block_service.dart';

class BlockedUsersScreen extends ConsumerWidget {
  const BlockedUsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';
    final blockService = ref.watch(blockServiceProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Blocked Users',
          style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 18),
        ),
      ),
      body: StreamBuilder<List<String>>(
        stream: blockService.getExplicitlyBlockedByMeStream(currentUserId),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final blockedIds = snapshot.data ?? [];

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

          return ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            itemCount: blockedIds.length,
            separatorBuilder: (context, index) =>
                const Divider(color: AppTheme.borderGray, height: 1),
            itemBuilder: (context, index) {
              final blockedId = blockedIds[index];
              return _BlockedUserTile(
                blockedId: blockedId,
                currentUserId: currentUserId,
              );
            },
          );
        },
      ),
    );
  }
}

class _BlockedUserTile extends ConsumerWidget {
  final String blockedId;
  final String currentUserId;

  const _BlockedUserTile({
    required this.blockedId,
    required this.currentUserId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(userProfileProvider(blockedId));

    return userAsync.when(
      data: (user) {
        final name = user?.name ?? 'Blocked User';
        final avatarUrl = user?.profilePictures.isNotEmpty == true
            ? user!.profilePictures.first
            : '';

        return ListTile(
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          leading: CircleAvatar(
            radius: 22,
            backgroundColor: AppTheme.darkGray,
            backgroundImage: getUserImageProvider(avatarUrl),
          ),
          title: Text(
            name,
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          trailing: OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              side: const BorderSide(color: AppTheme.borderGray),
            ),
            onPressed: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text('Unblock $name?'),
                  content: Text(
                    'They will be able to see you on the radar and send connection requests again.',
                    style: GoogleFonts.inter(
                      color: AppTheme.textSecondary,
                      height: 1.4,
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Unblock'),
                    ),
                  ],
                ),
              );

              if (confirmed == true && context.mounted) {
                await ref.read(blockServiceProvider).unblockUser(
                      blockerId: currentUserId,
                      blockedId: blockedId,
                    );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('$name has been unblocked.')),
                  );
                }
              }
            },
            child: Text(
              'Unblock',
              style: GoogleFonts.inter(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        );
      },
      loading: () => const ListTile(
        leading: CircleAvatar(backgroundColor: AppTheme.darkGray),
        title: Text('Loading...'),
      ),
      error: (error, stack) => ListTile(
        title: Text('User ($blockedId)', style: const TextStyle(color: Colors.white)),
        trailing: OutlinedButton(
          onPressed: () async {
            await ref.read(blockServiceProvider).unblockUser(
                  blockerId: currentUserId,
                  blockedId: blockedId,
                );
          },
          child: const Text('Unblock'),
        ),
      ),
    );
  }
}
