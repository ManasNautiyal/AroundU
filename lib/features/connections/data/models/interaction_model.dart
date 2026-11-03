import 'package:cloud_firestore/cloud_firestore.dart';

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
    return InteractionModel(
      id: id,
      senderId: map['senderId'] ?? '',
      receiverId: map['receiverId'] ?? '',
      type: InteractionType.like,
      timestamp: (map['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'senderId': senderId,
      'receiverId': receiverId,
      'type': 'like',
      'timestamp': Timestamp.fromDate(timestamp),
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

  MatchModel({
    required this.id,
    required this.user1Id,
    required this.user2Id,
    required this.userIds,
    required this.timestamp,
    this.lastMessage,
  });

  factory MatchModel.fromMap(Map<String, dynamic> map, String id) {
    return MatchModel(
      id: id,
      user1Id: map['user1Id'] ?? '',
      user2Id: map['user2Id'] ?? '',
      userIds: List<String>.from(map['userIds'] ?? []),
      timestamp: (map['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
      lastMessage: map['lastMessage'] != null
          ? LastMessagePreview.fromMap(
              Map<String, dynamic>.from(map['lastMessage']),
            )
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'user1Id': user1Id,
      'user2Id': user2Id,
      'userIds': userIds,
      'timestamp': Timestamp.fromDate(timestamp),
      if (lastMessage != null) 'lastMessage': lastMessage!.toMap(),
    };
  }
}

/// Lightweight snapshot of the last chat message in a match to avoid
/// opening subcollection streams in the Inbox list.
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
    return LastMessagePreview(
      text: map['text'] as String? ?? '',
      senderId: map['senderId'] as String? ?? '',
      timestamp: (map['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
      isRead: map['isRead'] as bool? ?? false,
      type: map['type'] as String? ?? 'text',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'text': text,
      'senderId': senderId,
      'timestamp': Timestamp.fromDate(timestamp),
      'isRead': isRead,
      'type': type,
    };
  }
}
