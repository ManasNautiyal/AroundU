import 'dart:math' as math;

import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/utils/geo_parser.dart';

class ProximityRoomModel {
  /// List visibility cap: rooms farther than this are hidden even when the
  /// server returns them.
  static const double visibilityRadiusMeters = 500.0;

  /// Every new room uses this fixed active radius.
  static const double fixedRadiusMeters = 500.0;

  /// Buffer for GPS jitter, location rounding, and location write delay.
  /// The server uses the same 350 m buffer in its room rules.
  static const double rangeBufferMeters = 350.0;

  final String id;
  final String name;
  final String description;
  final String creatorId;
  final Map<String, dynamic> location;
  final double radiusInMeters;
  final DateTime createdAt;
  final bool isGlobal;

  ProximityRoomModel({
    required this.id,
    required this.name,
    required this.description,
    required this.creatorId,
    required this.location,
    required this.radiusInMeters,
    required this.createdAt,
    this.isGlobal = false,
  });

  /// Max distance from the room point at which a user can stay in the room.
  /// Matches the server room-range rule (`radius + 350 m`).
  double get accessRangeMeters => radiusInMeters + rangeBufferMeters;

  /// Max distance at which the room appears in the room list.
  /// Matches the server room list rule (`min(500 m, radius + 350 m)`).
  double get visibilityRangeMeters =>
      math.min(visibilityRadiusMeters, accessRangeMeters);

  factory ProximityRoomModel.fromMap(Map<String, dynamic> map, String id) {
    final parsed = parseLocalDateTime(map['createdAt'] ?? map['created_at']);

    return ProximityRoomModel(
      id: id,
      name: map['name'] ?? map['title'] ?? '',
      description: map['description'] ?? map['topic'] ?? '',
      creatorId: map['creatorId'] ?? map['creator_id'] ?? '',
      location: parseGeoLocation(map) ?? <String, dynamic>{},
      radiusInMeters: ((map['radiusInMeters'] ?? map['radius_in_meters']) as num?)?.toDouble() ?? fixedRadiusMeters,
      createdAt: parsed,
      isGlobal: map['is_global'] == true || map['isGlobal'] == true,
    );
  }

  Map<String, dynamic> toMap() {
    // Convert location back to WKT if it has lat/lng
    dynamic locationValue = location;
    final lat = location['latitude'];
    final lng = location['longitude'];
    if (lat != null && lng != null) {
      locationValue = 'SRID=4326;POINT($lng $lat)';
    }

    return {
      'title': name,
      'topic': description,
      'creator_id': creatorId,
      'location': locationValue,
      'radius_in_meters': radiusInMeters,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }
}


