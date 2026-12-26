import 'package:geolocator/geolocator.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../../data/models/proximity_room_model.dart';
import '../../data/repositories/chat_repository.dart';
import '../../../../core/services/location_service.dart';

import '../../../auth/data/repositories/auth_repository.dart';

part 'proximity_rooms_controller.g.dart';

/// Returns true when [room] should be visible to a user at [latitude]/[longitude].
///
/// The server returns rooms within `min(500 m, radius + 350 m)` from the
/// device. This client filter applies the same rule to the returned list.
bool isRoomVisibleToUser(
  ProximityRoomModel room, {
  required double latitude,
  required double longitude,
  bool isOwner = false,
}) {
  if (room.isGlobal || isOwner) return true;
  final lat = (room.location['latitude'] as num?)?.toDouble();
  final lng = (room.location['longitude'] as num?)?.toDouble();
  if (lat == null || lng == null) return false;

  final distance = Geolocator.distanceBetween(latitude, longitude, lat, lng);
  return distance <= room.visibilityRangeMeters;
}

@riverpod
Stream<List<ProximityRoomModel>> proximityRooms(ProximityRoomsRef ref) {
  final chatRepo = ref.watch(chatRepositoryProvider);
  final queryCenter = ref.watch(geoQueryCenterProvider);
  final currentUserId = ref.watch(authRepositoryProvider).currentUser?.uid;

  if (queryCenter == null) {
    return Stream.value([]);
  }

  return chatRepo
      .getNearbyProximityRooms(
        latitude: queryCenter.latitude,
        longitude: queryCenter.longitude,
        currentUserId: currentUserId,
      )
      .map(
        (rooms) => rooms
            .where(
              (room) => isRoomVisibleToUser(
                room,
                latitude: queryCenter.latitude,
                longitude: queryCenter.longitude,
                isOwner: room.creatorId == currentUserId,
              ),
            )
            .toList(growable: false),
      );
}
