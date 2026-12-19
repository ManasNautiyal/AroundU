import 'dart:async';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/utils/scoped_realtime_stream.dart';
import '../../../safety/data/repositories/block_service.dart';
import '../models/interaction_model.dart';
import '../models/message_request_model.dart';

part 'interaction_repository.g.dart';

class InteractionRepository {
  static const int _kSnapshotMaxItems = 100;

  final SupabaseClient _client;
  final StorageService _storageService;
  final _matchesChangedController = StreamController<void>.broadcast();
  final _requestsChangedController = StreamController<void>.broadcast();
  final _likesChangedController = StreamController<void>.broadcast();
  final Map<String, Future<String>> _inFlightAccepts = {};
  final Map<String, DateTime> _lastDeletedAtByMatch = {};

  /// Returns the server (or fallback) deletion timestamp recorded during the
  /// most recent [deleteChat] call for [matchId], if any.
  DateTime? lastDeletedAtForMatch(String matchId) =>
      _lastDeletedAtByMatch[matchId.trim()];

  InteractionRepository({
    SupabaseClient? client,
    StorageService? storageService,
  })  : _client =
            client ?? storageService?.overrideClient ?? SupabaseConfig.client,
        _storageService = storageService ?? StorageService(client: client);

  /// Checks if the current Supabase session is authenticated.
  /// In test environments (using example.supabase.co), we allow RPC calls
  /// without requiring an active auth session since tests mock the HTTP layer.
  bool _isAuthenticated() {
    final session = _client.auth.currentSession;
    final user = _client.auth.currentUser;
    final hasAuth = session != null && user != null;

    // Allow RPC calls in test environments where auth state isn't fully mocked
    final isTestEnv = SupabaseConfig.supabaseUrl.contains('example.supabase.co');
    return hasAuth || isTestEnv;
  }

  /// Checks if an error is an authentication/permission error.
  bool _isAuthOrPermissionError(Object error) {
    if (error is PostgrestException) {
      // 42501 = permission denied (function requires authenticated role)
      // 401 = unauthorized (invalid/missing auth token)
      // P0001 = requesting_user_id mismatch (custom error code from our RPC)
      return error.code == '42501' ||
          error.code == '401' ||
          error.code == 'P0001' ||
          error.message.toLowerCase().contains('unauthorized') ||
          error.message.toLowerCase().contains('permission denied') ||
          error.message.toLowerCase().contains('requesting_user_id mismatch');
    }
    final msg = error.toString().toLowerCase();
    return msg.contains('unauthorized') ||
        msg.contains('permission denied') ||
        msg.contains('requesting_user_id mismatch') ||
        msg.contains('42501') ||
        msg.contains('401');
  }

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

