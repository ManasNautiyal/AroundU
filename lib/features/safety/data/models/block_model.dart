import '../../../../core/utils/date_time_utils.dart';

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
    final parsed = parseLocalDateTime(map['timestamp'] ?? map['created_at']);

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
      'created_at': timestamp.toUtc().toIso8601String(),
    };
  }
}


