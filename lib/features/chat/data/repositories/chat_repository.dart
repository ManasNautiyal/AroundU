import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/config/supabase_config.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/services/storage_service.dart';
import '../../../discovery/presentation/controllers/user_providers.dart';
import '../models/message_model.dart';
import '../models/proximity_room_model.dart';

part 'chat_repository.g.dart';

class ChatRepository {
  final SupabaseClient _client;
  final StorageService _storageService;

  ChatRepository({
    SupabaseClient? client,
    StorageService? storageService,
  })  : _client = client ?? SupabaseConfig.client,
        _storageService = storageService ?? StorageService();

  /// Uploads a chat image to Cloudflare R2 / Supabase Object Storage.
  Future<String> uploadChatImage({
    required String matchId,
    required String filePath,
    Uint8List? fileBytes,
    String? fileName,
  }) async {
    return await _storageService.uploadImage(
      filePath: filePath,
      fileBytes: fileBytes,
      fileName: fileName,
      folder: 'chats',
    );
  }

  /// Sends a chat message.
  Future<void> sendMessage({
    required String matchId,
    required String senderId,
    required String text,
    MessageType type = MessageType.text,
    String? mediaUrl,
    int? durationSeconds,
    ReplyToModel? replyTo,
  }) async {
    final sanitizedText =
        text.length > 2000 ? text.substring(0, 2000) : text;

    final nowIso = DateTime.now().toIso8601String();

    // 1. Insert message into messages table
    await _client.from('messages').insert({
      'match_id': matchId,
      'sender_id': senderId,
      'text': sanitizedText,
      'type': type.name,
      'media_url': mediaUrl,
      'duration_seconds': durationSeconds,
      'reply_to': replyTo?.toMap(),
      'reactions': {},
      'is_read': false,
      'is_deleted': false,
      'is_starred': false,
      'created_at': nowIso,
    });

    // 2. Denormalize lastMessage preview onto match document
    try {
      await _client.from('matches').update({
        'last_message': {
          'text': sanitizedText,
          'sender_id': senderId,
          'created_at': nowIso,
          'is_read': false,
          'type': type.name,
        },
      }).eq('id', matchId);
    } catch (_) {}
  }

  /// Mark all unread messages from other user as read.
  Future<void> markMessagesAsRead({
    required String matchId,
    required String currentUserId,
  }) async {
    try {
      await _client
          .from('messages')
          .update({'is_read': true})
          .eq('match_id', matchId)
          .neq('sender_id', currentUserId)
          .eq('is_read', false);

      // Update last_message.is_read on the match only when the peer sent the last message
      try {
        final matchRow = await _client
            .from('matches')
            .select('last_message')
            .eq('id', matchId)
            .maybeSingle();
        if (matchRow != null && matchRow['last_message'] is Map) {
          final lm = Map<String, dynamic>.from(matchRow['last_message'] as Map);
          final lastSenderId = lm['sender_id']?.toString() ?? '';
          if (lastSenderId.isNotEmpty &&
              lastSenderId != currentUserId &&
              lm['is_read'] != true) {
            lm['is_read'] = true;
            await _client.from('matches').update({
              'last_message': lm,
            }).eq('id', matchId);
          }
        }
      } catch (_) {}
    } catch (_) {}
  }

  /// Toggle reaction on message.
  Future<void> toggleReaction({
    required String matchId,
    required String messageId,
    required String userId,
    required String emoji,
    bool isProximityRoom = false,
  }) async {
    try {
      final table = isProximityRoom ? 'proximity_room_messages' : 'messages';
      final msg = await _client
          .from(table)
          .select('reactions')
          .eq('id', messageId)
          .maybeSingle();

      final Map<String, dynamic> reactions = msg != null && msg['reactions'] is Map
          ? Map<String, dynamic>.from(msg['reactions'] as Map)
          : {};

      if (reactions[userId] == emoji) {
        reactions.remove(userId);
      } else {
        reactions[userId] = emoji;
      }

      await _client
          .from(table)
          .update({'reactions': reactions})
          .eq('id', messageId);
    } catch (e) {
      debugPrint('[ChatRepository] toggleReaction error: $e');
    }
  }