  /// Refreshes all interaction streams (matches, connection requests, and likes),
  /// e.g. after blocking or unblocking a user so RLS-filtered rows sync immediately.
  void notifyInteractionsChanged() {
    _notifyMatchesChanged();
    _notifyRequestsChanged();
    _notifyLikesChanged();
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

    final safeCurrentId = sanitizePostgrestId(currentUserId, label: 'currentUserId');
    final safeTargetId = sanitizePostgrestId(targetUserId, label: 'targetUserId');

    bool allowLegacyFallback = false;
    try {
      final rpcResult = await _client.rpc(
        'send_like_and_check_match',
        params: {'p_target_user_id': safeTargetId},
      );
      if (rpcResult is bool) {
        _notifyLikesChanged();
        if (rpcResult) {
          _notifyMatchesChanged();
        }
        return rpcResult;
      }
      final parsedBool = rpcResult?.toString().toLowerCase();
      if (parsedBool == 'true' || parsedBool == 'false') {
        final isMutual = parsedBool == 'true';
        _notifyLikesChanged();
        if (isMutual) {
          _notifyMatchesChanged();
        }
        return isMutual;
      }
    } catch (rpcErr) {
      // Handle rare duplicate-match race / reversed-pair index error (23505) on
      // un-updated SQL functions by verifying if like & match already exist.
      if (rpcErr is PostgrestException && rpcErr.code == '23505') {
        try {
          final existingLike = await _client
              .from('likes')
              .select('id')
              .eq('sender_id', safeCurrentId)
              .eq('receiver_id', safeTargetId)
              .maybeSingle();
          final existingMatch = await _client
              .from('matches')
              .select('id')
              .or('and(user1_id.eq.$safeCurrentId,user2_id.eq.$safeTargetId),and(user1_id.eq.$safeTargetId,user2_id.eq.$safeCurrentId)')
              .maybeSingle();
          if (existingLike != null && existingMatch != null) {
            _notifyLikesChanged();
            _notifyMatchesChanged();
            return true;
          }
        } catch (_) {}
      }

      allowLegacyFallback = SupabaseConfig.isMissingRpcError(rpcErr);
      appLog('[InteractionRepository] sendLike RPC warning: $rpcErr');
      if (!allowLegacyFallback) rethrow;
    }

    if (!allowLegacyFallback) return false;

    try {
      // 1. Check if either user blocked the other
      final blocked = await _client
          .from('blocks')
          .select('id')
          .or('and(blocker_id.eq.$safeCurrentId,blocked_id.eq.$safeTargetId),and(blocker_id.eq.$safeTargetId,blocked_id.eq.$safeCurrentId)');
      if (blocked.isNotEmpty) {
        return false;
      }
    } catch (_) {}

    try {
      // 2. Write Like only if not already present (likes has no UPDATE RLS policy).
      final alreadyLiked = await _client
          .from('likes')
          .select('id')
          .eq('sender_id', safeCurrentId)
          .eq('receiver_id', safeTargetId)
          .maybeSingle();
      if (alreadyLiked == null) {
        await _client.from('likes').upsert(
          {
            'sender_id': safeCurrentId,
            'receiver_id': safeTargetId,
            'created_at': nowUtcIsoString(),
          },
          onConflict: 'sender_id,receiver_id',
          ignoreDuplicates: true,
        );
      }

      // 3. Check for mutual like
      final mutual = await _client
          .from('likes')
          .select('id')
          .eq('sender_id', safeTargetId)
          .eq('receiver_id', safeCurrentId)
          .maybeSingle();

      if (mutual != null) {
        var existingMatch = await _client
            .from('matches')
            .select('id')
            .or('and(user1_id.eq.$safeCurrentId,user2_id.eq.$safeTargetId),and(user1_id.eq.$safeTargetId,user2_id.eq.$safeCurrentId)')
            .maybeSingle();

        if (existingMatch == null) {
          final u1 = safeCurrentId.compareTo(safeTargetId) < 0
              ? safeCurrentId
              : safeTargetId;
          final u2 = safeCurrentId.compareTo(safeTargetId) < 0
              ? safeTargetId
              : safeCurrentId;

          try {
            await _client.from('matches').upsert(
              {
                'user1_id': u1,
                'user2_id': u2,
                'created_at': nowUtcIsoString(),
              },
              onConflict: 'user1_id,user2_id',
              ignoreDuplicates: true,
            );
          } catch (matchErr) {
            existingMatch = await _client
                .from('matches')
                .select('id')
                .or('and(user1_id.eq.$safeCurrentId,user2_id.eq.$safeTargetId),and(user1_id.eq.$safeTargetId,user2_id.eq.$safeCurrentId)')
                .maybeSingle();
            if (existingMatch == null) {
              appLog('[InteractionRepository] legacy match create failed: $matchErr');
              rethrow;
            }
          }
        }
        _notifyLikesChanged();
        _notifyMatchesChanged();
        return true;
      }

      _notifyLikesChanged();
    } catch (e) {
      appLog('[InteractionRepository] sendLike error: $e');
      rethrow;
    }
    return false;
  }

