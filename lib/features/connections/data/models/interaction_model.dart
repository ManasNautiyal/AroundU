import '../../../../core/utils/date_time_utils.dart';

enum InteractionType { like }

/// Represents an interaction (Like) between two users.
class InteractionModel {
  final String id;
  final String senderId;
  final String receiverId;
  final InteractionType type;
  final DateTime timestamp;

  InteractionModel({
    required this.id,
    required this.senderId,
    required this.receiverId,
    required this.type,
    required this.timestamp,
  });

  factory InteractionModel.fromMap(Map<String, dynamic> map, String id) {
    final parsed = parseLocalDateTime(map['timestamp'] ?? map['created_at']);

    return InteractionModel(
      id: id,
      senderId: map['senderId'] ?? map['sender_id'] ?? '',
      receiverId: map['receiverId'] ?? map['receiver_id'] ?? '',
      type: InteractionType.like,
      timestamp: parsed,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'sender_id': senderId,
      'receiver_id': receiverId,
      'created_at': timestamp.toUtc().toIso8601String(),
    };
  }
}

/// Represents a mutual match between two users.
class MatchModel {
  final String id;
  final String user1Id;
  final String user2Id;
  final List<String> userIds;
  final DateTime timestamp;
  final LastMessagePreview? lastMessage;
  final DateTime? user1DeletedAt;
  final DateTime? user2DeletedAt;

  MatchModel({
    required this.id,
    required this.user1Id,
    required this.user2Id,
    required this.userIds,
    required this.timestamp,
    this.lastMessage,
    this.user1DeletedAt,
    this.user2DeletedAt,
  });

  factory MatchModel.fromMap(Map<String, dynamic> map, String id) {
    String u1 = map['user1Id'] as String? ?? map['user1_id'] as String? ?? '';
    String u2 = map['user2Id'] as String? ?? map['user2_id'] as String? ?? '';
    List<String> userIdsList = [];
    if (map['userIds'] is List) {
      userIdsList = (map['userIds'] as List).map((e) => e.toString()).toList();
    }
    if (userIdsList.isEmpty) {
      if (u1.isNotEmpty && u2.isNotEmpty) {
        userIdsList = [u1, u2];
      } else if (id.contains('_')) {
        final parts = id.split('_');
        if (parts.length >= 2) {
          u1 = u1.isNotEmpty ? u1 : parts[0];
          u2 = u2.isNotEmpty ? u2 : parts[1];
          userIdsList = [parts[0], parts[1]];
        }
      }
    } else {
      if (u1.isEmpty && userIdsList.isNotEmpty) u1 = userIdsList[0];
      if (u2.isEmpty && userIdsList.length > 1) u2 = userIdsList[1];
    }

    final parsedTimestamp = parseLocalDateTime(
      map['timestamp'] ?? map['created_at'],
    );

    final lastMsgData = map['lastMessage'] ?? map['last_message'];

    return MatchModel(
      id: id,
      user1Id: u1,
      user2Id: u2,
      userIds: userIdsList,
      timestamp: parsedTimestamp,
      lastMessage: lastMsgData != null && lastMsgData is Map
          ? LastMessagePreview.fromMap(
              Map<String, dynamic>.from(lastMsgData),
            )
          : null,
      user1DeletedAt: tryParseLocalDateTime(
        map['user1DeletedAt'] ?? map['user1_deleted_at'],
      ),
      user2DeletedAt: tryParseLocalDateTime(
        map['user2DeletedAt'] ?? map['user2_deleted_at'],
      ),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'user1_id': user1Id,
      'user2_id': user2Id,
      'created_at': timestamp.toUtc().toIso8601String(),
      if (lastMessage != null) 'last_message': lastMessage!.toMap(),
      if (user1DeletedAt != null)
        'user1_deleted_at': user1DeletedAt!.toUtc().toIso8601String(),
      if (user2DeletedAt != null)
        'user2_deleted_at': user2DeletedAt!.toUtc().toIso8601String(),
    };
  }

  /// Returns the UID of the other participant in this match.
  String otherUserId(String currentUserId) {
    if (user1Id.isNotEmpty && user1Id != currentUserId) return user1Id;
    if (user2Id.isNotEmpty && user2Id != currentUserId) return user2Id;
    return userIds.firstWhere(
      (id) => id.isNotEmpty && id != currentUserId,
      orElse: () => user1Id == currentUserId ? user2Id : user1Id,
    );
  }

  /// Timestamp at which [currentUserId] deleted/cleared this chat on their
  /// side, or `null` if they have not deleted it.
  DateTime? deletedAtForUser(String currentUserId) {
    if (currentUserId.isEmpty) return null;
    if (user1Id == currentUserId) return user1DeletedAt;
    if (user2Id == currentUserId) return user2DeletedAt;
    return null;
  }

  /// Returns the later of the server [deletedAtForUser] and optional
  /// [localDeletedAt] watermark for [currentUserId].
  DateTime? effectiveDeletedAt(
    String currentUserId, {
    DateTime? localDeletedAt,
  }) {
    final serverTs = deletedAtForUser(currentUserId);
    if (serverTs == null) return localDeletedAt;
    if (localDeletedAt == null) return serverTs;
    return serverTs.isAfter(localDeletedAt) ? serverTs : localDeletedAt;
  }

  /// Returns `true` when [currentUserId] deleted this chat on their side and
  /// no newer message has been exchanged since deletion.
  bool isDeletedForUser(
    String currentUserId, {
    DateTime? localDeletedAt,
  }) {
    final deletedAt = effectiveDeletedAt(
      currentUserId,
      localDeletedAt: localDeletedAt,
    );
    if (deletedAt == null) return false;
    final lm = lastMessage;
    if (lm == null) return true;
    return !lm.timestamp.isAfter(deletedAt);
  }
}

/// Lightweight snapshot of the last chat message in a match.
class LastMessagePreview {
  final String text;
  final String senderId;
  final DateTime timestamp;
  final bool isRead;
  final String type;

  LastMessagePreview({
    required this.text,
    required this.senderId,
    required this.timestamp,
    required this.isRead,
    this.type = 'text',
  });

  factory LastMessagePreview.fromMap(Map<String, dynamic> map) {
    final parsedTimestamp = parseLocalDateTime(
      map['timestamp'] ?? map['created_at'],
    );

    return LastMessagePreview(
      text: map['text'] as String? ?? '',
      senderId: map['senderId'] as String? ?? map['sender_id'] as String? ?? '',
      timestamp: parsedTimestamp,
      isRead: map['isRead'] as bool? ?? map['is_read'] as bool? ?? false,
      type: map['type'] as String? ?? 'text',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'text': text,
      'sender_id': senderId,
      'created_at': timestamp.toUtc().toIso8601String(),
      'is_read': isRead,
      'type': type,
    };
  }
}


