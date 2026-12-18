import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/utils/geo_parser.dart';

class ProximityRoomModel {
  final String id;
  final String name;
  final String creatorId;
  final Map<String, dynamic> location;
  final double radiusInMeters;
  final DateTime createdAt;

  ProximityRoomModel({
    required this.id,
    required this.name,
    required this.creatorId,
    required this.location,
    required this.radiusInMeters,
    required this.createdAt,
  });

  factory ProximityRoomModel.fromMap(Map<String, dynamic> map, String id) {
    final parsed = parseLocalDateTime(map['createdAt'] ?? map['created_at']);

    return ProximityRoomModel(
      id: id,
      name: map['name'] ?? map['title'] ?? '',
      creatorId: map['creatorId'] ?? map['creator_id'] ?? '',
      location: parseGeoLocation(map) ?? <String, dynamic>{},
      radiusInMeters: ((map['radiusInMeters'] ?? map['radius_in_meters']) as num?)?.toDouble() ?? 100.0,
      createdAt: parsed,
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
      'creator_id': creatorId,
      'location': locationValue,
      'radius_in_meters': radiusInMeters,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }
}


