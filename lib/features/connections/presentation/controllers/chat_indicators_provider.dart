import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../chat/data/models/proximity_room_model.dart';
import '../../data/models/interaction_model.dart';
import '../../data/models/message_request_model.dart';

/// Persists locally seen proximity room IDs per signed-in user so only newly
/// created rooms (from other users) trigger unread indicators over Chats/Rooms.
class SeenRoomsNotifier extends FamilyNotifier<Set<String>, String> {
  static const int _maxStoredRoomIds = 200;

  @override
  Set<String> build(String arg) {
    if (arg.trim().isNotEmpty) {
      unawaited(_loadPersistedIds(arg));
    }
    return const <String>{};
  }

  String _storageKey(String uid) => 'aroundu_seen_rooms_$uid';

  Future<void> _loadPersistedIds(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_storageKey(uid));
      if (saved == null || saved.isEmpty) return;
      final merged = {...saved, ...state};
      if (merged.length != state.length || !merged.containsAll(state)) {
        state = _trimToCap(merged);
      }
    } catch (_) {
      // Safe no-op in pure unit/widget tests without mock SharedPreferences.
    }
  }

  Future<void> markRoomsSeen(Iterable<String> roomIds) async {
    final uid = arg.trim();
    if (uid.isEmpty) return;

    final next = <String>{...state};
    bool changed = false;
    for (final rawId in roomIds) {
      final cleanId = rawId.trim();
      if (cleanId.isNotEmpty && next.add(cleanId)) {
        changed = true;
      }
    }
    if (!changed) return;

    final trimmed = _trimToCap(next);
    state = trimmed;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_storageKey(uid), trimmed.toList());
    } catch (_) {
      // Safe no-op when SharedPreferences plugin is unavailable.
    }
  }

  static Set<String> _trimToCap(Set<String> ids) {
    if (ids.length <= _maxStoredRoomIds) return ids;
    final list = ids.toList();
    return list.sublist(list.length - _maxStoredRoomIds).toSet();
  }
}

final seenRoomsProvider =
    NotifierProvider.family<SeenRoomsNotifier, Set<String>, String>(
  SeenRoomsNotifier.new,
);

List<MatchModel> filterUnblockedMatches(
  List<MatchModel> list,
  String currentUserId,
  List<String> blockedUsers,
) {
  if (blockedUsers.isEmpty) return list;
  return list
      .where((m) => !blockedUsers.contains(m.otherUserId(currentUserId)))
      .toList();
}

List<MessageRequestModel> filterUnblockedRequests(
  List<MessageRequestModel> list,
  String currentUserId,
  List<String> blockedUsers,
) {
  if (blockedUsers.isEmpty) return list;
  return list.where((r) {
    final otherId = r.senderId == currentUserId ? r.receiverId : r.senderId;
    return !blockedUsers.contains(otherId);
  }).toList();
}

List<ProximityRoomModel> filterUnblockedRooms(
  List<ProximityRoomModel> list,
  List<String> blockedUsers,
) {
  if (blockedUsers.isEmpty) return list;
  return list.where((r) => !blockedUsers.contains(r.creatorId)).toList();
}

int countUnreadPrimaryChats(
  List<MatchModel> unblockedMatches,
  String currentUserId,
) {
  if (currentUserId.isEmpty) return 0;
  return unblockedMatches.where((m) =>
      m.lastMessage != null &&
      !m.lastMessage!.isRead &&
      m.lastMessage!.senderId != currentUserId).length;
}

int countIncomingRequests(
  List<MessageRequestModel> unblockedRequests,
  String currentUserId,
) {
  if (currentUserId.isEmpty) return 0;
  return unblockedRequests.where((r) => r.receiverId == currentUserId).length;
}

int countUnseenRooms(
  List<ProximityRoomModel> unblockedRooms, {
  required String currentUserId,
  required Set<String> seenRoomIds,
}) {
  if (currentUserId.isEmpty) return 0;
  return unblockedRooms
      .where((r) => r.creatorId != currentUserId && !seenRoomIds.contains(r.id))
      .length;
}
