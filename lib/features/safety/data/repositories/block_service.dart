import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/utils/scoped_realtime_stream.dart';

part 'block_service.g.dart';

class BlockService {
  final SupabaseClient _client;
  final _blocksChangedController = StreamController<void>.broadcast();

  BlockService({SupabaseClient? client})
      : _client = client ?? SupabaseConfig.client;

  void _notifyBlocksChanged() {
    if (!_blocksChangedController.isClosed) {
      _blocksChangedController.add(null);
    }
  }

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
      _notifyBlocksChanged();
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
      _notifyBlocksChanged();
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
  Stream<List<String>> getBlockedUsersStream(String blockerId) {
    if (blockerId.trim().isEmpty) {
      return Stream.value(const []);
    }

    return scopedRealtimeListStream<String>(
      client: _client,
      channelName: 'scoped-blocks-$blockerId',
      changeListeners: [
        RealtimeFilterSpec(
          table: 'blocks',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'blocker_id',
            value: blockerId,
          ),
        ),
        RealtimeFilterSpec(
          table: 'blocks',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'blocked_id',
            value: blockerId,
          ),
        ),
      ],
      localChangeTrigger: _blocksChangedController.stream,
      fetchSnapshot: () async {
        final rows = await _client
            .from('blocks')
            .select('blocker_id, blocked_id')
            .or('blocker_id.eq.$blockerId,blocked_id.eq.$blockerId')
            .limit(500);
        return _extractMutualBlockedIds(rows, blockerId);
      },
    );
  }

  /// Streams the list of user IDs explicitly blocked by this blocker.
  Stream<List<String>> getExplicitlyBlockedByMeStream(String blockerId) {
    if (blockerId.trim().isEmpty) {
      return Stream.value(const []);
    }

    return scopedRealtimeListStream<String>(
      client: _client,
      channelName: 'scoped-blocked-by-$blockerId',
      changeListeners: [
        RealtimeFilterSpec(
          table: 'blocks',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'blocker_id',
            value: blockerId,
          ),
        ),
      ],
      localChangeTrigger: _blocksChangedController.stream,
      fetchSnapshot: () async {
        final rows = await _client
            .from('blocks')
            .select('blocked_id')
            .eq('blocker_id', blockerId)
            .limit(500);
        return rows
            .map((r) => r['blocked_id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toList();
      },
    );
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
