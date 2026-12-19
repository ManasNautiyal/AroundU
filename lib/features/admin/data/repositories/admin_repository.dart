import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/services/storage_service.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/utils/scoped_realtime_stream.dart';

final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  return AdminRepository(
    storageService: ref.watch(storageServiceProvider),
  );
});

class AdminStats {
  final int totalUsers;
  final int totalReports;
  final int activeProximityRooms;
  final int totalMatches;

  const AdminStats({
    required this.totalUsers,
    required this.totalReports,
    required this.activeProximityRooms,
    required this.totalMatches,
  });
}

class AdminDocSnapshot {
  final String id;
  final Map<String, dynamic> _data;
  const AdminDocSnapshot(this.id, this._data);
  Map<String, dynamic> data() => _data;
}

class AdminQuerySnapshot {
  final List<AdminDocSnapshot> docs;
  const AdminQuerySnapshot(this.docs);
}

/// Parsed representation of a report's reason, submission source, and user explanation.
class ParsedReportDetails {
  final String reason;
  final String? sourceLabel;
  final String? matchId;
  final String explanation;
  final String rawDetails;

  const ParsedReportDetails({
    required this.reason,
    required this.explanation,
    required this.rawDetails,
    this.sourceLabel,
    this.matchId,
  });

  bool get hasExplanation => explanation.trim().isNotEmpty;

  factory ParsedReportDetails.fromMap(Map<String, dynamic> data) {
    final rawReason = (data['reason'] ?? '').toString().trim();
    final rawDetails = (data['details'] ??
            data['explanation'] ??
            data['description'] ??
            data['comment'] ??
            '')
        .toString()
        .trim();

    final reason = rawReason.isNotEmpty ? rawReason : 'No reason provided';

    if (rawDetails.isEmpty) {
      return ParsedReportDetails(
        reason: reason,
        explanation: '',
        rawDetails: '',
      );
    }

    final sepIdx = rawDetails.indexOf(' | ');
    if (sepIdx != -1) {
      final prefix = rawDetails.substring(0, sepIdx).trim();
      final suffix = rawDetails.substring(sepIdx + 3).trim();
      final parsedSource = _parseSourcePrefix(prefix);
      if (parsedSource != null) {
        return ParsedReportDetails(
          reason: reason,
          sourceLabel: parsedSource.label,
          matchId: parsedSource.matchId,
          explanation: suffix,
          rawDetails: rawDetails,
        );
      }
      return ParsedReportDetails(
        reason: reason,
        explanation: rawDetails,
        rawDetails: rawDetails,
      );
    }

    final standaloneSource = _parseSourcePrefix(rawDetails);
    if (standaloneSource != null) {
      return ParsedReportDetails(
        reason: reason,
        sourceLabel: standaloneSource.label,
        matchId: standaloneSource.matchId,
        explanation: '',
        rawDetails: rawDetails,
      );
    }

    return ParsedReportDetails(
      reason: reason,
      explanation: rawDetails,
      rawDetails: rawDetails,
    );
  }

  static ({String label, String? matchId})? _parseSourcePrefix(String raw) {
    final clean = raw.trim();
    final lower = clean.toLowerCase();
    if (lower == 'profile report') {
      return (label: 'Profile', matchId: null);
    }
    if (lower == 'reel report') {
      return (label: 'Discovery Reel', matchId: null);
    }
    if (lower == 'chat report') {
      return (label: 'Chat', matchId: null);
    }
    if (lower.startsWith('chat report:')) {
      final matchId = clean.substring(clean.indexOf(':') + 1).trim();
      return (
        label: 'Chat',
        matchId: matchId.isEmpty ? null : matchId,
      );
    }
    if (lower.endsWith(' report') || lower.endsWith('_test')) {
      return (label: clean, matchId: null);
    }
    return null;
  }
}

