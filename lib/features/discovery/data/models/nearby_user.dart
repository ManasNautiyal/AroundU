import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/utils/geo_parser.dart';

/// Optional "fun" profile-deck fields (all may be empty for legacy users).
///
/// These power the horizontal profile panels in Discover: About Me, a
/// Hinge-style prompt Q&A, favourite song/movie/food cards, a "currently"
/// line, a single "looking for" choice and a short occupation label.
/// They are stored as plain TEXT columns added by
/// `supabase/migrations/20261215000000_profile_deck_extras.sql`; until that
/// migration runs every getter simply falls back to ''.
abstract final class ProfileDeckOptions {
  /// Preset icebreaker prompts a user can pick from when building their deck.
  static const List<String> promptQuestions = [
    'Two truths and a lie my lie is…',
    'My perfect Sunday looks like…',
    'Ask me about…',
    'An unpopular opinion I’ll happily defend…',
    'A recent obsession I can’t stop talking about…',
    'Best way to start a conversation with me…',
    'A small thing that instantly makes my day…',
    'Currently bingeing, playing or reading…',
    'Dream day trip from here…',
    'A skill I’m trying to learn right now…',
  ];

  /// Single-choice "what are you around here for?" options.
  static const List<String> lookingForOptions = [
    'New friends',
    'Good chat',
    'Explore nearby',
    'Events & hangouts',
    'Sports & games',
    'Study together',
    'Food spots',
    'Just browsing',
  ];
}

/// Represents a user profile in AroundU.
class UserModel {
  final String uid;
  final String name;
  final String bio;
  final int? age;
  final String? gender;
  final List<String> interests;

  /// Longer “About me” text shown on the About panel (bio stays the tagline).
  final String aboutMe;

  /// Optional icebreaker prompt chosen by the user (see [ProfileDeckOptions]).
  final String promptQuestion;

  /// The user's answer to [promptQuestion].
  final String promptAnswer;

  /// Favourite song / artist line, e.g. “Lo-fi beats while studying”.
  final String favoriteSong;

  /// Favourite movie or show line.
  final String favoriteMovie;

  /// Go-to food / favourite dish line.
  final String favoriteFood;

  /// “Currently …” status line, e.g. “training for a 10k”.
  final String currently;

  /// Single “looking for” choice (see [ProfileDeckOptions.lookingForOptions]).
  final String lookingFor;

  /// Short occupation/study label, e.g. “Student”, “Designer”.
  final String occupation;

  final List<String> profilePictures;
  final String? _rawProfilePicture;
  final List<String>? _rawPosts;
  final bool isGhostMode;
  final DateTime lastActive;
  final Map<String, dynamic>?
  location; // Contains 'latitude', 'longitude', and 'geopoint'
  final int likesCount;
  final String? email;
  final String? authProvider;
  final bool isDeleted;
  final bool isBanned;
  final bool isProfileCompleted;

  UserModel({
    required this.uid,
    required this.name,
    required this.bio,
    this.age,
    this.gender,
    this.interests = const [],
    this.aboutMe = '',
    this.promptQuestion = '',
    this.promptAnswer = '',
    this.favoriteSong = '',
    this.favoriteMovie = '',
    this.favoriteFood = '',
    this.currently = '',
    this.lookingFor = '',
    this.occupation = '',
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
    this.isBanned = false,
    this.isProfileCompleted = false,
  }) : _rawProfilePicture = profilePicture,
       _rawPosts = posts;

