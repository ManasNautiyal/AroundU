import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/utils/date_time_utils.dart';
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

/// Persists per-user one-sided chat deletion timestamps (`matchId -> deletedAt`)
/// so deleting a chat takes effect immediately and also falls back cleanly if
/// server columns have not yet synced.
class HiddenChatsNotifier extends FamilyNotifier<Map<String, DateTime>, String> {
  static const int _maxEntries = 300;

  @override
  Map<String, DateTime> build(String arg) {
    if (arg.trim().isNotEmpty) {
      unawaited(_loadPersisted(arg));
    }
    return const <String, DateTime>{};
  }

  String _storageKey(String uid) => 'aroundu_hidden_chats_$uid';

  Future<void> _loadPersisted(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey(uid));
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final merged = <String, DateTime>{};
      decoded.forEach((key, value) {
        final ts = tryParseLocalDateTime(value);
        if (key != null && ts != null) {
          merged[key.toString()] = ts;
        }
      });
      state.forEach((key, ts) {
        final prev = merged[key];
        if (prev == null || ts.isAfter(prev)) {
          merged[key] = ts;
        }
      });
      state = _trimToCap(merged);
    } catch (_) {}
  }

  Future<void> markChatDeleted(String matchId, [DateTime? deletedAt]) async {
    final uid = arg.trim();
    final cleanMatchId = matchId.trim();
    if (uid.isEmpty || cleanMatchId.isEmpty) return;

    final nextTs = (deletedAt ?? DateTime.now()).toLocal();
    final prevTs = state[cleanMatchId];
    final effectiveTs =
        prevTs != null && prevTs.isAfter(nextTs) ? prevTs : nextTs;
    final next = _trimToCap({...state, cleanMatchId: effectiveTs});
    state = next;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _storageKey(uid),
        jsonEncode({
          for (final entry in next.entries)
            entry.key: entry.value.toUtc().toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  static Map<String, DateTime> _trimToCap(Map<String, DateTime> entries) {
    if (entries.length <= _maxEntries) return entries;
    final sorted = entries.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    return {
      for (final e in sorted.sublist(sorted.length - _maxEntries)) e.key: e.value,
    };
  }
}

final hiddenChatsProvider =
    NotifierProvider.family<HiddenChatsNotifier, Map<String, DateTime>, String>(
  HiddenChatsNotifier.new,
);

DateTime? effectiveMatchDeletedAt({
  MatchModel? match,
  required String matchId,
  required String currentUserId,
  Map<String, DateTime> hiddenChats = const <String, DateTime>{},
}) {
  final localTs = hiddenChats[matchId];
  if (match == null) return localTs;
  return match.effectiveDeletedAt(currentUserId, localDeletedAt: localTs);
}

bool isMatchVisibleInInbox(
  MatchModel match,
  String currentUserId, {
  Map<String, DateTime> hiddenChats = const <String, DateTime>{},
}) {
  return !match.isDeletedForUser(
    currentUserId,
    localDeletedAt: hiddenChats[match.id],
  );
}

List<MatchModel> filterVisibleInboxMatches(
  List<MatchModel> list,
  String currentUserId,
  List<String> blockedUsers, {
  Map<String, DateTime> hiddenChats = const <String, DateTime>{},
}) {
  return list.where((m) {
    if (blockedUsers.isNotEmpty &&
        blockedUsers.contains(m.otherUserId(currentUserId))) {
      return false;
    }
    return isMatchVisibleInInbox(m, currentUserId, hiddenChats: hiddenChats);
  }).toList();
}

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
  String currentUserId, {
  Map<String, DateTime> hiddenChats = const <String, DateTime>{},
}) {
  if (currentUserId.isEmpty) return 0;
  return unblockedMatches.where((m) =>
      isMatchVisibleInInbox(m, currentUserId, hiddenChats: hiddenChats) &&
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