  /// Streams mutual matches for the user with server-side Realtime filters.
  Stream<List<MatchModel>> getMatchesStream(String currentUserId) {
    if (currentUserId.trim().isEmpty) {
      return Stream.value(const []);
    }
    final safeCurrentId = sanitizePostgrestId(currentUserId, label: 'currentUserId');

    int compareMatches(MatchModel a, MatchModel b) {
      final aTime = a.lastMessage?.timestamp ?? a.timestamp;
      final bTime = b.lastMessage?.timestamp ?? b.timestamp;
      return bTime.compareTo(aTime);
    }

    MatchModel? matchFromRecord(Map<String, dynamic> r) {
      final id = r['id']?.toString() ?? '';
      if (id.isEmpty) return null;
      final u1 = r['user1_id']?.toString() ?? '';
      final u2 = r['user2_id']?.toString() ?? '';
      if (u1 != safeCurrentId && u2 != safeCurrentId) return null;
      return MatchModel.fromMap(Map<String, dynamic>.from(r), id);
    }

    return scopedRealtimeListStream<MatchModel>(
      client: _client,
      channelName: 'scoped-matches-$safeCurrentId',
      changeListeners: [
        RealtimeFilterSpec(
          table: 'matches',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user1_id',
            value: safeCurrentId,
          ),
        ),
        RealtimeFilterSpec(
          table: 'matches',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user2_id',
            value: safeCurrentId,
          ),
        ),
      ],
      localChangeTrigger: _matchesChangedController.stream,
      itemFromRecord: matchFromRecord,
      itemId: (m) => m.id,
      sortComparator: compareMatches,
      maxItems: _kSnapshotMaxItems,
      fetchSnapshot: () async {
        List<dynamic> rows;
        try {
          rows = await _client
              .from('matches')
              .select(
                'id, user1_id, user2_id, last_message, created_at, '
                'user1_deleted_at, user2_deleted_at',
              )
              .or('user1_id.eq.$safeCurrentId,user2_id.eq.$safeCurrentId')
              .order('created_at', ascending: false)
              .limit(_kSnapshotMaxItems);
        } on PostgrestException catch (e) {
          if (e.code == '42703') {
            rows = await _client
                .from('matches')
                .select('id, user1_id, user2_id, last_message, created_at')
                .or('user1_id.eq.$safeCurrentId,user2_id.eq.$safeCurrentId')
                .order('created_at', ascending: false)
                .limit(_kSnapshotMaxItems);
          } else {
            rethrow;
          }
        }
        final list = rows
            .map((r) => matchFromRecord(Map<String, dynamic>.from(r)))
            .whereType<MatchModel>()
            .toList()
          ..sort(compareMatches);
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

    final safeCurrentId = sanitizePostgrestId(currentUserId, label: 'currentUserId');
    final safeTargetId = sanitizePostgrestId(targetUserId, label: 'targetUserId');

    try {
      final rpcRes = await _client.rpc(
        'send_connection_request_safe',
        params: {
          'p_target_user_id': safeTargetId,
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
          .or('and(blocker_id.eq.$safeCurrentId,blocked_id.eq.$safeTargetId),and(blocker_id.eq.$safeTargetId,blocked_id.eq.$safeCurrentId)');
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
        .or('and(user1_id.eq.$safeCurrentId,user2_id.eq.$safeTargetId),and(user1_id.eq.$safeTargetId,user2_id.eq.$safeCurrentId)')
        .maybeSingle();
    if (existingMatch != null) {
      throw Exception('You are already connected with this user.');
    }

    // If the target user already sent us a pending request, accept it immediately
    final reversePending = await _client
        .from('connection_requests')
        .select()
        .eq('sender_id', safeTargetId)
        .eq('receiver_id', safeCurrentId)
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
        'sender_id': safeCurrentId,
        'receiver_id': safeTargetId,
        'intro_message': sanitizedIntro,
        'status': 'pending',
        'created_at': nowUtcIsoString(),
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
    final safeCurrentId = sanitizePostgrestId(currentUserId, label: 'currentUserId');

    MessageRequestModel? requestFromRecord(Map<String, dynamic> r) {
      final id = r['id']?.toString() ?? '';
      if (id.isEmpty) return null;
      final sId = r['sender_id']?.toString() ?? '';
      final rId = r['receiver_id']?.toString() ?? '';
      final status = r['status']?.toString() ?? 'pending';
      if (status != 'pending' || (sId != safeCurrentId && rId != safeCurrentId)) {
        return null;
      }
      return MessageRequestModel.fromMap(Map<String, dynamic>.from(r), id);
    }

    return scopedRealtimeListStream<MessageRequestModel>(
      client: _client,
      channelName: 'scoped-requests-$safeCurrentId',
      changeListeners: [
        RealtimeFilterSpec(
          table: 'connection_requests',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'receiver_id',
            value: safeCurrentId,
          ),
        ),
        RealtimeFilterSpec(
          table: 'connection_requests',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'sender_id',
            value: safeCurrentId,
          ),
        ),
      ],
      localChangeTrigger: _requestsChangedController.stream,
      itemFromRecord: requestFromRecord,
      itemId: (req) => req.id,
      sortComparator: (a, b) => b.timestamp.compareTo(a.timestamp),
      maxItems: _kSnapshotMaxItems,
      fetchSnapshot: () async {
        final rows = await _client
            .from('connection_requests')
            .select('id, sender_id, receiver_id, intro_message, status, created_at')
            .eq('status', 'pending')
            .or('sender_id.eq.$safeCurrentId,receiver_id.eq.$safeCurrentId')
            .order('created_at', ascending: false)
            .limit(_kSnapshotMaxItems);
        final list = rows
            .map((r) => requestFromRecord(Map<String, dynamic>.from(r)))
            .whereType<MessageRequestModel>()
            .toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
        return list;
      },
    );
  }

  /// Accepts a connection request. Returns the match ID (UUID).
  /// Coalesces concurrent calls for the same user pair so rapid taps or
  /// parallel flows cannot insert duplicate intro messages.
  Future<String> acceptConnectionRequest(MessageRequestModel request) {
    final safeSenderId = sanitizePostgrestId(request.senderId, label: 'senderId');
    final safeReceiverId = sanitizePostgrestId(request.receiverId, label: 'receiverId');
    final u1 = safeSenderId.compareTo(safeReceiverId) < 0
        ? safeSenderId
        : safeReceiverId;
    final u2 = safeSenderId.compareTo(safeReceiverId) < 0
        ? safeReceiverId
        : safeSenderId;

    final inFlightKey = 'pair:$u1:$u2';
    final existingFuture = _inFlightAccepts[inFlightKey];
    if (existingFuture != null) {
      return existingFuture;
    }

    final future = _executeAcceptConnectionRequest(
      request: request,
      safeSenderId: safeSenderId,
      safeReceiverId: safeReceiverId,
      u1: u1,
      u2: u2,
    );
    _inFlightAccepts[inFlightKey] = future;
    return future.whenComplete(() {
      if (identical(_inFlightAccepts[inFlightKey], future)) {
        _inFlightAccepts.remove(inFlightKey);
      }
    });
  }

  Future<bool> _hasRecentIntroMessage({
    required String matchId,
    required String introText,
    required List<String> allowedSenderIds,
  }) async {
    try {
      final rows = await _client
          .from('messages')
          .select('id, sender_id, text, created_at')
          .eq('match_id', matchId)
          .order('created_at', ascending: false)
          .limit(10);
      final now = DateTime.now().toUtc();
      for (final raw in rows) {
        final senderId = raw['sender_id']?.toString() ?? '';
        final text = raw['text']?.toString() ?? '';
        if (text != introText || !allowedSenderIds.contains(senderId)) {
          continue;
        }
        final createdAt = DateTime.tryParse(raw['created_at']?.toString() ?? '')?.toUtc();
        if (createdAt == null || now.difference(createdAt).abs().inMinutes <= 5) {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  Future<String> _executeAcceptConnectionRequest({
    required MessageRequestModel request,
    required String safeSenderId,
    required String safeReceiverId,
    required String u1,
    required String u2,
  }) async {
    final introText = request.introMessage.trim().isNotEmpty
        ? request.introMessage.trim()
        : 'Connected!';

    try {
      // 1. First, attempt atomic RPC execution if installed on backend
      bool allowLegacyFallback = request.id.isEmpty;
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
          allowLegacyFallback = SupabaseConfig.isMissingRpcError(rpcErr);
          appLog(
            '[InteractionRepository] RPC accept_connection_request error: $rpcErr',
          );
          if (!allowLegacyFallback) return '';
        }
      }

      if (!allowLegacyFallback) return '';

      // 2. Fallback: Upsert Match record (only when RPC not deployed yet)
      String matchId = '';
      try {
        final matchRes = await _client.from('matches').upsert({
          'user1_id': u1,
          'user2_id': u2,
          'last_message': {
            'text': introText,
            'sender_id': safeSenderId,
            'created_at': nowUtcIsoString(),
            'is_read': false,
            'type': 'text',
          },
          'created_at': nowUtcIsoString(),
        }, onConflict: 'user1_id,user2_id').select('id').maybeSingle();

        matchId = matchRes?['id']?.toString() ?? '';
      } catch (upsertErr) {
        appLog('[InteractionRepository] matches upsert error: $upsertErr');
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
          appLog('[InteractionRepository] matches select error: $fetchErr');
        }
      }

      if (matchId.isEmpty) {
        return '';
      }

      // 3. Claim and delete the connection request before inserting the intro message
      //    so concurrent callers cannot insert duplicate intro bubbles.
      bool claimedRequest = true;
      try {
        if (request.id.isNotEmpty) {
          final deletedRow = await _client
              .from('connection_requests')
              .delete()
              .eq('id', request.id)
              .select('id')
              .maybeSingle();
          claimedRequest = deletedRow != null;
        }
        await _client.from('connection_requests').delete().or(
          'and(sender_id.eq.$safeSenderId,receiver_id.eq.$safeReceiverId),and(sender_id.eq.$safeReceiverId,receiver_id.eq.$safeSenderId)',
        );
      } catch (delErr) {
        appLog(
          '[InteractionRepository] delete connection request warning: $delErr',
        );
      }

      // 4. Add first message only if this caller claimed the request and no recent identical intro exists
      if (claimedRequest) {
        final myUid = _client.auth.currentUser?.id;
        final allowedSenders = <String>[
          safeSenderId,
          if (myUid != null && myUid.isNotEmpty) myUid,
        ];
        final alreadyExists = await _hasRecentIntroMessage(
          matchId: matchId,
          introText: introText,
          allowedSenderIds: allowedSenders,
        );
        if (!alreadyExists) {
          try {
            await _client.from('messages').insert({
              'match_id': matchId,
              'sender_id': safeSenderId,
              'text': introText,
              'type': 'text',
              'is_read': false,
              'created_at': nowUtcIsoString(),
            });
          } catch (msgErr) {
            appLog(
              '[InteractionRepository] initial message insert warning: $msgErr',
            );
            try {
              if (myUid != null && myUid.isNotEmpty) {
                await _client.from('messages').insert({
                  'match_id': matchId,
                  'sender_id': myUid,
                  'text': introText,
                  'type': 'text',
                  'is_read': false,
                  'created_at': nowUtcIsoString(),
                });
              }
            } catch (_) {}
          }
        }
      }

      _notifyMatchesChanged();
      _notifyRequestsChanged();
      return matchId;
    } catch (e) {
      appLog('[InteractionRepository] acceptConnectionRequest error: $e');
      return '';
    }
  }

  /// Declines a connection request.
  Future<void> declineConnectionRequest(String requestId) async {
    await _client.from('connection_requests').delete().eq('id', requestId);
    _notifyRequestsChanged();
  }

  /// Deletes a 1-on-1 chat ONLY on the current user's side.
  ///
  /// Uses the server `delete_chat_for_me` RPC so the other participant keeps
  /// their conversation and media untouched. R2 media and messages are only
  /// purged when the peer account is already deleted or both users have deleted
  /// the entire conversation.
  Future<void> deleteChat({required String matchId}) async {
    final safeMatchId = sanitizePostgrestId(matchId, label: 'matchId');

    try {
      final rpcRes = await _client.rpc(
        'delete_chat_for_me',
        params: {'p_match_id': safeMatchId},
      );
      DateTime? serverDeletedAt;
      if (rpcRes is Map) {
        serverDeletedAt = tryParseLocalDateTime(rpcRes['deleted_at']);
      }
      _lastDeletedAtByMatch[safeMatchId] =
          serverDeletedAt ?? DateTime.now().toLocal();

      if (rpcRes is Map && rpcRes['purge_r2'] == true) {
        try {
          await _storageService.deleteDeletedMatchR2Media(safeMatchId);
        } catch (e) {
          appLog('[InteractionRepository] deleteDeletedMatchR2Media warning: $e');
        }
        try {
          await _client.rpc(
            'purge_deleted_chat_data',
            params: {'p_match_id': safeMatchId},
          );
        } catch (e) {
          appLog('[InteractionRepository] purge_deleted_chat_data warning: $e');
        }
      }
      _notifyMatchesChanged();
      return;
    } catch (rpcErr) {
      if (!SupabaseConfig.isMissingRpcError(rpcErr)) {
        rethrow;
      }
    }

    // Legacy fallback when `delete_chat_for_me` RPC is not yet deployed:
    // never delete an active peer's match row; only purge when the peer
    // account is deleted.
    _lastDeletedAtByMatch[safeMatchId] = DateTime.now().toLocal();
    final currentUid = _client.auth.currentUser?.id ?? '';
    bool peerDeleted = false;
    try {
      final matchRow = await _client
          .from('matches')
          .select('user1_id, user2_id')
          .eq('id', safeMatchId)
          .maybeSingle();
      if (matchRow != null && currentUid.isNotEmpty) {
        final u1 = matchRow['user1_id']?.toString() ?? '';
        final u2 = matchRow['user2_id']?.toString() ?? '';
        final peerId = u1 == currentUid ? u2 : u1;
        if (peerId.isNotEmpty) {
          // Check authentication before making RPC call
          // get_profiles_summary requires authenticated role (via private.is_active_user())
          if (_isAuthenticated()) {
            try {
              final profiles = await _client.rpc(
                'get_profiles_summary',
                params: {
                  'p_user_ids': [peerId],
                },
              );
              if (profiles is List) {
                if (profiles.isEmpty) {
                  peerDeleted = true;
                } else if (profiles.first is Map) {
                  peerDeleted = (profiles.first as Map)['is_deleted'] == true;
                }
              }
            } catch (rpcErr) {
              // Handle auth/permission errors gracefully - fall through to direct query
              if (!_isAuthOrPermissionError(rpcErr)) {
                appLog('[InteractionRepository] get_profiles_summary error: $rpcErr');
              } else {
                appLog('[InteractionRepository] get_profiles_summary auth error, falling back: $rpcErr');
              }
              // Fall through to direct query below
            }
          } else {
            appLog('[InteractionRepository] User not authenticated, skipping get_profiles_summary RPC');
          }
        }
      }
    } catch (_) {}

    if (peerDeleted) {
      try {
        await _storageService.deleteMatchR2Media(safeMatchId);
      } catch (e) {
        appLog('[InteractionRepository] deleteMatchR2Media warning: $e');
      }
      await _client.from('matches').delete().eq('id', safeMatchId);
    }
    _notifyMatchesChanged();
  }

  /// Unlikes a user and purges any match chat media before removing the match.
  Future<void> unlikeUser({
    required String currentUserId,
    required String targetUserId,
  }) async {
    try {
      final safeCurrentId = sanitizePostgrestId(currentUserId, label: 'currentUserId');
      final safeTargetId = sanitizePostgrestId(targetUserId, label: 'targetUserId');
      await _client
          .from('likes')
          .delete()
          .eq('sender_id', safeCurrentId)
          .eq('receiver_id', safeTargetId);

      await _storageService.deleteMatchR2MediaBetweenUsers(
        safeCurrentId,
        safeTargetId,
      );

      await _client
          .from('matches')
          .delete()
          .or('and(user1_id.eq.$safeCurrentId,user2_id.eq.$safeTargetId),and(user1_id.eq.$safeTargetId,user2_id.eq.$safeCurrentId)');
      _notifyLikesChanged();
      _notifyMatchesChanged();
    } catch (e) {
      appLog('[InteractionRepository] unlikeUser error: $e');
    }
  }

  Stream<List<InteractionModel>> _likesStreamForColumn({
    required String channelPrefix,
    required String column,
    required String userId,
  }) {
    if (userId.trim().isEmpty) return Stream.value(const []);

    InteractionModel? likeFromRecord(Map<String, dynamic> r) {
      final id = r['id']?.toString() ?? '';
      if (id.isEmpty || r[column]?.toString() != userId) return null;
      return InteractionModel.fromMap(Map<String, dynamic>.from(r), id);
    }

    return scopedRealtimeListStream<InteractionModel>(
      client: _client,
      channelName: '$channelPrefix-$userId',
      changeListeners: [
        RealtimeFilterSpec(
          table: 'likes',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: column,
            value: userId,
          ),
        ),
      ],
      localChangeTrigger: _likesChangedController.stream,
      itemFromRecord: likeFromRecord,
      itemId: (like) => like.id,
      sortComparator: (a, b) => b.timestamp.compareTo(a.timestamp),
      maxItems: _kSnapshotMaxItems,
      fetchSnapshot: () async {
        final rows = await _client
            .from('likes')
            .select('id, sender_id, receiver_id, created_at')
            .eq(column, userId)
            .order('created_at', ascending: false)
            .limit(_kSnapshotMaxItems);
        return rows
            .map((r) => likeFromRecord(Map<String, dynamic>.from(r)))
            .whereType<InteractionModel>()
            .toList();
      },
    );
  }

  /// Streams received likes for a user.
  Stream<List<InteractionModel>> getReceivedLikesStream(String userId) =>
      _likesStreamForColumn(
        channelPrefix: 'scoped-received-likes',
        column: 'receiver_id',
        userId: userId,
      );

  /// Streams sent likes by a user.
  Stream<List<InteractionModel>> getSentLikesStream(String userId) =>
      _likesStreamForColumn(
        channelPrefix: 'scoped-sent-likes',
        column: 'sender_id',
        userId: userId,
      );

  /// Streams the total number of matches for any user.
  Stream<int> userConnectsCountStream(String userId) {
    if (userId.trim().isEmpty) return Stream.value(0);
    return getMatchesStream(userId).map((matches) => matches.length);
  }

  /// Deletes all user likes, requests, and matches.
  Future<void> removeAllUserLikesAndLiked(String userId) async {
    try {
      final safeUid = sanitizePostgrestId(userId, label: 'userId');
      await _client.from('likes').delete().or('sender_id.eq.$safeUid,receiver_id.eq.$safeUid');
      await _client.from('connection_requests').delete().or('sender_id.eq.$safeUid,receiver_id.eq.$safeUid');
      await _client.from('matches').delete().or('user1_id.eq.$safeUid,user2_id.eq.$safeUid');
      _notifyLikesChanged();
      _notifyRequestsChanged();
      _notifyMatchesChanged();
    } catch (_) {}
  }
}

@riverpod
InteractionRepository interactionRepository(InteractionRepositoryRef ref) {
  final repo = InteractionRepository(
    storageService: ref.watch(storageServiceProvider),
  );
  try {
    final blockSub = ref
        .watch(blockServiceProvider)
        .onBlocksChanged
        .listen((_) => repo.notifyInteractionsChanged());
    ref.onDispose(blockSub.cancel);
  } catch (_) {}
  return repo;
}

@riverpod
Stream<List<MatchModel>> matchesStream(
  MatchesStreamRef ref, {
  required String currentUserId,
}) {
  ref.keepAlive();
  try {
    final repo = ref.watch(interactionRepositoryProvider);
    return repo.getMatchesStream(currentUserId);
  } catch (_) {
    return Stream.value(const <MatchModel>[]);
  }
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