  /// Delete a message (mark as deleted) and keep matches.last_message preview synced.
  Future<void> deleteMessage({
    required String matchId,
    required String messageId,
    bool isProximityRoom = false,
  }) async {
    final table = isProximityRoom ? 'proximity_room_messages' : 'messages';
    await _client.from(table).update({
      'text': 'This message was deleted',
      'is_deleted': true,
      'media_url': null,
    }).eq('id', messageId);

    if (!isProximityRoom && matchId.isNotEmpty) {
      try {
        final latest = await _client
            .from('messages')
            .select()
            .eq('match_id', matchId)
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();
        if (latest != null) {
          final isDeleted = latest['is_deleted'] == true;
          await _client.from('matches').update({
            'last_message': {
              'text': isDeleted
                  ? 'This message was deleted'
                  : (latest['text']?.toString() ?? ''),
              'sender_id': latest['sender_id']?.toString() ?? '',
              'created_at': latest['created_at']?.toString() ??
                  DateTime.now().toIso8601String(),
              'is_read': latest['is_read'] == true,
              'type': latest['type']?.toString() ?? 'text',
            },
          }).eq('id', matchId);
        }
      } catch (_) {}
    }
  }

  /// Set typing status using Realtime broadcast.
  Future<void> setTypingStatus({
    required String matchId,
    required String userId,
    required bool isTyping,
  }) async {
    try {
      final channel = _client.channel('typing:$matchId');
      await channel.sendBroadcastMessage(
        event: 'typing',
        payload: {'userId': userId, 'isTyping': isTyping},
      );
    } catch (_) {}
  }

  /// Get live typing status stream for a match chat.
  Stream<Map<String, bool>> getTypingStatusStream(String matchId) {
    if (matchId.trim().isEmpty) return Stream.value(const {});

    final controller = StreamController<Map<String, bool>>.broadcast();
    final Map<String, bool> typingMap = {};
    final Map<String, Timer> expiryTimers = {};

    final channel = _client.channel('typing:$matchId');
    channel.onBroadcast(event: 'typing', callback: (payload) {
      final uid = payload['userId']?.toString();
      final isTyping = payload['isTyping'] as bool? ?? false;
      if (uid != null) {
        expiryTimers.remove(uid)?.cancel();
        typingMap[uid] = isTyping;
        if (isTyping) {
          expiryTimers[uid] = Timer(const Duration(seconds: 6), () {
            typingMap[uid] = false;
            if (!controller.isClosed) controller.add(Map.from(typingMap));
          });
        }
        if (!controller.isClosed) controller.add(Map.from(typingMap));
      }
    }).subscribe();

    controller.onCancel = () async {
      for (final timer in expiryTimers.values) {
        timer.cancel();
      }
      expiryTimers.clear();
      await channel.unsubscribe();
      await _client.removeChannel(channel);
      if (!controller.isClosed) controller.close();
    };

    return controller.stream;
  }

  /// Streams messages for a given match.
  Stream<List<MessageModel>> getMessagesStream(String matchId) {
    if (matchId.trim().isEmpty) return Stream.value(const []);

    return _client
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('match_id', matchId)
        .order('created_at', ascending: false)
        .limit(50)
        .map((rows) => rows
            .map((r) => MessageModel.fromMap(
                  Map<String, dynamic>.from(r),
                  r['id']?.toString() ?? '',
                ))
            .toList())
        .handleError((_) => <MessageModel>[]);
  }

  /// Streams messages for a given proximity room.
  Stream<List<MessageModel>> getProximityRoomMessagesStream(String roomId) {
    if (roomId.trim().isEmpty) return Stream.value(const []);

    return _client
        .from('proximity_room_messages')
        .stream(primaryKey: ['id'])
        .eq('room_id', roomId)
        .order('created_at', ascending: false)
        .limit(50)
        .map((rows) => rows
            .map((r) => MessageModel.fromMap(
                  Map<String, dynamic>.from(r),
                  r['id']?.toString() ?? '',
                ))
            .toList())
        .handleError((_) => <MessageModel>[]);
  }