  factory UserModel.fromMap(Map<String, dynamic> map, String uid) {
    final rawName =
        ((map['name'] ??
                    map['displayName'] ??
                    map['username'] ??
                    map['fullName'])
                as dynamic)
            ?.toString()
            .trim() ??
        '';
    final isExplicitBanned =
        map['is_banned'] == true || map['isBanned'] == true;
    final isExplicitDeleted =
        map['is_deleted'] == true ||
        map['isDeleted'] == true ||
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

    // Check for explicit 'profile_picture'/'profilePicture' and 'photos'/'posts' fields.
    // Preserve slot 0 empty sentinel ('') so removing a PFP does not promote posts[0] to PFP.
    final hasExplicitPfp =
        map.containsKey('profile_picture') || map.containsKey('profilePicture');
    final explicitPfp = hasExplicitPfp
        ? (map['profile_picture'] ?? map['profilePicture'])?.toString().trim()
        : null;

    final rawPhotosList = map['photos'] ?? map['profilePictures'];
    List<String> rawSlots = [];
    if (rawPhotosList is List) {
      rawSlots = rawPhotosList
          .map((e) => (e?.toString() ?? '').trim())
          .toList();
    }

    final String pfp;
    if (hasExplicitPfp) {
      pfp = explicitPfp ?? '';
    } else {
      pfp = rawSlots.isNotEmpty ? rawSlots.first : '';
    }

    // Secondary photos (posts) must NEVER duplicate or replace the primary profile picture slot.
    List<String> secondaryPosts = [];
    if (map['posts'] is List) {
      secondaryPosts = (map['posts'] as List)
          .map((e) => (e?.toString() ?? '').trim())
          .where((s) => s.isNotEmpty && (pfp.isEmpty || s != pfp))
          .toList();
    } else if (rawSlots.isNotEmpty) {
      final Iterable<String> postCandidates;
      if (hasExplicitPfp) {
        if (pfp.isEmpty) {
          // If slot 0 is the explicit '' sentinel, skip it; otherwise treat all entries as posts.
          postCandidates = rawSlots.first.isEmpty ? rawSlots.skip(1) : rawSlots;
        } else {
          postCandidates = rawSlots.first == pfp ? rawSlots.skip(1) : rawSlots;
        }
      } else {
        postCandidates = rawSlots.skip(1);
      }
      secondaryPosts = postCandidates
          .where((s) => s.isNotEmpty && (pfp.isEmpty || s != pfp))
          .toList();
    }

    final pics = pfp.isNotEmpty
        ? [pfp, ...secondaryPosts]
        : (secondaryPosts.isNotEmpty ? ['', ...secondaryPosts] : <String>[]);

    // Parse age
    final rawAge = map['age'];
    final parsedAge = rawAge is int
        ? rawAge
        : (rawAge is num
              ? rawAge.toInt()
              : (rawAge is String ? int.tryParse(rawAge) : null));

    // Parse gender
    final parsedGender = map['gender']?.toString();

    // Parse interests
    final rawInterests = map['interests'];
    final List<String> parsedInterests;
    if (rawInterests is List) {
      parsedInterests = rawInterests
          .map((e) => e?.toString() ?? '')
          .where((s) => s.trim().isNotEmpty)
          .toList();
    } else if (rawInterests is String && rawInterests.trim().isNotEmpty) {
      final s = rawInterests.trim();
      final cleaned = s.replaceAll(RegExp(r'^[\{\[]|[\}\]]$'), '');
      parsedInterests = cleaned
          .split(',')
          .map((e) => e.replaceAll('"', '').trim())
          .where((e) => e.isNotEmpty)
          .toList();
    } else {
      parsedInterests = <String>[];
    }

    // Optional profile-deck extras (missing columns on legacy rows /
    // pre-migration RPCs simply yield '').
    String deckField(String snake, String camel) =>
        ((map[snake] ?? map[camel]) as dynamic)?.toString().trim() ?? '';

    return UserModel(
      uid: uid,
      name: isExplicitDeleted ? 'Deleted User' : rawName,
      bio: bioStr,
      age: isExplicitDeleted ? null : parsedAge,
      gender: isExplicitDeleted ? null : parsedGender,
      interests: isExplicitDeleted ? const [] : parsedInterests,
      aboutMe: isExplicitDeleted ? '' : deckField('about_me', 'aboutMe'),
      promptQuestion: isExplicitDeleted
          ? ''
          : deckField('prompt_question', 'promptQuestion'),
      promptAnswer: isExplicitDeleted
          ? ''
          : deckField('prompt_answer', 'promptAnswer'),
      favoriteSong: isExplicitDeleted
          ? ''
          : deckField('favorite_song', 'favoriteSong'),
      favoriteMovie: isExplicitDeleted
          ? ''
          : deckField('favorite_movie', 'favoriteMovie'),
      favoriteFood: isExplicitDeleted
          ? ''
          : deckField('favorite_food', 'favoriteFood'),
      currently: isExplicitDeleted ? '' : deckField('currently', 'currently'),
      lookingFor: isExplicitDeleted
          ? ''
          : deckField('looking_for', 'lookingFor'),
      occupation: isExplicitDeleted
          ? ''
          : deckField('occupation', 'occupation'),
      profilePictures: isExplicitDeleted ? const [] : pics,
      profilePicture: isExplicitDeleted ? '' : pfp,
      posts: isExplicitDeleted ? const [] : secondaryPosts,
      isGhostMode: map['is_ghost_mode'] == true || map['isGhostMode'] == true,
      lastActive: parseLocalDateTime(map['lastActive'] ?? map['last_active']),
      location: parseGeoLocation(map),
      likesCount: ((map['likes_count'] ?? map['likesCount']) is num)
          ? ((map['likes_count'] ?? map['likesCount']) as num).toInt()
          : 0,
      email: map['email']?.toString(),
      authProvider: map['authProvider']?.toString(),
      isDeleted: isExplicitDeleted || map['is_deleted'] == true,
      isBanned: isExplicitBanned,
      isProfileCompleted:
          map['is_profile_completed'] == true ||
          map['isProfileCompleted'] == true,
    );
  }