/// Complete user profile view model for the Admin Portal (preserves DB fields
/// and moderation metadata without hiding details from administrators).
class AdminUserProfile {
  final String uid;
  final String name;
  final String? email;
  final String bio;
  final int? age;
  final String? gender;
  final String profilePicture;
  final List<String> posts;
  final int likesCount;
  final bool isProfileCompleted;
  final bool isGhostMode;
  final bool isBanned;
  final bool isDeleted;
  final bool isAdmin;
  final bool isEmailVerified;
  final DateTime? createdAt;

  const AdminUserProfile({
    required this.uid,
    required this.name,
    this.email,
    this.bio = '',
    this.age,
    this.gender,
    this.profilePicture = '',
    this.posts = const [],
    this.likesCount = 0,
    this.isProfileCompleted = false,
    this.isGhostMode = false,
    this.isBanned = false,
    this.isDeleted = false,
    this.isAdmin = false,
    this.isEmailVerified = false,
    this.createdAt,
  });

  String get displayName {
    if (name.trim().isNotEmpty) return name.trim();
    if (isDeleted) return 'Deleted User';
    return 'Unnamed User';
  }

  List<String> get allPhotos => [
        if (profilePicture.isNotEmpty) profilePicture,
        ...posts,
      ];

  AdminUserProfile copyWith({
    bool? isBanned,
    bool? isDeleted,
    bool? isEmailVerified,
    bool? isGhostMode,
  }) {
    return AdminUserProfile(
      uid: uid,
      name: name,
      email: email,
      bio: bio,
      age: age,
      gender: gender,
      profilePicture: profilePicture,
      posts: posts,
      likesCount: likesCount,
      isProfileCompleted: isProfileCompleted,
      isGhostMode: isGhostMode ?? this.isGhostMode,
      isBanned: isBanned ?? this.isBanned,
      isDeleted: isDeleted ?? this.isDeleted,
      isAdmin: isAdmin,
      isEmailVerified: isEmailVerified ?? this.isEmailVerified,
      createdAt: createdAt,
    );
  }

  factory AdminUserProfile.fromMap(
    Map<String, dynamic> map, {
    String fallbackUid = '',
  }) {
    final uid = (map['id'] ?? map['uid'] ?? fallbackUid).toString().trim();
    final rawName = ((map['name'] ??
            map['displayName'] ??
            map['username'] ??
            map['fullName']) as dynamic)
        ?.toString()
        .trim() ??
        '';

    final rawEmail = map['email']?.toString().trim() ?? '';
    final email = rawEmail.isEmpty ? null : rawEmail;

    final rawBio = (map['bio'] ?? map['about'] ?? '').toString().trim();

    final rawAge = map['age'];
    final age = rawAge is int
        ? rawAge
        : (rawAge is num
            ? rawAge.toInt()
            : (rawAge is String ? int.tryParse(rawAge) : null));

    final rawGender = map['gender']?.toString().trim() ?? '';
    final gender = rawGender.isEmpty ? null : rawGender;

    final hasExplicitPfp =
        map.containsKey('profile_picture') || map.containsKey('profilePicture');
    final explicitPfp = hasExplicitPfp
        ? (map['profile_picture'] ?? map['profilePicture'])?.toString().trim()
        : null;

    final rawPhotosList = map['photos'] ?? map['profilePictures'];
    List<String> rawSlots = [];
    if (rawPhotosList is List) {
      rawSlots = rawPhotosList.map((e) => (e?.toString() ?? '').trim()).toList();
    }

    final pfp = hasExplicitPfp
        ? (explicitPfp ?? '')
        : (rawSlots.isNotEmpty ? rawSlots.first : '');

    List<String> posts = const [];
    if (map['posts'] is List) {
      posts = (map['posts'] as List)
          .map((e) => (e?.toString() ?? '').trim())
          .where((s) => s.isNotEmpty && (pfp.isEmpty || s != pfp))
          .toList();
    } else if (rawSlots.isNotEmpty) {
      final Iterable<String> candidates;
      if (hasExplicitPfp) {
        if (pfp.isEmpty) {
          candidates =
              rawSlots.first.isEmpty ? rawSlots.skip(1) : rawSlots;
        } else {
          candidates = rawSlots.first == pfp ? rawSlots.skip(1) : rawSlots;
        }
      } else {
        candidates = rawSlots.skip(1);
      }
      posts = candidates
          .where((s) => s.isNotEmpty && (pfp.isEmpty || s != pfp))
          .toList();
    }

    final rawLikes = map['likes_count'] ?? map['likesCount'];
    final likesCount = rawLikes is num ? rawLikes.toInt() : 0;

    final isBanned = map['is_banned'] == true || map['isBanned'] == true;
    final isDeleted = map['is_deleted'] == true ||
        map['isDeleted'] == true ||
        rawName == 'Deleted User' ||
        rawName == '[Deleted Account]';

    return AdminUserProfile(
      uid: uid,
      name: rawName,
      email: email,
      bio: rawBio,
      age: age,
      gender: gender,
      profilePicture: pfp,
      posts: posts,
      likesCount: likesCount,
      isProfileCompleted: map['is_profile_completed'] == true ||
          map['isProfileCompleted'] == true,
      isGhostMode:
          map['is_ghost_mode'] == true || map['isGhostMode'] == true,
      isBanned: isBanned,
      isDeleted: isDeleted,
      isAdmin: map['is_admin'] == true || map['isAdmin'] == true,
      isEmailVerified:
          map['is_email_verified'] == true || map['isVerified'] == true,
      createdAt: tryParseLocalDateTime(map['created_at'] ?? map['createdAt']),
    );
  }
}

