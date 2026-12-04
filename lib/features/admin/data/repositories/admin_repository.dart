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

class AdminRepository {
  final SupabaseClient _client;
  final StorageService _storageService;
  final _adminChangedController = StreamController<void>.broadcast();

  AdminRepository({
    SupabaseClient? client,
    StorageService? storageService,
  })  : _client = client ?? SupabaseConfig.client,
        _storageService = storageService ?? StorageService(client: client);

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

  /// Stream recent reports submitted by users (paginated snapshot + scoped refresh).
  Stream<AdminQuerySnapshot> streamReports({int limit = 50}) {
    return scopedRealtimeListStream<AdminDocSnapshot>(
      client: _client,
      channelName: 'admin-reports-stream',
      changeListeners: const [RealtimeFilterSpec(table: 'reports')],
      localChangeTrigger: _adminChangedController.stream,
      fetchSnapshot: () async {
        final rows = await _client
            .from('reports')
            .select('id, reporter_id, reported_user_id, reason, details, status, created_at')
            .order('created_at', ascending: false)
            .limit(limit);
        return rows
            .map((r) => AdminDocSnapshot(
                  r['id']?.toString() ?? '',
                  Map<String, dynamic>.from(r),
                ))
            .toList();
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
            .select(
              'id, name, email, bio, age, gender, profile_picture, '
              'is_profile_completed, is_ghost_mode, is_banned, is_deleted, '
              'is_admin, is_email_verified, last_active, created_at',
            )
            .order('last_active', ascending: false)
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