  Map<String, dynamic> toMap() {
    final lat = location?['latitude'] as num?;
    final lng = location?['longitude'] as num?;
    return {
      'name': isDeleted ? 'Deleted User' : name,
      'bio': bio,
      if (age != null) 'age': age,
      if (gender != null) 'gender': gender,
      'interests': interests,
      'about_me': isDeleted ? '' : aboutMe,
      'prompt_question': isDeleted ? '' : promptQuestion,
      'prompt_answer': isDeleted ? '' : promptAnswer,
      'favorite_song': isDeleted ? '' : favoriteSong,
      'favorite_movie': isDeleted ? '' : favoriteMovie,
      'favorite_food': isDeleted ? '' : favoriteFood,
      'currently': isDeleted ? '' : currently,
      'looking_for': isDeleted ? '' : lookingFor,
      'occupation': isDeleted ? '' : occupation,
      'profile_picture': isDeleted ? '' : profilePicture,
      'photos': isDeleted
          ? <String>[]
          : (profilePicture.isNotEmpty
                ? [profilePicture, ...posts]
                : (posts.isNotEmpty ? ['', ...posts] : <String>[])),
      'is_ghost_mode': isGhostMode,
      'last_active': lastActive.toUtc().toIso8601String(),
      if (lat != null && lng != null && !isDeleted && !isBanned)
        'location': 'SRID=4326;POINT($lng $lat)',
      'likes_count': likesCount,
      'is_deleted': isDeleted,
      'is_banned': isBanned,
      'is_profile_completed': isProfileCompleted,
    };
  }

  /// Whether this account has been deleted/scrubbed.
  bool get isAccountDeleted =>
      isDeleted || name == 'Deleted User' || name == '[Deleted Account]';

  /// Whether this account is unavailable due to deletion or ban.
  bool get isAccountRestricted => isAccountDeleted || isBanned;

  /// Safe display name, returning 'Deleted User' if scrubbed or 'AroundU User' if unset.
  String get displayName => isAccountDeleted
      ? 'Deleted User'
      : (name.trim().isNotEmpty ? name : 'AroundU User');

  /// First word of [displayName], used in panel headings (“About Maya”).
  String get firstName {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    return parts.isEmpty ? displayName : parts.first;
  }

  /// Short tagline (the legacy bio) shown under the hero photo.
  String get tagline => bio.trim();