class AdminRepository {
  static const String adminUserSelectColumns =
      'id, name, email, bio, age, gender, photos, '
      'profile_picture, likes_count, is_profile_completed, '
      'is_ghost_mode, is_banned, is_deleted, is_admin, '
      'is_email_verified, created_at';

  final SupabaseClient _client;
  final StorageService _storageService;
  final _adminChangedController = StreamController<void>.broadcast();

  AdminRepository({
    SupabaseClient? client,
    StorageService? storageService,
  })  : _client = client ?? SupabaseConfig.client,
        _storageService = storageService ?? StorageService(client: client);

  /// Checks if an error is an authentication/permission error.
  bool _isAuthOrPermissionError(Object error) {
    if (error is PostgrestException) {
      // 42501 = permission denied (function requires authenticated role)
      // 401 = unauthorized (invalid/missing auth token)
      // P0001 = requesting_user_id mismatch (custom error code from our RPC)
      return error.code == '42501' ||
          error.code == '401' ||
          error.code == 'P0001' ||
          error.message.toLowerCase().contains('unauthorized') ||
          error.message.toLowerCase().contains('permission denied') ||
          error.message.toLowerCase().contains('requesting_user_id mismatch');
    }
    final msg = error.toString().toLowerCase();
    return msg.contains('unauthorized') ||
        msg.contains('permission denied') ||
        msg.contains('requesting_user_id mismatch') ||
        msg.contains('42501') ||
        msg.contains('401');
  }

  void _notifyAdminChanged() {
    if (!_adminChangedController.isClosed) {
      _adminChangedController.add(null);
    }
  }

  /// Check whether the currently signed-in user has server-verified admin privileges.
  Future<bool> checkIsAdmin(String uid, {String? email}) async {
    if (uid.trim().isEmpty) return false;

    try {
      final rpcRes = await _client.rpc('is_admin_user');
      if (rpcRes is bool) {
        return rpcRes;
      }
    } catch (rpcErr) {
      if (!SupabaseConfig.isMissingRpcError(rpcErr)) {
        return false;
      }
    }

    try {
      final userDoc = await _client
          .from('users')
          .select('is_admin, is_banned, is_deleted')
          .eq('id', uid)
          .maybeSingle();

      return userDoc != null &&
          userDoc['is_admin'] == true &&
          userDoc['is_banned'] != true &&
          userDoc['is_deleted'] != true;
    } catch (_) {
      return false;
    }
  }

