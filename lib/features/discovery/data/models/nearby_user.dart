import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents a user profile in AroundU.
class UserModel {
  final String uid;
  final String name;
  final String bio;
  final List<String> profilePictures;
  final bool isGhostMode;
  final DateTime lastActive;
  final Map<String, dynamic>? location; // Contains 'geopoint' and 'geohash'
  final int likesCount;
  final String? email;
  final String? authProvider;
  final bool isDeleted;

  UserModel({
    required this.uid,
    required this.name,
    required this.bio,
    required this.profilePictures,
    required this.isGhostMode,
    required this.lastActive,
    this.location,
    this.likesCount = 0,
    this.email,
    this.authProvider,
    this.isDeleted = false,
  });

  factory UserModel.fromMap(Map<String, dynamic> map, String uid) {
    final rawName = ((map['name'] ??
            map['displayName'] ??
            map['username'] ??
            map['fullName']) as dynamic)?.toString().trim() ??
        '';
    final isExplicitDeleted = map['isDeleted'] == true ||
        rawName == 'Deleted User' ||
        rawName == '[Deleted Account]';

    final rawBio = (map['bio'] ?? map['about'] ?? '') as dynamic;
    final bioStr = rawBio?.toString() ?? '';

    List<String> pics = [];
    final rawPics = map['profilePictures'];
    if (rawPics is List) {
      pics = rawPics
          .map((e) => e?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .toList();
    } else if (map['photoURL'] != null &&
        map['photoURL'].toString().isNotEmpty) {
      pics = [map['photoURL'].toString()];
    }

    return UserModel(
      uid: uid,
      name: isExplicitDeleted ? 'Deleted User' : rawName,
      bio: bioStr,
      profilePictures: isExplicitDeleted ? const [] : pics,
      isGhostMode: map['isGhostMode'] == true,
      lastActive: () {
        final la = map['lastActive'];
        if (la is Timestamp) return la.toDate();
        if (la is String) return DateTime.tryParse(la) ?? DateTime.now();
        if (la is int) return DateTime.fromMillisecondsSinceEpoch(la);
        return DateTime.now();
      }(),
      location: () {
        final loc = map['location'];
        if (loc is Map<String, dynamic>) return loc;
        if (loc is Map) return Map<String, dynamic>.from(loc);
        if (loc is GeoPoint) return {'geopoint': loc};
        return null;
      }(),
      likesCount: (map['likesCount'] is num)
          ? (map['likesCount'] as num).toInt()
          : 0,
      email: map['email']?.toString(),
      authProvider: map['authProvider']?.toString(),
      isDeleted: isExplicitDeleted,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': isDeleted ? 'Deleted User' : name,
      'bio': bio,
      'profilePictures': isDeleted ? [] : profilePictures,
      'isGhostMode': isGhostMode,
      'lastActive': Timestamp.fromDate(lastActive),
      if (location != null && !isDeleted) 'location': location,
      'likesCount': likesCount,
      // Note: Sensitive PII (email, authProvider) is stored strictly in the
      // private subcollection (/users/{uid}/private/account) per SEC-02 to prevent public harvesting.
      'isDeleted': isDeleted,
    };
  }

  /// Whether this account has been deleted/scrubbed.
  bool get isAccountDeleted =>
      isDeleted || name == 'Deleted User' || name == '[Deleted Account]';

  /// Safe display name, returning 'Deleted User' if scrubbed.
  String get displayName => isAccountDeleted ? 'Deleted User' : name;

  /// The main profile avatar image URL (or base64). Returns '' if deleted or not set.
  String get profilePicture =>
      (!isAccountDeleted &&
              profilePictures.isNotEmpty &&
              profilePictures[0].trim().isNotEmpty)
          ? profilePictures[0]
          : '';

  /// Secondary post images (slots 1 to 5).
  List<String> get posts {
    if (profilePictures.length <= 1) return const [];
    return profilePictures
        .sublist(1)
        .where((p) => p.trim().isNotEmpty)
        .toList();
  }
}

/// Represents a discovered nearby user with distance calculation.
class NearbyUser {
  final UserModel user;
  final double distanceInMeters;

  NearbyUser({required this.user, required this.distanceInMeters});

  /// Fuzzed distance string for privacy and safety to prevent stalking.
  String get fuzzedDistance {
    if (distanceInMeters <= 50) {
      return "Within 50m";
    } else if (distanceInMeters <= 100) {
      return "Within 100m";
    } else if (distanceInMeters <= 200) {
      return "Within 200m";
    } else if (distanceInMeters <= 300) {
      return "Within 300m";
    } else if (distanceInMeters <= 500) {
      return "Within 500m";
    } else if (distanceInMeters <= 750) {
      return "Within 750m";
    } else if (distanceInMeters <= 1000) {
      return "Within 1km";
    }
    return "Nearby";
  }
}