  /// Sends a message to a proximity room.
  Future<void> sendProximityRoomMessage({
    required String roomId,
    required String senderId,
    required String text,
    MessageType type = MessageType.text,
    String? mediaUrl,
    int? durationSeconds,
    ReplyToModel? replyTo,
  }) async {
    final sanitizedText =
        text.length > 2000 ? text.substring(0, 2000) : text;

    await _client.from('proximity_room_messages').insert({
      'room_id': roomId,
      'sender_id': senderId,
      'text': sanitizedText,
      'type': type.name,
      'media_url': mediaUrl,
      'duration_seconds': durationSeconds,
      'reply_to': replyTo?.toMap(),
      'created_at': DateTime.now().toIso8601String(),
      'reactions': {},
    });
  }

  /// Creates a dynamic proximity chat room.
  Future<void> createProximityRoom({
    required String name,
    required String creatorId,
    required double latitude,
    required double longitude,
    double radiusInMeters = 100.0,
  }) async {
    final trimmed = name.trim();
    final sanitizedName = trimmed.length > 50
        ? trimmed.substring(0, 50)
        : (trimmed.isEmpty ? 'Chat Zone' : trimmed);

    final pointWkt = 'SRID=4326;POINT($longitude $latitude)';

    await _client.from('proximity_rooms').insert({
      'title': sanitizedName,
      'creator_id': creatorId,
      'location': pointWkt,
      'radius_in_meters': radiusInMeters,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// Deletes a proximity room.
  Future<void> deleteProximityRoom(String roomId) async {
    try {
      await _client.from('proximity_rooms').delete().eq('id', roomId);
    } catch (_) {}
  }

  /// Streams dynamic proximity rooms within geographic range using PostGIS.
  Stream<List<ProximityRoomModel>> getNearbyProximityRooms({
    required double latitude,
    required double longitude,
    String? currentUserId,
    double radiusInMeters = 10000.0,
  }) {
    return _client
        .from('proximity_rooms')
        .stream(primaryKey: ['id'])
        .asyncMap((_) async {
          try {
            final res = await _client.rpc(
              'get_nearby_proximity_rooms',
              params: {
                'lat': latitude,
                'lng': longitude,
                'radius_meters': radiusInMeters,
              },
            );
            if (res is List) {
              return res
                  .map((r) => ProximityRoomModel.fromMap(
                        Map<String, dynamic>.from(r),
                        r['id']?.toString() ?? '',
                      ))
                  .toList();
            }
          } catch (e) {
            debugPrint('[ChatRepository] get_nearby_proximity_rooms RPC error: $e');
          }
          return <ProximityRoomModel>[];
        })
        .handleError((_) => <ProximityRoomModel>[]);
  }
}

@riverpod
ChatRepository chatRepository(ChatRepositoryRef ref) {
  return ChatRepository(
    storageService: ref.watch(storageServiceProvider),
  );
}

@riverpod
Stream<List<MessageModel>> messagesStream(
  MessagesStreamRef ref, {
  required String matchId,
}) {
  final repo = ref.watch(chatRepositoryProvider);
  return repo.getMessagesStream(matchId);
}

@riverpod
Stream<Map<String, bool>> typingStatusStream(
  TypingStatusStreamRef ref, {
  required String matchId,
}) {
  final repo = ref.watch(chatRepositoryProvider);
  return repo.getTypingStatusStream(matchId);
}

@riverpod
class ProximityStatus extends _$ProximityStatus {
  @override
  bool build(String userId) {
    final positionAsync = ref.watch(userPositionProvider);
    final targetProfileAsync = ref.watch(userProfileProvider(userId));

    final position = positionAsync.valueOrNull;
    final targetProfile = targetProfileAsync.valueOrNull;

    if (position == null || targetProfile == null) return false;
    if (targetProfile.isGhostMode) return false;

    return false;
  }

  void toggleProximity() {
    state = !state;
  }
}
