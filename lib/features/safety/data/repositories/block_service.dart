import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';

part 'block_service.g.dart';

class BlockService {
  final SupabaseClient _client;

  BlockService({SupabaseClient? client})
      : _client = client ?? SupabaseConfig.client;

  /// Blocks a user.
  Future<void> blockUser({
    required String blockerId,
    required String blockedId,
  }) async {
    try {
      await _client.from('blocks').upsert({
        'blocker_id': blockerId,
        'blocked_id': blockedId,
        'created_at': DateTime.now().toIso8601String(),
      });

      // Delete existing matches between the two users (cascades to messages in Postgres)
      await _client
          .from('matches')
          .delete()
          .or('and(user1_id.eq.$blockerId,user2_id.eq.$blockedId),and(user1_id.eq.$blockedId,user2_id.eq.$blockerId)');

      // Delete connection requests between the two users
      await _client
          .from('connection_requests')
          .delete()
          .or('and(sender_id.eq.$blockerId,receiver_id.eq.$blockedId),and(sender_id.eq.$blockedId,receiver_id.eq.$blockerId)');

      // Delete likes between the two users
      await _client
          .from('likes')
          .delete()
          .or('and(sender_id.eq.$blockerId,receiver_id.eq.$blockedId),and(sender_id.eq.$blockedId,receiver_id.eq.$blockerId)');
    } catch (e) {
      debugPrint('[BlockService] blockUser error: $e');
    }
  }

  /// Unblocks a user.
  Future<void> unblockUser({
    required String blockerId,
    required String blockedId,
  }) async {
    try {
      await _client
          .from('blocks')
          .delete()
          .eq('blocker_id', blockerId)
          .eq('blocked_id', blockedId);
    } catch (e) {
      debugPrint('[BlockService] unblockUser error: $e');
    }
  }

  /// Streams the list of user IDs that the current user has blocked or has been blocked by.
  Stream<List<String>> getBlockedUsersStream(String blockerId) {
    if (blockerId.trim().isEmpty) return Stream.value(const []);

    return _client
        .from('blocks')
        .stream(primaryKey: ['id'])
        .map((rows) {
          final Set<String> blockedIds = {};
          for (final row in rows) {
            final bId = row['blocker_id']?.toString() ?? '';
            final blId = row['blocked_id']?.toString() ?? '';
            if (bId == blockerId && blId.isNotEmpty) {
              blockedIds.add(blId);
            } else if (blId == blockerId && bId.isNotEmpty) {
              blockedIds.add(bId);
            }
          }
          return blockedIds.toList();
        })
        .handleError((_) => <String>[]);
  }

  /// Streams the list of user IDs explicitly blocked by this blocker.
  Stream<List<String>> getExplicitlyBlockedByMeStream(String blockerId) {
    if (blockerId.trim().isEmpty) return Stream.value(const []);

    return _client
        .from('blocks')
        .stream(primaryKey: ['id'])
        .eq('blocker_id', blockerId)
        .map((rows) => rows
            .map((r) => r['blocked_id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toList())
        .handleError((_) => <String>[]);
  }
}

@riverpod
BlockService blockService(BlockServiceRef ref) {
  return BlockService();
}

@riverpod
Stream<List<String>> blockedUsersStream(
  BlockedUsersStreamRef ref, {
  required String currentUserId,
}) {
  ref.keepAlive();
  final service = ref.watch(blockServiceProvider);
  return service.getBlockedUsersStream(currentUserId);
}
