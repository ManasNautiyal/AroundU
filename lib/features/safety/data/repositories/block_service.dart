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
      await _client.from('blocks').upsert(
        {
          'blocker_id': blockerId,
          'blocked_id': blockedId,
          'created_at': DateTime.now().toIso8601String(),
        },
        onConflict: 'blocker_id,blocked_id',
      );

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

  List<String> _extractMutualBlockedIds(
    List<dynamic> rows,
    String blockerId,
  ) {
    final Set<String> blockedIds = {};
    for (final row in rows) {
      if (row is! Map) continue;
      final bId = row['blocker_id']?.toString() ?? '';
      final blId = row['blocked_id']?.toString() ?? '';
      if (bId == blockerId && blId.isNotEmpty) {
        blockedIds.add(blId);
      } else if (blId == blockerId && bId.isNotEmpty) {
        blockedIds.add(bId);
      }
    }
    return blockedIds.toList();
  }

  /// Streams the list of user IDs that the current user has blocked or has been blocked by.
  Stream<List<String>> getBlockedUsersStream(String blockerId) async* {
    if (blockerId.trim().isEmpty) {
      yield const [];
      return;
    }

    // Emit initial REST snapshot immediately so discovery doesn't block on WebSocket handshake
    try {
      final rows = await _client
          .from('blocks')
          .select('blocker_id, blocked_id')
          .or('blocker_id.eq.$blockerId,blocked_id.eq.$blockerId');
      yield _extractMutualBlockedIds(rows, blockerId);
    } catch (_) {
      yield const [];
    }

    try {
      await for (final rows
          in _client.from('blocks').stream(primaryKey: ['id'])) {
        yield _extractMutualBlockedIds(rows, blockerId);
      }
    } catch (_) {}
  }

  /// Streams the list of user IDs explicitly blocked by this blocker.
  Stream<List<String>> getExplicitlyBlockedByMeStream(String blockerId) async* {
    if (blockerId.trim().isEmpty) {
      yield const [];
      return;
    }

    try {
      final rows = await _client
          .from('blocks')
          .select('blocked_id')
          .eq('blocker_id', blockerId);
      yield rows
          .map((r) => r['blocked_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toList();
    } catch (_) {
      yield const [];
    }

    try {
      await for (final rows in _client
          .from('blocks')
          .stream(primaryKey: ['id'])
          .eq('blocker_id', blockerId)) {
        yield rows
            .map((r) => r['blocked_id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toList();
      }
    } catch (_) {}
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
