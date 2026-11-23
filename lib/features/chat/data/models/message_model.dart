enum MessageType { text, image, voiceNote, location }

class ReplyToModel {
  final String messageId;
  final String senderName;
  final String text;

  ReplyToModel({
    required this.messageId,
    required this.senderName,
    required this.text,
  });

  factory ReplyToModel.fromMap(Map<String, dynamic> map) {
    return ReplyToModel(
      messageId: map['messageId'] ?? map['message_id'] ?? '',
      senderName: map['senderName'] ?? map['sender_name'] ?? '',
      text: map['text'] ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {'message_id': messageId, 'sender_name': senderName, 'text': text};
  }
}

/// Represents a single message in a chat room.
class MessageModel {
  final String id;
  final String senderId;
  final String text;
  final DateTime timestamp;
  final bool isRead;
  final MessageType type;
  final String? mediaUrl;
  final int? durationSeconds;
  final ReplyToModel? replyTo;
  final Map<String, String> reactions; // userId -> emoji
  final bool isDeleted;
  final bool isStarred;

  MessageModel({
    required this.id,
    required this.senderId,
    required this.text,
    required this.timestamp,
    this.isRead = false,
    this.type = MessageType.text,
    this.mediaUrl,
    this.durationSeconds,
    this.replyTo,
    this.reactions = const {},
    this.isDeleted = false,
    this.isStarred = false,
  });

  factory MessageModel.fromMap(Map<String, dynamic> map, String id) {
    MessageType parsedType = MessageType.text;
    final typeStr = map['type'] as String?;
    if (typeStr != null) {
      if (typeStr == 'image') parsedType = MessageType.image;
      if (typeStr == 'voiceNote' || typeStr == 'voice_note') {
        parsedType = MessageType.voiceNote;
      }
      if (typeStr == 'location') parsedType = MessageType.location;
    }

    ReplyToModel? replyToData;
    final rawReply = map['replyTo'] ?? map['reply_to'];
    if (rawReply is Map) {
      replyToData = ReplyToModel.fromMap(
        Map<String, dynamic>.from(rawReply),
      );
    }

    final Map<String, String> reactionsMap = {};
    if (map['reactions'] is Map) {
      (map['reactions'] as Map).forEach((k, v) {
        if (k != null && v != null) {
          reactionsMap[k.toString()] = v.toString();
        }
      });
    }

    final rawTs = map['timestamp'] ?? map['created_at'];
    final DateTime parsedTimestamp;
    if (rawTs is DateTime) {
      parsedTimestamp = rawTs;
    } else if (rawTs is String) {
      parsedTimestamp = DateTime.tryParse(rawTs) ?? DateTime.now();
    } else if (rawTs is int) {
      parsedTimestamp = DateTime.fromMillisecondsSinceEpoch(rawTs);
    } else {
      parsedTimestamp = DateTime.now();
    }

    return MessageModel(
      id: id,
      senderId: map['senderId'] ?? map['sender_id'] ?? '',
      text: map['text'] ?? '',
      timestamp: parsedTimestamp,
      isRead: map['isRead'] ?? map['is_read'] ?? false,
      type: parsedType,
      mediaUrl: map['mediaUrl'] ?? map['media_url'],
      durationSeconds: (map['durationSeconds'] ?? map['duration_seconds']) as int?,
      replyTo: replyToData,
      reactions: reactionsMap,
      isDeleted: map['isDeleted'] ?? map['is_deleted'] ?? false,
      isStarred: map['isStarred'] ?? map['is_starred'] ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'sender_id': senderId,
      'text': text,
      'created_at': timestamp.toIso8601String(),
      'is_read': isRead,
      'type': type.name,
      if (mediaUrl != null) 'media_url': mediaUrl,
      if (durationSeconds != null) 'duration_seconds': durationSeconds,
      if (replyTo != null) 'reply_to': replyTo!.toMap(),
      'reactions': reactions,
      'is_deleted': isDeleted,
      'is_starred': isStarred,
    };
  }

  MessageModel copyWith({
    String? id,
    String? senderId,
    String? text,
    DateTime? timestamp,
    bool? isRead,
    MessageType? type,
    String? mediaUrl,
    int? durationSeconds,
    ReplyToModel? replyTo,
    Map<String, String>? reactions,
    bool? isDeleted,
    bool? isStarred,
  }) {
    return MessageModel(
      id: id ?? this.id,
      senderId: senderId ?? this.senderId,
      text: text ?? this.text,
      timestamp: timestamp ?? this.timestamp,
      isRead: isRead ?? this.isRead,
      type: type ?? this.type,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      replyTo: replyTo ?? this.replyTo,
      reactions: reactions ?? this.reactions,
      isDeleted: isDeleted ?? this.isDeleted,
      isStarred: isStarred ?? this.isStarred,
    );
  }
}
