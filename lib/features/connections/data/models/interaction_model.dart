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
    String u1 = map['user1Id'] as String? ?? '';
    String u2 = map['user2Id'] as String? ?? '';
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

    final rawTs = map['timestamp'];
    final DateTime parsedTimestamp;
    if (rawTs is Timestamp) {
      parsedTimestamp = rawTs.toDate();
    } else if (rawTs is String) {
      parsedTimestamp = DateTime.tryParse(rawTs) ?? DateTime.now();
    } else if (rawTs is int) {
      parsedTimestamp = DateTime.fromMillisecondsSinceEpoch(rawTs);
    } else {
      parsedTimestamp = DateTime.now();
    }

    return MatchModel(
      id: id,
      user1Id: u1,
      user2Id: u2,
      userIds: userIdsList,
      timestamp: parsedTimestamp,
      lastMessage: map['lastMessage'] != null && map['lastMessage'] is Map
          ? LastMessagePreview.fromMap(
              Map<String, dynamic>.from(map['lastMessage'] as Map),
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
    final rawTs = map['timestamp'];
    final DateTime parsedTimestamp;
    if (rawTs is Timestamp) {
      parsedTimestamp = rawTs.toDate();
    } else if (rawTs is String) {
      parsedTimestamp = DateTime.tryParse(rawTs) ?? DateTime.now();
    } else if (rawTs is int) {
      parsedTimestamp = DateTime.fromMillisecondsSinceEpoch(rawTs);
    } else {
      parsedTimestamp = DateTime.now();
    }

    return LastMessagePreview(
      text: map['text'] as String? ?? '',
      senderId: map['senderId'] as String? ?? '',
      timestamp: parsedTimestamp,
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
