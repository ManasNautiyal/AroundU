/// Represents a block relationship between two users.
class BlockModel {
  final String id;
  final String blockerId;
  final String blockedId;
  final DateTime timestamp;

  BlockModel({
    required this.id,
    required this.blockerId,
    required this.blockedId,
    required this.timestamp,
  });

  factory BlockModel.fromMap(Map<String, dynamic> map, String id) {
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

    return BlockModel(
      id: id,
      blockerId: map['blockerId'] ?? map['blocker_id'] ?? '',
      blockedId: map['blockedId'] ?? map['blocked_id'] ?? '',
      timestamp: parsed,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'blocker_id': blockerId,
      'blocked_id': blockedId,
      'created_at': timestamp.toIso8601String(),
    };
  }
}
