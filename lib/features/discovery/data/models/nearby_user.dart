import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents a user profile in AroundU.
class UserModel {
  final String uid;
  final String name;
  final String bio;
  final List<String> profilePictures;
  final String? _rawProfilePicture;
  final List<String>? _rawPosts;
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
    String? profilePicture,
    List<String>? posts,
    required this.isGhostMode,
    required this.lastActive,
    this.location,
    this.likesCount = 0,
    this.email,
    this.authProvider,
    this.isDeleted = false,
  })  : _rawProfilePicture = profilePicture,
        _rawPosts = posts;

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
    var bioStr = rawBio?.toString() ?? '';
    final lowerBio = bioStr.trim().toLowerCase();
    if (lowerBio == 'hey there! i am using aroundu.' ||
        lowerBio == 'hey there! i am using aroundu' ||
        lowerBio == 'hey there i am using aroundu.' ||
        lowerBio == 'hey there i am using aroundu') {
      bioStr = '';
    }

    // Check for explicit 'profilePicture' and 'posts' fields (separated schema)
    final hasExplicitPfp = map.containsKey('profilePicture');
    final explicitPfp =
        hasExplicitPfp ? map['profilePicture']?.toString() : null;

    final hasExplicitPosts = map.containsKey('posts');
    final explicitPosts = (hasExplicitPosts && map['posts'] is List)
        ? (map['posts'] as List)
            .map((e) => e?.toString() ?? '')
            .where((s) => s.trim().isNotEmpty)
            .toList()
        : null;

    List<String> pics = [];
    final rawPics = map['profilePictures'];
    if (rawPics is List) {
      pics = rawPics
          .map((e) => e?.toString() ?? '')
          .toList(); // Preserve all entries including potential empty string at index 0
    } else if (map['photoURL'] != null &&
        map['photoURL'].toString().isNotEmpty) {
      pics = [map['photoURL'].toString()];
    }

    // Keep pics synchronized with explicit fields if present
    if (hasExplicitPfp || hasExplicitPosts) {
      final pfp = explicitPfp ?? (pics.isNotEmpty ? pics[0] : '');
      final postList = explicitPosts ??
          (pics.length > 1
              ? pics.sublist(1).where((s) => s.trim().isNotEmpty).toList()
              : <String>[]);
      pics = [pfp, ...postList];
    }

    return UserModel(
      uid: uid,
      name: isExplicitDeleted ? 'Deleted User' : rawName,
      bio: bioStr,
      profilePictures: isExplicitDeleted ? const [] : pics,
      profilePicture: isExplicitDeleted ? '' : explicitPfp,
      posts: isExplicitDeleted ? const [] : explicitPosts,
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
      'profilePicture': isDeleted ? '' : profilePicture,
      'posts': isDeleted ? <String>[] : posts,
      'profilePictures': isDeleted
          ? <String>[]
          : (profilePicture.isNotEmpty
              ? [profilePicture, ...posts]
              : (posts.isNotEmpty ? ['', ...posts] : <String>[])),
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
  String get profilePicture {
    if (isAccountDeleted) return '';
    if (_rawProfilePicture != null) {
      return _rawProfilePicture.trim();
    }
    // Fallback for legacy documents that only stored 'profilePictures':
    // If the list is not empty and index 0 is non-empty, use it.
    if (profilePictures.isNotEmpty && profilePictures[0].trim().isNotEmpty) {
      return profilePictures[0].trim();
    }
    return '';
  }

  /// Secondary post images (slots 1 to 6).
  List<String> get posts {
    if (isAccountDeleted) return const [];
    if (_rawPosts != null) {
      return _rawPosts.where((p) => p.trim().isNotEmpty).toList();
    }
    // Fallback for legacy documents:
    if (profilePictures.length <= 1) return const [];
    return profilePictures
        .sublist(1)
        .where((p) => p.trim().isNotEmpty)
        .toList();
  }

  UserModel copyWith({
    String? uid,
    String? name,
    String? bio,
    List<String>? profilePictures,
    String? profilePicture,
    List<String>? posts,
    bool? isGhostMode,
    DateTime? lastActive,
    Map<String, dynamic>? location,
    int? likesCount,
    String? email,
    String? authProvider,
    bool? isDeleted,
  }) {
    return UserModel(
      uid: uid ?? this.uid,
      name: name ?? this.name,
      bio: bio ?? this.bio,
      profilePictures: profilePictures ?? this.profilePictures,
      profilePicture: profilePicture ?? _rawProfilePicture,
      posts: posts ?? _rawPosts,
      isGhostMode: isGhostMode ?? this.isGhostMode,
      lastActive: lastActive ?? this.lastActive,
      location: location ?? this.location,
      likesCount: likesCount ?? this.likesCount,
      email: email ?? this.email,
      authProvider: authProvider ?? this.authProvider,
      isDeleted: isDeleted ?? this.isDeleted,
    );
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
