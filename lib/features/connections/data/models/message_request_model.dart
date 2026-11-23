/// Represents a pending social connection request with an intro message note.
class MessageRequestModel {
  final String id;
  final String senderId;
  final String receiverId;
  final String introMessage;
  final DateTime timestamp;

  MessageRequestModel({
    required this.id,
    required this.senderId,
    required this.receiverId,
    required this.introMessage,
    required this.timestamp,
  });

  factory MessageRequestModel.fromMap(Map<String, dynamic> map, String id) {
    final rawTs = map['timestamp'] ?? map['created_at'];
    DateTime parsed;
    if (rawTs is DateTime) {
      parsed = rawTs;
    } else if (rawTs is String) {
      parsed = DateTime.tryParse(rawTs) ?? DateTime.now();
    } else if (rawTs is int) {
      parsed = DateTime.fromMillisecondsSinceEpoch(rawTs);
    } else {
      parsed = DateTime.now();
    }

    return MessageRequestModel(
      id: id,
      senderId: map['senderId'] ?? map['sender_id'] ?? '',
      receiverId: map['receiverId'] ?? map['receiver_id'] ?? '',
      introMessage: map['introMessage'] ?? map['intro_message'] ?? '',
      timestamp: parsed,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'sender_id': senderId,
      'receiver_id': receiverId,
      'intro_message': introMessage,
      'created_at': timestamp.toIso8601String(),
    };
  }
}