  /// Efficiently aggregate core statistics for the admin dashboard.
  Future<AdminStats> fetchStats() async {
    try {
      final results = await Future.wait([
        _client.from('users').select('id').count(CountOption.estimated),
        _client
            .from('reports')
            .select('id')
            .eq('status', 'pending')
            .count(CountOption.exact),
        _client
            .from('proximity_rooms')
            .select('id')
            .count(CountOption.estimated),
        _client.from('matches').select('id').count(CountOption.estimated),
      ]);

      return AdminStats(
        totalUsers: results[0].count,
        totalReports: results[1].count,
        activeProximityRooms: results[2].count,
        totalMatches: results[3].count,
      );
    } catch (e) {
      return const AdminStats(
        totalUsers: 0,
        totalReports: 0,
        activeProximityRooms: 0,
        totalMatches: 0,
      );
    }
  }

  /// Batch-fetches full user profile rows for admin inspection, falling back to
  /// `get_profiles_summary` RPC if direct table select fails or returns empty.
  Future<Map<String, Map<String, dynamic>>> fetchUsersByIds(
    Iterable<String> userIds,
  ) async {
    final uniqueIds = userIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (uniqueIds.isEmpty) return const {};

    final result = <String, Map<String, dynamic>>{};
    const chunkSize = 100;

    for (var i = 0; i < uniqueIds.length; i += chunkSize) {
      final chunk = uniqueIds.sublist(
        i,
        (i + chunkSize).clamp(0, uniqueIds.length),
      );
      bool directFailed = false;
      int directHits = 0;
      try {
        final rows = await _client
            .from('users')
            .select(adminUserSelectColumns)
            .inFilter('id', chunk);
        for (final row in rows) {
          final map = Map<String, dynamic>.from(row);
          final id = map['id']?.toString().trim() ?? '';
          if (id.isNotEmpty) {
            result[id] = map;
            directHits++;
          }
        }
      } catch (e) {
        directFailed = true;
        appLog('[AdminRepository] fetchUsersByIds direct lookup warning: $e');
      }

      if (directFailed || directHits == 0) {
        final uuidChunk = chunk.where(isValidUuid).toList();
        if (uuidChunk.isNotEmpty) {
          try {
            final rpcRows = await _client.rpc(
              'get_profiles_summary',
              params: {'p_user_ids': uuidChunk},
            );
            if (rpcRows is List) {
              for (final row in rpcRows) {
                if (row is Map) {
                  final map = Map<String, dynamic>.from(row);
                  final id = map['id']?.toString().trim() ?? '';
                  if (id.isNotEmpty) {
                    result[id] = map;
                  }
                }
              }
            }
          } catch (rpcErr) {
            // Handle auth/permission errors gracefully - these are expected in some
            // environments (e.g., service role, unauthenticated admin access)
            if (!_isAuthOrPermissionError(rpcErr)) {
              appLog(
                '[AdminRepository] fetchUsersByIds RPC fallback warning: $rpcErr',
              );
            } else {
              appLog(
                '[AdminRepository] fetchUsersByIds RPC auth/permission error (expected in some cases): $rpcErr',
              );
            }
          }
        }
      }
    }

    return result;
  }

  /// Fetches a single user profile for admin inspection.
  Future<AdminUserProfile?> fetchUserProfile(String uid) async {
    final cleanUid = uid.trim();
    if (cleanUid.isEmpty) return null;

    final usersMap = await fetchUsersByIds([cleanUid]);
    final row = usersMap[cleanUid];
    if (row == null) return null;
    return AdminUserProfile.fromMap(row, fallbackUid: cleanUid);
  }

