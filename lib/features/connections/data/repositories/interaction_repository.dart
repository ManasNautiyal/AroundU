import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
import '../models/interaction_model.dart';
import '../models/message_request_model.dart';

part 'interaction_repository.g.dart';

class InteractionRepository {
  final SupabaseClient _client;

  InteractionRepository({SupabaseClient? client})
      : _client = client ?? SupabaseConfig.client;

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
      await _client.from('likes').upsert({
        'sender_id': currentUserId,
        'receiver_id': targetUserId,
        'created_at': DateTime.now().toIso8601String(),
      });

      // 3. Check for mutual like
      final mutual = await _client
          .from('likes')
          .select('id')
          .eq('sender_id', targetUserId)
          .eq('receiver_id', currentUserId)
          .maybeSingle();

      if (mutual != null) {
        final u1 = currentUserId.compareTo(targetUserId) < 0
            ? currentUserId
            : targetUserId;
        final u2 = currentUserId.compareTo(targetUserId) < 0
            ? targetUserId
            : currentUserId;

        await _client.from('matches').upsert({
          'user1_id': u1,
          'user2_id': u2,
          'created_at': DateTime.now().toIso8601String(),
        });
        return true;
      }
    } catch (e) {
      debugPrint('[InteractionRepository] sendLike error: $e');
    }
    return false;
  }

  /// Streams mutual matches for the user
  Stream<List<MatchModel>> getMatchesStream(String currentUserId) {
    if (currentUserId.trim().isEmpty) {
      return Stream.value(const []);
    }

    return _client
        .from('matches')
        .stream(primaryKey: ['id'])
        .map((rows) {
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
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        })
        .handleError((_) => <MatchModel>[]);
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

    await _client.from('connection_requests').upsert({
      'sender_id': currentUserId,
      'receiver_id': targetUserId,
      'intro_message': sanitizedIntro,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// Streams incoming and outgoing connection requests.
  Stream<List<MessageRequestModel>> getConnectionRequestsStream(
    String currentUserId,
  ) {
    if (currentUserId.trim().isEmpty) {
      return Stream.value(const []);
    }

    return _client
        .from('connection_requests')
        .stream(primaryKey: ['id'])
        .map((rows) {
          final list = rows
              .where((r) {
                final sId = r['sender_id']?.toString() ?? '';
                final rId = r['receiver_id']?.toString() ?? '';
                return sId == currentUserId || rId == currentUserId;
              })
              .map((r) => MessageRequestModel.fromMap(
                    Map<String, dynamic>.from(r),
                    r['id']?.toString() ?? '',
                  ))
              .toList();
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        })
        .handleError((_) => <MessageRequestModel>[]);
  }

  /// Accepts a connection request.
  Future<void> acceptConnectionRequest(MessageRequestModel request) async {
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
      // 1. Create or fetch Match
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
      }).select('id').single();

      final matchId = matchRes['id']?.toString() ?? '';

      // 2. Add first message
      if (matchId.isNotEmpty) {
        await _client.from('messages').insert({
          'match_id': matchId,
          'sender_id': request.senderId,
          'text': introText,
          'type': 'text',
          'is_read': false,
          'created_at': DateTime.now().toIso8601String(),
        });
      }

      // 3. Delete connection request
      await _client
          .from('connection_requests')
          .delete()
          .or('and(sender_id.eq.${request.senderId},receiver_id.eq.${request.receiverId}),and(sender_id.eq.${request.receiverId},receiver_id.eq.${request.senderId})');
    } catch (e) {
      debugPrint('[InteractionRepository] acceptConnectionRequest error: $e');
    }
  }

  /// Declines a connection request.
  Future<void> declineConnectionRequest(String requestId) async {
    await _client.from('connection_requests').delete().eq('id', requestId);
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
    } catch (e) {
      debugPrint('[InteractionRepository] unlikeUser error: $e');
    }
  }

  /// Streams received likes for a user.
  Stream<List<InteractionModel>> getReceivedLikesStream(String userId) {
    if (userId.trim().isEmpty) return Stream.value(const []);

    return _client
        .from('likes')
        .stream(primaryKey: ['id'])
        .eq('receiver_id', userId)
        .map((rows) => rows
            .map((r) => InteractionModel.fromMap(
                  Map<String, dynamic>.from(r),
                  r['id']?.toString() ?? '',
                ))
            .toList())
        .handleError((_) => <InteractionModel>[]);
  }

  /// Streams sent likes by a user.
  Stream<List<InteractionModel>> getSentLikesStream(String userId) {
    if (userId.trim().isEmpty) return Stream.value(const []);

    return _client
        .from('likes')
        .stream(primaryKey: ['id'])
        .eq('sender_id', userId)
        .map((rows) => rows
            .map((r) => InteractionModel.fromMap(
                  Map<String, dynamic>.from(r),
                  r['id']?.toString() ?? '',
                ))
            .toList())
        .handleError((_) => <InteractionModel>[]);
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
