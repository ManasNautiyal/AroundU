import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:aroundu/core/utils/geo_parser.dart';
import 'package:aroundu/features/chat/data/models/proximity_room_model.dart';
import 'package:aroundu/features/connections/data/models/interaction_model.dart';
import 'package:aroundu/features/discovery/data/models/nearby_user.dart';
import 'package:aroundu/features/discovery/data/repositories/user_repository.dart';
import 'package:aroundu/features/onboarding/presentation/controllers/onboarding_providers.dart';

String _encodeWkbPoint({
  required double lat,
  required double lng,
  required Endian endian,
  bool includeSrid = true,
  int geomBaseType = 1,
}) {
  final byteCount = includeSrid ? 25 : 21;
  final bytes = Uint8List(byteCount);
  final bd = ByteData.sublistView(bytes);
  bytes[0] = endian == Endian.little ? 1 : 0;
  final typeWord = geomBaseType | (includeSrid ? 0x20000000 : 0);
  bd.setUint32(1, typeWord, endian);
  int offset = 5;
  if (includeSrid) {
    bd.setUint32(5, 4326, endian);
    offset = 9;
  }
  bd.setFloat64(offset, lng, endian);
  bd.setFloat64(offset + 8, lat, endian);

  final buffer = StringBuffer();
  for (final b in bytes) {
    buffer.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

void main() {
  group('parseGeoLocation', () {
    test('parses lat_val and lng_val RPC columns', () {
      final parsed = parseGeoLocation({
        'lat_val': 28.6139,
        'lng_val': 77.2090,
      });
      expect(parsed, isNotNull);
      expect(parsed!['latitude'], closeTo(28.6139, 1e-6));
      expect(parsed['longitude'], closeTo(77.2090, 1e-6));
      expect((parsed['geopoint'] as Map)['latitude'], closeTo(28.6139, 1e-6));
    });

    test('parses GeoJSON Point', () {
      final parsed = parseGeoLocation({
        'location': {
          'type': 'Point',
          'coordinates': [-122.4194, 37.7749],
        },
      });
      expect(parsed, isNotNull);
      expect(parsed!['latitude'], closeTo(37.7749, 1e-6));
      expect(parsed['longitude'], closeTo(-122.4194, 1e-6));
    });

    test('parses WKT POINT and SRID=4326;POINT strings', () {
      final wkt = parseGeoLocation({'location': 'POINT(77.5946 12.9716)'});
      expect(wkt, isNotNull);
      expect(wkt!['latitude'], closeTo(12.9716, 1e-6));
      expect(wkt['longitude'], closeTo(77.5946, 1e-6));

      final ewkt = parseGeoLocation({
        'location': 'SRID=4326;POINT(-0.1276 51.5072)',
      });
      expect(ewkt, isNotNull);
      expect(ewkt!['latitude'], closeTo(51.5072, 1e-6));
      expect(ewkt['longitude'], closeTo(-0.1276, 1e-6));
    });

    test('parses PostGIS EWKB hex little-endian and big-endian with and without SRID', () {
      final leWithSrid = _encodeWkbPoint(
        lat: 35.6762,
        lng: 139.6503,
        endian: Endian.little,
        includeSrid: true,
      );
      final leNoSrid = _encodeWkbPoint(
        lat: 35.6762,
        lng: 139.6503,
        endian: Endian.little,
        includeSrid: false,
      );
      final beWithSrid = _encodeWkbPoint(
        lat: -33.8688,
        lng: 151.2093,
        endian: Endian.big,
        includeSrid: true,
      );
      final beNoSrid = _encodeWkbPoint(
        lat: -33.8688,
        lng: 151.2093,
        endian: Endian.big,
        includeSrid: false,
      );

      for (final hex in [leWithSrid, leNoSrid]) {
        final parsed = parseGeoLocation({'location': hex});
        expect(parsed, isNotNull);
        expect(parsed!['latitude'], closeTo(35.6762, 1e-6));
        expect(parsed['longitude'], closeTo(139.6503, 1e-6));
      }

      for (final hex in [beWithSrid, beNoSrid]) {
        final parsed = parseGeoLocation({'location': hex});
        expect(parsed, isNotNull);
        expect(parsed!['latitude'], closeTo(-33.8688, 1e-6));
        expect(parsed['longitude'], closeTo(151.2093, 1e-6));
      }
    });

    test('returns null for out-of-range coordinates or non-point geometries', () {
      expect(
        parseGeoLocation({'lat_val': 95.0, 'lng_val': 10.0}),
        isNull,
      );
      expect(
        parseGeoLocation({'location': 'POINT(200.0 10.0)'}),
        isNull,
      );
      final nonPointHex = _encodeWkbPoint(
        lat: 12.0,
        lng: 77.0,
        endian: Endian.little,
        geomBaseType: 2,
      );
      expect(parseGeoLocation({'location': nonPointHex}), isNull);
    });
  });

  group('UserModel flags, geo serialization, and copyWith', () {
    test('handles isBanned and isAccountRestricted accurately', () {
      final banned = UserModel.fromMap({
        'name': 'Test User',
        'is_banned': true,
        'is_deleted': false,
        'location': 'SRID=4326;POINT(77.2090 28.6139)',
      }, 'u1');

      expect(banned.isBanned, isTrue);
      expect(banned.isAccountDeleted, isFalse);
      expect(banned.isAccountRestricted, isTrue);
      expect(banned.toMap().containsKey('location'), isFalse);

      final active = UserModel.fromMap({
        'name': 'Active User',
        'is_banned': false,
        'is_deleted': false,
        'is_profile_completed': true,
        'location': _encodeWkbPoint(
          lat: 28.6139,
          lng: 77.2090,
          endian: Endian.little,
        ),
      }, 'u2');

      expect(active.isBanned, isFalse);
      expect(active.isAccountRestricted, isFalse);
      expect(active.location?['latitude'], closeTo(28.6139, 1e-6));
      expect(
        active.toMap()['location'],
        equals('SRID=4326;POINT(77.209 28.6139)'),
      );
    });

    test('copyWith clears nullable fields when requested', () {
      final user = UserModel(
        uid: 'u1',
        name: 'Alice',
        bio: 'Hello',
        age: 25,
        gender: 'female',
        profilePictures: const ['https://example.com/a.jpg'],
        isGhostMode: false,
        lastActive: DateTime(2026),
      );

      final cleared = user.copyWith(clearAge: true, clearGender: true);
      expect(cleared.age, isNull);
      expect(cleared.gender, isNull);
      expect(cleared.name, equals('Alice'));
    });
  });

  group('ProximityRoomModel & MatchModel', () {
    test('ProximityRoomModel parses EWKB hex location and serializes WKT', () {
      final hex = _encodeWkbPoint(
        lat: 19.0760,
        lng: 72.8777,
        endian: Endian.little,
      );
      final room = ProximityRoomModel.fromMap({
        'title': 'Coffee Table',
        'creator_id': 'u1',
        'location': hex,
        'radius_in_meters': 250,
        'created_at': '2026-01-01T12:00:00Z',
      }, 'room-uuid-1');

      expect(room.name, equals('Coffee Table'));
      expect(room.radiusInMeters, equals(250.0));
      expect(room.location['latitude'], closeTo(19.0760, 1e-6));
      expect(room.location['longitude'], closeTo(72.8777, 1e-6));
      expect(room.toMap()['location'], equals('SRID=4326;POINT(72.8777 19.076)'));
    });

    test('MatchModel resolves UUID match id and peer userId', () {
      final match = MatchModel.fromMap({
        'user1_id': 'user-a',
        'user2_id': 'user-b',
        'created_at': '2026-01-01T12:00:00Z',
        'last_message': {
          'text': 'Hey!',
          'sender_id': 'user-b',
          'created_at': '2026-01-01T12:05:00Z',
          'is_read': false,
          'type': 'text',
        },
      }, 'f2d1b3c4-1111-2222-3333-444455556666');

      expect(match.id, equals('f2d1b3c4-1111-2222-3333-444455556666'));
      expect(match.otherUserId('user-a'), equals('user-b'));
      expect(match.otherUserId('user-b'), equals('user-a'));
      expect(match.lastMessage?.text, equals('Hey!'));
      expect(match.lastMessage?.isRead, isFalse);
    });
  });

  group('Age validation (13 to 100)', () {
    test('UserRepository.isValidAge and validateAge enforce 13..100 range', () {
      expect(UserRepository.minAge, equals(13));
      expect(UserRepository.maxAge, equals(100));

      expect(UserRepository.isValidAge(12), isFalse);
      expect(UserRepository.isValidAge(13), isTrue);
      expect(UserRepository.isValidAge(18), isTrue);
      expect(UserRepository.isValidAge(100), isTrue);
      expect(UserRepository.isValidAge(101), isFalse);

      expect(UserRepository.validateAge(null), isNull);
      expect(UserRepository.validateAge(12), contains('at least 13'));
      expect(UserRepository.validateAge(13), isNull);
      expect(UserRepository.validateAge(100), isNull);
      expect(UserRepository.validateAge(101), contains('13 and 100'));
    });

    test('OnboardingState.isBasicInfoValid requires a valid date of birth', () {
      final now = DateTime.now();
      DateTime yearsAgo(int years) =>
          DateTime(now.year - years, now.month, now.day);

      expect(OnboardingState(name: 'Alex').isBasicInfoValid, isFalse);
      expect(
        OnboardingState(name: 'Alex', dateOfBirth: yearsAgo(12))
            .isBasicInfoValid,
        isFalse,
      );
      expect(
        OnboardingState(name: 'Alex', dateOfBirth: yearsAgo(13))
            .isBasicInfoValid,
        isTrue,
      );
      expect(
        OnboardingState(name: 'Alex', dateOfBirth: yearsAgo(40))
            .isBasicInfoValid,
        isTrue,
      );
    });
  });

  group('Removed profile picture keeps posts separate', () {
    test('UserModel.fromMap keeps profilePicture empty and preserves posts when PFP is removed', () {
      final user = UserModel.fromMap({
        'name': 'Maya',
        'profile_picture': '',
        'photos': ['', 'https://cdn.example.com/post1.jpg', 'https://cdn.example.com/post2.jpg'],
        'is_profile_completed': true,
      }, 'u-1');

      expect(user.profilePicture, isEmpty);
      expect(
        user.posts,
        equals([
          'https://cdn.example.com/post1.jpg',
          'https://cdn.example.com/post2.jpg',
        ]),
      );
      expect(
        user.profilePictures,
        equals([
          '',
          'https://cdn.example.com/post1.jpg',
          'https://cdn.example.com/post2.jpg',
        ]),
      );
    });

    test('UserModel.fromMap handles explicit empty profile_picture even if photos omits leading empty sentinel', () {
      final user = UserModel.fromMap({
        'name': 'Maya',
        'profile_picture': '',
        'photos': ['https://cdn.example.com/post1.jpg'],
      }, 'u-2');

      expect(user.profilePicture, isEmpty);
      expect(user.posts, equals(['https://cdn.example.com/post1.jpg']));
    });

    test('UserModel.fromMap preserves empty slot-0 sentinel on legacy rows without profile_picture field', () {
      final user = UserModel.fromMap({
        'name': 'Maya',
        'photos': ['', 'https://cdn.example.com/post1.jpg'],
      }, 'u-3');

      expect(user.profilePicture, isEmpty);
      expect(user.posts, equals(['https://cdn.example.com/post1.jpg']));
    });
  });

  group('Mandatory profile pictures', () {
    test('hasMandatoryPhotos requires a profile picture AND at least one photo', () {
      final complete = UserModel.fromMap({
        'name': 'Maya',
        'profile_picture': 'https://cdn.example.com/pfp.jpg',
        'photos': [
          'https://cdn.example.com/pfp.jpg',
          'https://cdn.example.com/post1.jpg',
        ],
        'is_profile_completed': true,
      }, 'u-complete');
      expect(complete.hasProfilePhoto, isTrue);
      expect(complete.hasPostPhoto, isTrue);
      expect(complete.hasMandatoryPhotos, isTrue);

      final pfpOnly = UserModel.fromMap({
        'name': 'Maya',
        'profile_picture': 'https://cdn.example.com/pfp.jpg',
        'photos': ['https://cdn.example.com/pfp.jpg'],
        'is_profile_completed': true,
      }, 'u-pfp-only');
      expect(pfpOnly.hasMandatoryPhotos, isFalse);

      final postOnly = UserModel.fromMap({
        'name': 'Maya',
        'profile_picture': '',
        'photos': ['', 'https://cdn.example.com/post1.jpg'],
        'is_profile_completed': true,
      }, 'u-post-only');
      expect(postOnly.hasMandatoryPhotos, isFalse);

      final neither = UserModel.fromMap({
        'name': 'Maya',
        'profile_picture': '',
        'photos': <String>[],
        'is_profile_completed': true,
      }, 'u-neither');
      expect(neither.hasMandatoryPhotos, isFalse);
    });

    test('OnboardingState.isPicturesValid requires non-empty PFP and photo', () {
      expect(
        OnboardingState(
          profilePicture: 'https://cdn.example.com/pfp.jpg',
          posts: const ['https://cdn.example.com/post1.jpg'],
        ).isPicturesValid,
        isTrue,
      );
      expect(
        OnboardingState(
          profilePicture: 'https://cdn.example.com/pfp.jpg',
        ).isPicturesValid,
        isFalse,
      );
      expect(
        OnboardingState(
          posts: const ['https://cdn.example.com/post1.jpg'],
        ).isPicturesValid,
        isFalse,
      );
      expect(
        OnboardingState(profilePicture: '  ', posts: const [' ']).isPicturesValid,
        isFalse,
      );
    });
  });
}
