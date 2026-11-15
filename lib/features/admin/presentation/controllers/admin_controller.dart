import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../data/repositories/admin_repository.dart';

/// Provider to verify if the currently signed in user has admin permissions.
final isAdminProvider = FutureProvider<bool>((ref) async {
  final user = ref.watch(authStateChangesProvider).value;
  if (user == null) return false;

  final adminRepo = ref.watch(adminRepositoryProvider);
  return await adminRepo.checkIsAdmin(user.uid, email: user.email);
});

/// Fetches overview stats for the admin dashboard.
final adminStatsProvider = FutureProvider.autoDispose<AdminStats>((ref) async {
  final adminRepo = ref.watch(adminRepositoryProvider);
  return await adminRepo.fetchStats();
});

/// Real-time stream of reported accounts and content.
final adminReportsStreamProvider =
    StreamProvider.autoDispose<QuerySnapshot<Map<String, dynamic>>>((ref) {
  final adminRepo = ref.watch(adminRepositoryProvider);
  return adminRepo.streamReports();
});

/// Real-time stream of users for user management.
final adminUsersStreamProvider =
    StreamProvider.autoDispose<QuerySnapshot<Map<String, dynamic>>>((ref) {
  final adminRepo = ref.watch(adminRepositoryProvider);
  return adminRepo.streamUsers();
});

/// Real-time stream of proximity rooms for community oversight.
final adminProximityRoomsStreamProvider =
    StreamProvider.autoDispose<QuerySnapshot<Map<String, dynamic>>>((ref) {
  final adminRepo = ref.watch(adminRepositoryProvider);
  return adminRepo.streamProximityRooms();
});