  /// Long-form “About me” text, falling back to the tagline when unset.
  String get aboutText =>
      aboutMe.trim().isNotEmpty ? aboutMe.trim() : bio.trim();

  /// Whether the About panel has anything beyond the hero photo to show:
  /// bio/about text, an icebreaker prompt, or any single-line detail
  /// (occupation, currently, looking for).
  bool get hasAboutContent =>
      aboutText.isNotEmpty ||
      icebreakerPrompts.isNotEmpty ||
      occupation.trim().isNotEmpty ||
      currently.trim().isNotEmpty ||
      lookingFor.trim().isNotEmpty;

  /// Whether the favourites row has at least one entry.
  bool get hasFavorites =>
      favoriteSong.trim().isNotEmpty ||
      favoriteMovie.trim().isNotEmpty ||
      favoriteFood.trim().isNotEmpty;

  /// Icebreaker prompts shown on the profile deck, capped at three so the
  /// panel stays scannable while swiping. Profiles store a single prompt
  /// today; the cap keeps the deck layout stable if more are ever added.
  List<({String question, String answer})> get icebreakerPrompts {
    final prompts = <({String question, String answer})>[
      if (promptQuestion.trim().isNotEmpty || promptAnswer.trim().isNotEmpty)
        (
          question: promptQuestion.trim().isNotEmpty
              ? promptQuestion.trim()
              : 'Ask $firstName…',
          answer: promptAnswer.trim(),
        ),
    ];
    return prompts.take(3).toList();
  }

  /// Whether the Interests panel has anything to show: interest chips or
  /// favourite song/movie/food cards. (Occupation/currently/looking-for
  /// live on the About panel, so they no longer create this panel.)
  bool get hasInterestsPanelContent =>
      interests.isNotEmpty || hasFavorites;

  /// Whether a (non-deleted) account has its mandatory profile picture.
  ///
  /// Every AroundU profile must have a user-chosen PFP — there is no
  /// default profile picture anywhere in the app.
  bool get hasProfilePhoto => profilePicture.trim().isNotEmpty;

  /// Whether a (non-deleted) account has at least one showcase photo
  /// in addition to its profile picture.
  bool get hasPostPhoto => posts.isNotEmpty;

  /// Whether this profile satisfies the mandatory-photo rule: a profile
  /// picture plus at least one photo. Required to create/keep a completed
  /// profile, to enter the app, and to appear in discovery.
  bool get hasMandatoryPhotos =>
      !isAccountDeleted && hasProfilePhoto && hasPostPhoto;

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
    int? age,
    bool clearAge = false,
    String? gender,
    bool clearGender = false,
    List<String>? interests,
    String? aboutMe,
    String? promptQuestion,
    String? promptAnswer,
    String? favoriteSong,
    String? favoriteMovie,
    String? favoriteFood,
    String? currently,
    String? lookingFor,
    String? occupation,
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
    bool? isBanned,
    bool? isProfileCompleted,
  }) {
    return UserModel(
      uid: uid ?? this.uid,
      name: name ?? this.name,
      bio: bio ?? this.bio,
      age: clearAge ? null : (age ?? this.age),
      gender: clearGender ? null : (gender ?? this.gender),
      interests: interests ?? this.interests,
      aboutMe: aboutMe ?? this.aboutMe,
      promptQuestion: promptQuestion ?? this.promptQuestion,
      promptAnswer: promptAnswer ?? this.promptAnswer,
      favoriteSong: favoriteSong ?? this.favoriteSong,
      favoriteMovie: favoriteMovie ?? this.favoriteMovie,
      favoriteFood: favoriteFood ?? this.favoriteFood,
      currently: currently ?? this.currently,
      lookingFor: lookingFor ?? this.lookingFor,
      occupation: occupation ?? this.occupation,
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
      isBanned: isBanned ?? this.isBanned,
      isProfileCompleted: isProfileCompleted ?? this.isProfileCompleted,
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
