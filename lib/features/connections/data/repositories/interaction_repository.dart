import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/utils/scoped_realtime_stream.dart';
import '../models/interaction_model.dart';
import '../models/message_request_model.dart';

part 'interaction_repository.g.dart';

class InteractionRepository {
  final SupabaseClient _client;
  final _matchesChangedController = StreamController<void>.broadcast();
  final _requestsChangedController = StreamController<void>.broadcast();
  final _likesChangedController = StreamController<void>.broadcast();

  InteractionRepository({SupabaseClient? client})
      : _client = client ?? SupabaseConfig.client;

  void _notifyMatchesChanged() {
    if (!_matchesChangedController.isClosed) _matchesChangedController.add(null);
  }

  /// Triggers an immediate refresh of [getMatchesStream] (e.g. after sending
  /// the first message in a newly matched conversation).
  void notifyMatchesChanged() => _notifyMatchesChanged();

  void _notifyRequestsChanged() {
    if (!_requestsChangedController.isClosed) _requestsChangedController.add(null);
  }

  void _notifyLikesChanged() {
    if (!_likesChangedController.isClosed) _likesChangedController.add(null);
  }

  /// Sends a Like. Returns true if a mutual match occurred.
  Future<bool> sendLike({
    required String currentUserId,
    required String targetUserId,
  }) async {
    if (currentUserId == targetUserId ||
        currentUserId.trim().isEmpty ||
        targetUserId.trim().isEmpty) {
      return false;
    }

    try {
      final rpcResult = await _client.rpc(
        'send_like_and_check_match',
        params: {'p_target_user_id': targetUserId},
      );
      if (rpcResult is bool) {
        _notifyLikesChanged();
        if (rpcResult) {
          _notifyMatchesChanged();
        }
        return rpcResult;
      }
    } catch (rpcErr) {
      if (!SupabaseConfig.isMissingRpcError(rpcErr)) {
        debugPrint('[InteractionRepository] sendLike RPC warning: $rpcErr');
      }
    }

    try {
      // 1. Check if either user blocked the other
      final blocked = await _client
          .from('blocks')
          .select('id')
          .or('and(blocker_id.eq.$currentUserId,blocked_id.eq.$targetUserId),and(blocker_id.eq.$targetUserId,blocked_id.eq.$currentUserId)');
      if (blocked.isNotEmpty) {
        return false;
      }
    } catch (_) {}

    try {
      // 2. Write Like
      await _client.from('likes').upsert(
        {
          'sender_id': currentUserId,
          'receiver_id': targetUserId,
          'created_at': DateTime.now().toIso8601String(),
        },
        onConflict: 'sender_id,receiver_id',
      );
      _notifyLikesChanged();

      // 3. Check for mutual like
      final mutual = await _client
          .from('likes')
          .select('id')
          .eq('sender_id', targetUserId)
          .eq('receiver_id', currentUserId)
          .maybeSingle();

      if (mutual != null) {
        final existingMatch = await _client
            .from('matches')
            .select('id')
            .or('and(user1_id.eq.$currentUserId,user2_id.eq.$targetUserId),and(user1_id.eq.$targetUserId,user2_id.eq.$currentUserId)')
            .maybeSingle();

        if (existingMatch == null) {
          final u1 = currentUserId.compareTo(targetUserId) < 0
              ? currentUserId
              : targetUserId;
          final u2 = currentUserId.compareTo(targetUserId) < 0
              ? targetUserId
              : currentUserId;

          await _client.from('matches').upsert(
            {
              'user1_id': u1,
              'user2_id': u2,
              'created_at': DateTime.now().toIso8601String(),
            },
            onConflict: 'user1_id,user2_id',
          );
          _notifyMatchesChanged();
        }
        return true;
      }
    } catch (e) {
      debugPrint('[InteractionRepository] sendLike error: $e');
      rethrow;
    }
    return false;
  }