  /// Stream recent reports submitted by users (paginated snapshot + scoped refresh),
  /// hydrated with reporter and reported user profile records.
  Stream<AdminQuerySnapshot> streamReports({int limit = 50}) {
    return scopedRealtimeListStream<AdminDocSnapshot>(
      client: _client,
      channelName: 'admin-reports-stream',
      changeListeners: const [RealtimeFilterSpec(table: 'reports')],
      localChangeTrigger: _adminChangedController.stream,
      fetchSnapshot: () async {
        final rawRows = await _client
            .from('reports')
            .select(
              'id, reporter_id, reported_user_id, reason, details, status, created_at',
            )
            .neq('status', 'dismissed')
            .order('created_at', ascending: false)
            .limit(limit);
        final rows = rawRows.where((row) {
          final status = row['status']?.toString().trim().toLowerCase() ?? '';
          return status != 'dismissed';
        }).toList();

        final reportMaps =
            rows.map((r) => Map<String, dynamic>.from(r)).toList();

        final userIds = <String>{};
        for (final report in reportMaps) {
          final reportedId = (report['reported_user_id'] ??
                  report['reportedUserId'] ??
                  report['targetUserId'] ??
                  '')
              .toString()
              .trim();
          final reporterId =
              (report['reporter_id'] ?? report['reporterId'] ?? '')
                  .toString()
                  .trim();
          if (reportedId.isNotEmpty) userIds.add(reportedId);
          if (reporterId.isNotEmpty) userIds.add(reporterId);
        }

        Map<String, Map<String, dynamic>> usersById = const {};
        if (userIds.isNotEmpty) {
          try {
            usersById = await fetchUsersByIds(userIds);
          } catch (e) {
            appLog('[AdminRepository] streamReports user hydration warning: $e');
          }
        }

        return reportMaps.map((r) {
          final reportedId = (r['reported_user_id'] ??
                  r['reportedUserId'] ??
                  r['targetUserId'] ??
                  '')
              .toString()
              .trim();
          final reporterId =
              (r['reporter_id'] ?? r['reporterId'] ?? '').toString().trim();

          final enriched = Map<String, dynamic>.from(r);
          if (reportedId.isNotEmpty && usersById.containsKey(reportedId)) {
            enriched['reported_user'] = usersById[reportedId];
          }
          if (reporterId.isNotEmpty && usersById.containsKey(reporterId)) {
            enriched['reporter_user'] = usersById[reporterId];
          }
          return AdminDocSnapshot(
            enriched['id']?.toString() ?? '',
            enriched,
          );
        }).toList();
      },
    ).map((docs) => AdminQuerySnapshot(docs));
  }

  /// Stream users list for moderation and search without subscribing to global `users` WAL events.
  Stream<AdminQuerySnapshot> streamUsers({int limit = 100}) {
    return lifecyclePollingStream<AdminQuerySnapshot>(
      interval: const Duration(seconds: 60),
      refreshTrigger: _adminChangedController.stream,
      onErrorValue: () => const AdminQuerySnapshot([]),
      fetch: () async {
        final rows = await _client
            .from('users')
            .select(adminUserSelectColumns)
            .order('created_at', ascending: false)
            .limit(limit);
        return AdminQuerySnapshot(
          rows
              .map((r) => AdminDocSnapshot(
                    r['id']?.toString() ?? '',
                    Map<String, dynamic>.from(r),
                  ))
              .toList(),
        );
      },
    );
  }

  /// Stream active proximity rooms without opening an unbounded global stream.
  Stream<AdminQuerySnapshot> streamProximityRooms({int limit = 50}) {
    return lifecyclePollingStream<AdminQuerySnapshot>(
      interval: const Duration(seconds: 60),
      refreshTrigger: _adminChangedController.stream,
      onErrorValue: () => const AdminQuerySnapshot([]),
      fetch: () async {
        final rows = await _client
            .from('proximity_rooms')
            .select('id, creator_id, title, topic, is_global, radius_in_meters, created_at')
            .order('created_at', ascending: false)
            .limit(limit);
        final roomMaps =
            rows.map((r) => Map<String, dynamic>.from(r)).toList();

        final creatorIds = roomMaps
            .map((r) => (r['creator_id'] ?? r['creatorId'] ?? '').toString().trim())
            .where((id) => id.isNotEmpty)
            .toSet();

        Map<String, Map<String, dynamic>> creatorsById = const {};
        if (creatorIds.isNotEmpty) {
          try {
            creatorsById = await fetchUsersByIds(creatorIds);
          } catch (e) {
            appLog('[AdminRepository] streamProximityRooms creator hydration warning: $e');
          }
        }

        return AdminQuerySnapshot(
          roomMaps.map((r) {
            final creatorId =
                (r['creator_id'] ?? r['creatorId'] ?? '').toString().trim();
            final enriched = Map<String, dynamic>.from(r);
            if (creatorId.isNotEmpty && creatorsById.containsKey(creatorId)) {
              enriched['creator_user'] = creatorsById[creatorId];
            }
            return AdminDocSnapshot(
              enriched['id']?.toString() ?? '',
              enriched,
            );
          }).toList(),
        );
      },
    );
  }

