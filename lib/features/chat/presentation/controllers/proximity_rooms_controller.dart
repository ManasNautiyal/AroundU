import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../../data/models/proximity_room_model.dart';
import '../../data/repositories/chat_repository.dart';
import '../../../../core/services/location_service.dart';

import '../../../auth/data/repositories/auth_repository.dart';

part 'proximity_rooms_controller.g.dart';

@riverpod
Stream<List<ProximityRoomModel>> proximityRooms(ProximityRoomsRef ref) {
  final chatRepo = ref.watch(chatRepositoryProvider);
  final queryCenter = ref.watch(geoQueryCenterProvider);
  final currentUserId = ref.watch(authRepositoryProvider).currentUser?.uid;

  if (queryCenter == null) {
    return Stream.value([]);
  }

  return chatRepo.getNearbyProximityRooms(
    latitude: queryCenter.latitude,
    longitude: queryCenter.longitude,
    currentUserId: currentUserId,
  );
}