  /// Streams mutual matches for the user with server-side Realtime filters.
  Stream<List<MatchModel>> getMatchesStream(String currentUserId) {
    if (currentUserId.trim().isEmpty) {
      return Stream.value(const []);
    }

    return scopedRealtimeListStream<MatchModel>(
      client: _client,
      channelName: 'scoped-matches-$currentUserId',
      changeListeners: [
        RealtimeFilterSpec(
          table: 'matches',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user1_id',
            value: currentUserId,
          ),
        ),
        RealtimeFilterSpec(
          table: 'matches',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user2_id',
            value: currentUserId,
          ),
        ),
      ],
      localChangeTrigger: _matchesChangedController.stream,
      fetchSnapshot: () async {
        final rows = await _client
            .from('matches')
            .select('id, user1_id, user2_id, last_message, created_at')
            .or('user1_id.eq.$currentUserId,user2_id.eq.$currentUserId')
            .order('created_at', ascending: false)
            .limit(100);
        final list = rows
            .where((r) {
              final u1 = r['user1_id']?.toString() ?? '';
              final u2 = r['user2_id']?.toString() ?? '';
              return u1 == currentUserId || u2 == currentUserId;
            })
            .map((r) => MatchModel.fromMap(
                  Map<String, dynamic>.from(r),
                  r['id']?.toString() ?? '',
                ))
            .toList();
        list.sort((a, b) {
          final aTime = a.lastMessage?.timestamp ?? a.timestamp;
          final bTime = b.lastMessage?.timestamp ?? b.timestamp;
          return bTime.compareTo(aTime);
        });
        return list;
      },
    );
  }

  /// Sends a connection request with an intro message note.
  Future<void> sendConnectionRequest({
    required String currentUserId,
    required String targetUserId,
    required String introMessage,
  }) async {
    if (currentUserId == targetUserId ||
        currentUserId.trim().isEmpty ||
        targetUserId.trim().isEmpty) {
      throw ArgumentError('Cannot send a connection request to yourself.');
    }

    final trimmedIntro = introMessage.trim();
    final sanitizedIntro = trimmedIntro.length > 500
        ? trimmedIntro.substring(0, 500)
        : trimmedIntro;
    if (sanitizedIntro.isEmpty) {
      throw ArgumentError('Intro message cannot be empty.');
    }

    try {
      final rpcRes = await _client.rpc(
        'send_connection_request_safe',
        params: {
          'p_target_user_id': targetUserId,
          'p_intro_message': sanitizedIntro,
        },
      );
      if (rpcRes is List && rpcRes.isNotEmpty && rpcRes.first is Map) {
        final first = Map<String, dynamic>.from(rpcRes.first as Map);
        final action = first['action']?.toString() ?? 'requested';
        _notifyRequestsChanged();
        if (action == 'matched') {
          _notifyMatchesChanged();
        }
        return;
      }
    } catch (rpcErr) {
      if (!SupabaseConfig.isMissingRpcError(rpcErr)) {
        if (rpcErr is PostgrestException) {
          throw Exception(rpcErr.message);
        }
        rethrow;
      }
    }

    try {
      final blocked = await _client
          .from('blocks')
          .select('id')
          .or('and(blocker_id.eq.$currentUserId,blocked_id.eq.$targetUserId),and(blocker_id.eq.$targetUserId,blocked_id.eq.$currentUserId)');
      if (blocked.isNotEmpty) {
        throw Exception('Cannot send connection request to this user.');
      }
    } catch (e) {
      if (e.toString().contains('Cannot send connection request')) rethrow;
    }

    // Prevent creating a pending request if already matched
    final existingMatch = await _client
        .from('matches')
        .select('id')
        .or('and(user1_id.eq.$currentUserId,user2_id.eq.$targetUserId),and(user1_id.eq.$targetUserId,user2_id.eq.$currentUserId)')
        .maybeSingle();
    if (existingMatch != null) {
      throw Exception('You are already connected with this user.');
    }

    // If the target user already sent us a pending request, accept it immediately
    final reversePending = await _client
        .from('connection_requests')
        .select()
        .eq('sender_id', targetUserId)
        .eq('receiver_id', currentUserId)
        .eq('status', 'pending')
        .maybeSingle();
    if (reversePending != null) {
      final reverseReq = MessageRequestModel.fromMap(
        Map<String, dynamic>.from(reversePending),
        reversePending['id']?.toString() ?? '',
      );
      await acceptConnectionRequest(reverseReq);
      return;
    }

    await _client.from('connection_requests').upsert(
      {
        'sender_id': currentUserId,
        'receiver_id': targetUserId,
        'intro_message': sanitizedIntro,
        'status': 'pending',
        'created_at': DateTime.now().toIso8601String(),
      },
      onConflict: 'sender_id,receiver_id',
    );
    _notifyRequestsChanged();
  }

  /// Streams incoming and outgoing connection requests with server-side Realtime filters.
  Stream<List<MessageRequestModel>> getConnectionRequestsStream(
    String currentUserId,
  ) {
    if (currentUserId.trim().isEmpty) {
      return Stream.value(const []);
    }

    return scopedRealtimeListStream<MessageRequestModel>(
      client: _client,
      channelName: 'scoped-requests-$currentUserId',
      changeListeners: [
        RealtimeFilterSpec(
          table: 'connection_requests',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'receiver_id',
            value: currentUserId,
          ),
        ),
        RealtimeFilterSpec(
          table: 'connection_requests',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'sender_id',
            value: currentUserId,
          ),
        ),
      ],
      localChangeTrigger: _requestsChangedController.stream,
      fetchSnapshot: () async {
        final rows = await _client
            .from('connection_requests')
            .select('id, sender_id, receiver_id, intro_message, status, created_at')
            .eq('status', 'pending')
            .or('sender_id.eq.$currentUserId,receiver_id.eq.$currentUserId')
            .order('created_at', ascending: false)
            .limit(100);
        final list = rows
            .where((r) {
              final sId = r['sender_id']?.toString() ?? '';
              final rId = r['receiver_id']?.toString() ?? '';
              final status = r['status']?.toString() ?? 'pending';
              return status == 'pending' &&
                  (sId == currentUserId || rId == currentUserId);
            })
            .map((r) => MessageRequestModel.fromMap(
                  Map<String, dynamic>.from(r),
                  r['id']?.toString() ?? '',
                ))
            .toList();
        list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        return list;
      },
    );
  }

  /// Accepts a connection request. Returns the match ID (UUID).
  Future<String> acceptConnectionRequest(MessageRequestModel request) async {
    final u1 = request.senderId.compareTo(request.receiverId) < 0
        ? request.senderId
        : request.receiverId;
    final u2 = request.senderId.compareTo(request.receiverId) < 0
        ? request.receiverId
        : request.senderId;

    final introText = request.introMessage.trim().isNotEmpty
        ? request.introMessage.trim()
        : 'Connected!';

    try {
      // 1. First, attempt atomic RPC execution if installed on backend
      if (request.id.isNotEmpty) {
        try {
          final rpcRes = await _client.rpc(
            'accept_connection_request',
            params: {'p_request_id': request.id},
          );
          if (rpcRes != null && rpcRes.toString().isNotEmpty) {
            _notifyMatchesChanged();
            _notifyRequestsChanged();
            return rpcRes.toString();
          }
        } catch (rpcErr) {
          debugPrint(
            '[InteractionRepository] RPC accept_connection_request warning: $rpcErr. Falling back to direct client operations.',
          );
        }
      }

      // 2. Fallback: Upsert Match record
      String matchId = '';
      try {
        final matchRes = await _client.from('matches').upsert({
          'user1_id': u1,
          'user2_id': u2,
          'last_message': {
            'text': introText,
            'sender_id': request.senderId,
            'created_at': DateTime.now().toIso8601String(),
            'is_read': false,
            'type': 'text',
          },
          'created_at': DateTime.now().toIso8601String(),
        }, onConflict: 'user1_id,user2_id').select('id').maybeSingle();

        matchId = matchRes?['id']?.toString() ?? '';
      } catch (upsertErr) {
        debugPrint('[InteractionRepository] matches upsert error: $upsertErr');
      }

      // If upsert didn't return an id directly, query the existing match
      if (matchId.isEmpty) {
        try {
          final existing = await _client
              .from('matches')
              .select('id')
              .eq('user1_id', u1)
              .eq('user2_id', u2)
              .maybeSingle();
          matchId = existing?['id']?.toString() ?? '';
        } catch (fetchErr) {
          debugPrint('[InteractionRepository] matches select error: $fetchErr');
        }
      }

      // 3. Add first message (best effort: avoid blocking match creation if cross-user RLS restricts sender_id)
      if (matchId.isNotEmpty) {
        try {
          await _client.from('messages').insert({
            'match_id': matchId,
            'sender_id': request.senderId,
            'text': introText,
            'type': 'text',
            'is_read': false,
            'created_at': DateTime.now().toIso8601String(),
          });
        } catch (msgErr) {
          debugPrint(
            '[InteractionRepository] initial message insert warning: $msgErr',
          );
          try {
            final myUid = _client.auth.currentUser?.id;
            if (myUid != null && myUid.isNotEmpty) {
              await _client.from('messages').insert({
                'match_id': matchId,
                'sender_id': myUid,
                'text': introText,
                'type': 'text',
                'is_read': false,
                'created_at': DateTime.now().toIso8601String(),
              });
            }
          } catch (_) {}
        }
      }

      // 4. Delete connection request cleanly
      try {
        if (request.id.isNotEmpty) {
          await _client
              .from('connection_requests')
              .delete()
              .eq('id', request.id);
        }
        await _client.from('connection_requests').delete().or(
          'and(sender_id.eq.${request.senderId},receiver_id.eq.${request.receiverId}),and(sender_id.eq.${request.receiverId},receiver_id.eq.${request.senderId})',
        );
      } catch (delErr) {
        debugPrint(
          '[InteractionRepository] delete connection request warning: $delErr',
        );
      }

      _notifyMatchesChanged();
      _notifyRequestsChanged();
      return matchId;
    } catch (e) {
      debugPrint('[InteractionRepository] acceptConnectionRequest error: $e');
      return '';
    }
  }

  /// Declines a connection request.
  Future<void> declineConnectionRequest(String requestId) async {
    await _client.from('connection_requests').delete().eq('id', requestId);
    _notifyRequestsChanged();
  }

  /// Unlikes a user.
  Future<void> unlikeUser({
    required String currentUserId,
    required String targetUserId,
  }) async {
    try {
      await _client
          .from('likes')
          .delete()
          .eq('sender_id', currentUserId)
          .eq('receiver_id', targetUserId);

      await _client
          .from('matches')
          .delete()
          .or('and(user1_id.eq.$currentUserId,user2_id.eq.$targetUserId),and(user1_id.eq.$targetUserId,user2_id.eq.$currentUserId)');
      _notifyLikesChanged();
      _notifyMatchesChanged();
    } catch (e) {
      debugPrint('[InteractionRepository] unlikeUser error: $e');
    }
  }

  /// Streams received likes for a user.
  Stream<List<InteractionModel>> getReceivedLikesStream(String userId) {
    if (userId.trim().isEmpty) return Stream.value(const []);

    return scopedRealtimeListStream<InteractionModel>(
      client: _client,
      channelName: 'scoped-received-likes-$userId',
      changeListeners: [
        RealtimeFilterSpec(
          table: 'likes',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'receiver_id',
            value: userId,
          ),
        ),
      ],
      localChangeTrigger: _likesChangedController.stream,
      fetchSnapshot: () async {
        final rows = await _client
            .from('likes')
            .select('id, sender_id, receiver_id, created_at')
            .eq('receiver_id', userId)
            .order('created_at', ascending: false)
            .limit(500);
        return rows
            .map((r) => InteractionModel.fromMap(
                  Map<String, dynamic>.from(r),
                  r['id']?.toString() ?? '',
                ))
            .toList();
      },
    );
  }

  /// Streams sent likes by a user.
  Stream<List<InteractionModel>> getSentLikesStream(String userId) {
    if (userId.trim().isEmpty) return Stream.value(const []);

    return scopedRealtimeListStream<InteractionModel>(
      client: _client,
      channelName: 'scoped-sent-likes-$userId',
      changeListeners: [
        RealtimeFilterSpec(
          table: 'likes',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'sender_id',
            value: userId,
          ),
        ),
      ],
      localChangeTrigger: _likesChangedController.stream,
      fetchSnapshot: () async {
        final rows = await _client
            .from('likes')
            .select('id, sender_id, receiver_id, created_at')
            .eq('sender_id', userId)
            .order('created_at', ascending: false)
            .limit(500);
        return rows
            .map((r) => InteractionModel.fromMap(
                  Map<String, dynamic>.from(r),
                  r['id']?.toString() ?? '',
                ))
            .toList();
      },
    );
  }

  /// Streams the total number of matches for any user.
  Stream<int> userConnectsCountStream(String userId) {
    if (userId.trim().isEmpty) return Stream.value(0);
    return getMatchesStream(userId).map((matches) => matches.length);
  }

  /// Deletes all user likes, requests, and matches.
  Future<void> removeAllUserLikesAndLiked(String userId) async {
    try {
      await _client.from('likes').delete().or('sender_id.eq.$userId,receiver_id.eq.$userId');
      await _client.from('connection_requests').delete().or('sender_id.eq.$userId,receiver_id.eq.$userId');
      await _client.from('matches').delete().or('user1_id.eq.$userId,user2_id.eq.$userId');
      _notifyLikesChanged();
      _notifyRequestsChanged();
      _notifyMatchesChanged();
    } catch (_) {}
  }
}