  /// Invokes `admin-moderation` Edge Function and returns `true` when handled.
  /// Returns `false` ONLY when the Edge Function is missing/not deployed (404),
  /// rethrowing authorization, validation, or server errors so audit logging and
  /// auth session revocation are never silently bypassed.
  Future<bool> _tryInvokeModeration(Map<String, dynamic> body) async {
    try {
      final res = await _client.functions.invoke(
        'admin-moderation',
        body: body,
      );
      if (res.status >= 200 && res.status < 300) {
        return true;
      }
      if (res.status == 404) {
        return false;
      }
      throw Exception('Moderation request failed (status ${res.status}).');
    } catch (e) {
      if (SupabaseConfig.isMissingEdgeFunctionError(e)) {
        return false;
      }
      appLog('[AdminRepository] admin-moderation error (${body['action']}): $e');
      rethrow;
    }
  }

  /// Ban or unban a user across Auth sessions & DB via privileged Edge Function,
  /// falling back to RLS-protected table update only if the function is not deployed yet.
  Future<void> setBanStatus(String uid, bool isBanned) async {
    try {
      final handled = await _tryInvokeModeration({
        'action': 'set_ban_status',
        'targetUserId': uid,
        'isBanned': isBanned,
      });
      if (handled) {
        _notifyAdminChanged();
        return;
      }

      await _client.from('users').update({
        'is_banned': isBanned,
        'is_ghost_mode': isBanned,
        'updated_at': nowUtcIsoString(),
      }).eq('id', uid);
      _notifyAdminChanged();
    } catch (e) {
      appLog('[AdminRepository] setBanStatus error: $e');
      rethrow;
    }
  }

  /// Verify or revoke verification badge for a user.
  Future<void> setVerificationStatus(String uid, bool isVerified) async {
    try {
      final handled = await _tryInvokeModeration({
        'action': 'set_verification_status',
        'targetUserId': uid,
        'isVerified': isVerified,
      });
      if (handled) {
        _notifyAdminChanged();
        return;
      }

      await _client.from('users').update({
        'is_email_verified': isVerified,
        'updated_at': nowUtcIsoString(),
      }).eq('id', uid);
      _notifyAdminChanged();
    } catch (e) {
      appLog('[AdminRepository] setVerificationStatus error: $e');
      rethrow;
    }
  }

  /// Update the status of a user report.
  Future<void> updateReportStatus(String reportId, String status) async {
    try {
      final handled = await _tryInvokeModeration({
        'action': 'update_report_status',
        'reportId': reportId,
        'status': status,
      });
      if (handled) {
        _notifyAdminChanged();
        return;
      }

      await _client.from('reports').update({
        'status': status,
      }).eq('id', reportId);
      _notifyAdminChanged();
    } catch (e) {
      appLog('[AdminRepository] updateReportStatus error: $e');
      rethrow;
    }
  }

  /// Delete a reported proximity room (cleaning up room R2 media and audit logging).
  Future<void> deleteProximityRoom(String roomId) async {
    try {
      await _storageService.deleteRoomR2Media(roomId);
    } catch (_) {}

    final handled = await _tryInvokeModeration({
      'action': 'delete_proximity_room',
      'roomId': roomId,
    });
    if (!handled) {
      await _client.from('proximity_rooms').delete().eq('id', roomId);
    }
    _notifyAdminChanged();
  }
}


