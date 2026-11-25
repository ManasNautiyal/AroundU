import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/config/supabase_config.dart';

final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  return AdminRepository();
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

  AdminRepository({SupabaseClient? client})
      : _client = client ?? SupabaseConfig.client;

  /// Verified super-admin developer/owner emails with permanent access.
  static const List<String> superAdminEmails = [
    'manasnautiyal2@gmail.com',
  ];

  /// Check whether the currently signed-in user has admin privileges.
  Future<bool> checkIsAdmin(String uid, {String? email}) async {
    if (uid.isEmpty) return false;

    // 1. Explicit platform owner / super-admin email check
    if (email != null && email.trim().isNotEmpty) {
      if (superAdminEmails.contains(email.trim().toLowerCase())) {
        return true;
      }
    }

    try {
      // 2. Check user's is_admin flag in public.users
      final userDoc = await _client
          .from('users')
          .select('is_admin')
          .eq('id', uid)
          .maybeSingle();

      if (userDoc != null && userDoc['is_admin'] == true) {
        return true;
      }

      return false;
    } catch (_) {
      return false;
    }
  }

  /// Efficiently aggregate core statistics for the admin dashboard.
  Future<AdminStats> fetchStats() async {
    try {
      final results = await Future.wait([
        _client.from('users').select().count(CountOption.exact),
        _client
            .from('reports')
            .select()
            .eq('status', 'pending')
            .count(CountOption.exact),
        _client.from('proximity_rooms').select().count(CountOption.exact),
        _client.from('matches').select().count(CountOption.exact),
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

  /// Stream recent reports submitted by users.
  Stream<AdminQuerySnapshot> streamReports({int limit = 50}) {
    return _client
        .from('reports')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .limit(limit)
        .map((rows) => AdminQuerySnapshot(
              rows
                  .map((r) => AdminDocSnapshot(
                        r['id']?.toString() ?? '',
                        Map<String, dynamic>.from(r),
                      ))
                  .toList(),
            ))
        .handleError((_) => const AdminQuerySnapshot([]));
  }

  /// Stream users list for moderation and search.
  Stream<AdminQuerySnapshot> streamUsers({int limit = 100}) {
    return _client
        .from('users')
        .stream(primaryKey: ['id'])
        .limit(limit)
        .map((rows) => AdminQuerySnapshot(
              rows
                  .map((r) => AdminDocSnapshot(
                        r['id']?.toString() ?? '',
                        Map<String, dynamic>.from(r),
                      ))
                  .toList(),
            ))
        .handleError((_) => const AdminQuerySnapshot([]));
  }

  /// Stream active proximity rooms.
  Stream<AdminQuerySnapshot> streamProximityRooms({int limit = 50}) {
    return _client
        .from('proximity_rooms')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .limit(limit)
        .map((rows) => AdminQuerySnapshot(
              rows
                  .map((r) => AdminDocSnapshot(
                        r['id']?.toString() ?? '',
                        Map<String, dynamic>.from(r),
                      ))
                  .toList(),
            ))
        .handleError((_) => const AdminQuerySnapshot([]));
  }

  /// Ban or unban a user (sets both is_banned and is_deleted flags).
  Future<void> setBanStatus(String uid, bool isBanned) async {
    await _client.from('users').update({
      'is_banned': isBanned,
      'is_deleted': isBanned,
      'is_ghost_mode': isBanned,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', uid);
  }

  /// Verify or revoke verification badge for a user.
  Future<void> setVerificationStatus(String uid, bool isVerified) async {
    try {
      await _client.from('users').update({
        'is_email_verified': isVerified,
        'updated_at': DateTime.now().toIso8601String(),
      }).eq('id', uid);
    } catch (e) {
      debugPrint('[AdminRepository] setVerificationStatus error: $e');
      rethrow;
    }
  }

  /// Update the status of a user report.
  Future<void> updateReportStatus(String reportId, String status) async {
    try {
      await _client.from('reports').update({
        'status': status,
      }).eq('id', reportId);
    } catch (e) {
      debugPrint('[AdminRepository] updateReportStatus error: $e');
      rethrow;
    }
  }

  /// Delete a reported proximity room.
  Future<void> deleteProximityRoom(String roomId) async {
    await _client.from('proximity_rooms').delete().eq('id', roomId);
  }
}
