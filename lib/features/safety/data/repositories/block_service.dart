import 'dart:async';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/utils/scoped_realtime_stream.dart';

part 'block_service.g.dart';

class BlockService {
  final SupabaseClient _client;
  final _blocksChangedController = StreamController<void>.broadcast();

  BlockService({
    SupabaseClient? client,
  }) : _client = client ?? SupabaseConfig.client;

  Stream<void> get onBlocksChanged => _blocksChangedController.stream;

  void _notifyBlocksChanged() {
    if (!_blocksChangedController.isClosed) {
      _blocksChangedController.add(null);
    }
  }

  void dispose() {
    if (!_blocksChangedController.isClosed) {
      _blocksChangedController.close();
    }
  }

  /// Blocks a user while preserving existing matches, messages, likes, and connection requests
  /// so unblocking restores the previous relationship state.
  Future<void> blockUser({
    required String blockerId,
    required String blockedId,
  }) async {
    try {
      final safeBlockerId = sanitizePostgrestId(blockerId, label: 'blockerId');
      final safeBlockedId = sanitizePostgrestId(blockedId, label: 'blockedId');
      if (safeBlockerId == safeBlockedId) return;

      try {
        await _client.rpc(
          'block_user_safe',
          params: {'p_blocked_id': safeBlockedId},
        );
        _notifyBlocksChanged();
        return;
      } catch (rpcErr) {
        if (!SupabaseConfig.isMissingRpcError(rpcErr)) {
          appLog('[BlockService] block_user_safe RPC error: $rpcErr');
          rethrow;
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
      _notifyBlocksChanged();
    } catch (e) {
      appLog('[BlockService] blockUser error: $e');
      rethrow;
    }
  }

  /// Unblocks a user.
  Future<void> unblockUser({
    required String blockerId,
    required String blockedId,
  }) async {
    try {
      final safeBlockerId = sanitizePostgrestId(blockerId, label: 'blockerId');
      final safeBlockedId = sanitizePostgrestId(blockedId, label: 'blockedId');
      if (safeBlockerId == safeBlockedId) return;

      await _client
          .from('blocks')
          .delete()
          .eq('blocker_id', safeBlockerId)
          .eq('blocked_id', safeBlockedId);
      _notifyBlocksChanged();
    } catch (e) {
      appLog('[BlockService] unblockUser error: $e');
      rethrow;
    }
  }

  Stream<List<String>> _streamBlockedBy(
    String blockerId, {
    required String channelPrefix,
  }) {
    if (blockerId.trim().isEmpty) {
      return Stream.value(const []);
    }
    final safeBlockerId = sanitizePostgrestId(blockerId, label: 'blockerId');

    return scopedRealtimeListStream<String>(
      client: _client,
      channelName: '$channelPrefix-$safeBlockerId',
      changeListeners: [
        RealtimeFilterSpec(
          table: 'blocks',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'blocker_id',
            value: safeBlockerId,
          ),
        ),
      ],
      localChangeTrigger: _blocksChangedController.stream,
      fetchSnapshot: () async {
        final rows = await _client
            .from('blocks')
            .select('blocked_id')
            .eq('blocker_id', safeBlockerId)
            .limit(500);
        return rows
            .map((r) => r['blocked_id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toList();
      },
    );
  }

  /// Streams the list of user IDs blocked by the current user (`blocker_id = blockerId`).
  ///
  /// Does not subscribe to `blocked_id` because RLS prevents exposing who blocked whom.
  Stream<List<String>> getBlockedUsersStream(String blockerId) =>
      _streamBlockedBy(blockerId, channelPrefix: 'scoped-blocks');

  /// Streams the list of user IDs explicitly blocked by this blocker.
  Stream<List<String>> getExplicitlyBlockedByMeStream(String blockerId) =>
      _streamBlockedBy(blockerId, channelPrefix: 'scoped-blocked-by');
}

@riverpod
BlockService blockService(BlockServiceRef ref) {
  final service = BlockService();
  ref.onDispose(service.dispose);
  return service;
}

@riverpod
Stream<List<String>> blockedUsersStream(
  BlockedUsersStreamRef ref, {
  required String currentUserId,
}) {
  ref.keepAlive();
  try {
    final service = ref.watch(blockServiceProvider);
    return service.getBlockedUsersStream(currentUserId);
  } catch (_) {
    return Stream.value(const <String>[]);
  }
}


