import 'dart:async';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/utils/scoped_realtime_stream.dart';

part 'block_service.g.dart';

class BlockService {
  final SupabaseClient _client;
  final StorageService _storageService;
  final _blocksChangedController = StreamController<void>.broadcast();

  BlockService({
    SupabaseClient? client,
    StorageService? storageService,
  })  : _client = client ?? SupabaseConfig.client,
        _storageService = storageService ?? StorageService(client: client);

  void _notifyBlocksChanged() {
    if (!_blocksChangedController.isClosed) {
      _blocksChangedController.add(null);
    }
  }

  /// Blocks a user and cleans up matches, connection requests, and bidirectional likes atomically.
  Future<void> blockUser({
    required String blockerId,
    required String blockedId,
  }) async {
    try {
      final safeBlockerId = sanitizePostgrestId(blockerId, label: 'blockerId');
      final safeBlockedId = sanitizePostgrestId(blockedId, label: 'blockedId');
      if (safeBlockerId == safeBlockedId) return;

      // Best-effort purge of R2 media inside any active match before cascade delete.
      await _storageService.deleteMatchR2MediaBetweenUsers(
        safeBlockerId,
        safeBlockedId,
      );

      try {
        await _client.rpc(
          'block_user_safe',
          params: {'p_blocked_id': safeBlockedId},
        );
        _notifyBlocksChanged();
        return;
      } catch (rpcErr) {
        if (!SupabaseConfig.isMissingRpcError(rpcErr)) {
          appLog('[BlockService] block_user_safe RPC warning: $rpcErr');
          return;
        }
      }

      await _client.from('blocks').upsert(
        {
          'blocker_id': safeBlockerId,
          'blocked_id': safeBlockedId,
          'created_at': nowUtcIsoString(),
        },
        onConflict: 'blocker_id,blocked_id',
      );

      await _client
          .from('matches')
          .delete()
          .or('and(user1_id.eq.$safeBlockerId,user2_id.eq.$safeBlockedId),and(user1_id.eq.$safeBlockedId,user2_id.eq.$safeBlockerId)');

      await _client
          .from('connection_requests')
          .delete()
          .or('and(sender_id.eq.$safeBlockerId,receiver_id.eq.$safeBlockedId),and(sender_id.eq.$safeBlockedId,receiver_id.eq.$safeBlockerId)');

      await _client
          .from('likes')
          .delete()
          .or('and(sender_id.eq.$safeBlockerId,receiver_id.eq.$safeBlockedId),and(sender_id.eq.$safeBlockedId,receiver_id.eq.$safeBlockerId)');
      _notifyBlocksChanged();
    } catch (e) {
      appLog('[BlockService] blockUser error: $e');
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
      appLog('[BlockService] unblockUser error: $e');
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
    final safeBlockerId = sanitizePostgrestId(blockerId, label: 'blockerId');

    return scopedRealtimeListStream<String>(
      client: _client,
      channelName: 'scoped-blocks-$safeBlockerId',
      changeListeners: [
        RealtimeFilterSpec(
          table: 'blocks',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'blocker_id',
            value: safeBlockerId,
          ),
        ),
        RealtimeFilterSpec(
          table: 'blocks',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'blocked_id',
            value: safeBlockerId,
          ),
        ),
      ],
      localChangeTrigger: _blocksChangedController.stream,
      fetchSnapshot: () async {
        final rows = await _client
            .from('blocks')
            .select('blocker_id, blocked_id')
            .or('blocker_id.eq.$safeBlockerId,blocked_id.eq.$safeBlockerId')
            .limit(500);
        return _extractMutualBlockedIds(rows, safeBlockerId);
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
  return BlockService(
    storageService: ref.watch(storageServiceProvider),
  );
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
