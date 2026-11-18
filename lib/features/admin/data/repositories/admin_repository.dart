import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  return AdminRepository(FirebaseFirestore.instance);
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

class AdminRepository {
  final FirebaseFirestore _firestore;

  AdminRepository(this._firestore);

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
      // 2. Check Firebase Auth custom claims (SEC-C10)
      final authUser = FirebaseAuth.instance.currentUser;
      if (authUser != null && authUser.uid == uid) {
        final tokenResult = await authUser.getIdTokenResult();
        if (tokenResult.claims?['admin'] == true) {
          return true;
        }
      }

      // 3. Check dedicated secure /admins/{uid} collection (writable only by backend)
      final adminDoc = await _firestore.collection('admins').doc(uid).get();
      if (adminDoc.exists && adminDoc.data()?['active'] != false) {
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
        _firestore.collection('users').count().get(),
        _firestore.collection('reports').count().get(),
        _firestore.collection('proximity_rooms').count().get(),
        _firestore.collection('matches').count().get(),
      ]);

      return AdminStats(
        totalUsers: results[0].count ?? 0,
        totalReports: results[1].count ?? 0,
        activeProximityRooms: results[2].count ?? 0,
        totalMatches: results[3].count ?? 0,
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
  Stream<QuerySnapshot<Map<String, dynamic>>> streamReports({int limit = 50}) {
    return _firestore
        .collection('reports')
        .orderBy('timestamp', descending: true)
        .limit(limit)
        .snapshots();
  }

  /// Stream users list for moderation and search.
  Stream<QuerySnapshot<Map<String, dynamic>>> streamUsers({int limit = 100}) {
    return _firestore
        .collection('users')
        .limit(limit)
        .snapshots();
  }

  /// Stream active proximity rooms.
  Stream<QuerySnapshot<Map<String, dynamic>>> streamProximityRooms({int limit = 50}) {
    return _firestore
        .collection('proximity_rooms')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots();
  }

  /// Ban or unban a user.
  Future<void> setBanStatus(String uid, bool isBanned) async {
    await _firestore.collection('users').doc(uid).update({
      'isBanned': isBanned,
      'bannedAt': isBanned ? FieldValue.serverTimestamp() : FieldValue.delete(),
    });
  }

  /// Verify or revoke verification badge for a user.
  Future<void> setVerificationStatus(String uid, bool isVerified) async {
    await _firestore.collection('users').doc(uid).update({
      'isVerified': isVerified,
    });
  }

  /// Update the status of a user report (e.g. 'dismissed', 'resolved').
  Future<void> updateReportStatus(String reportId, String status) async {
    await _firestore.collection('reports').doc(reportId).update({
      'status': status,
      'reviewedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Delete a reported proximity room violating community guidelines.
  Future<void> deleteProximityRoom(String roomId) async {
    await _firestore.collection('proximity_rooms').doc(roomId).delete();
  }
}