@riverpod
InteractionRepository interactionRepository(InteractionRepositoryRef ref) {
  return InteractionRepository();
}

@riverpod
Stream<List<MatchModel>> matchesStream(
  MatchesStreamRef ref, {
  required String currentUserId,
}) {
  ref.keepAlive();
  final repo = ref.watch(interactionRepositoryProvider);
  return repo.getMatchesStream(currentUserId);
}

@riverpod
Stream<List<MessageRequestModel>> connectionRequestsStream(
  ConnectionRequestsStreamRef ref, {
  required String currentUserId,
}) {
  ref.keepAlive();
  final repo = ref.watch(interactionRepositoryProvider);
  return repo.getConnectionRequestsStream(currentUserId);
}

@riverpod
Stream<List<InteractionModel>> receivedLikesStream(
  ReceivedLikesStreamRef ref, {
  required String currentUserId,
}) {
  ref.keepAlive();
  final repo = ref.watch(interactionRepositoryProvider);
  return repo.getReceivedLikesStream(currentUserId);
}

@riverpod
Stream<List<InteractionModel>> sentLikesStream(
  SentLikesStreamRef ref, {
  required String currentUserId,
}) {
  final repo = ref.watch(interactionRepositoryProvider);
  return repo.getSentLikesStream(currentUserId);
}

@riverpod
Stream<int> userConnectsCount(
  UserConnectsCountRef ref, {
  required String userId,
}) {
  final repo = ref.watch(interactionRepositoryProvider);
  return repo.userConnectsCountStream(userId);
}
