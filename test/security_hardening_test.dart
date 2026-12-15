import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;

import 'package:aroundu/core/services/storage_service.dart';
import 'package:aroundu/core/utils/geo_parser.dart';
import 'package:aroundu/core/utils/input_sanitizer.dart';
import 'package:aroundu/core/widgets/image_helper.dart';
import 'package:aroundu/features/admin/data/repositories/admin_repository.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';
import 'package:aroundu/features/chat/data/models/message_model.dart';
import 'package:aroundu/features/chat/data/repositories/chat_repository.dart';
import 'package:aroundu/features/discovery/data/repositories/discovery_repository.dart';
import 'package:aroundu/features/discovery/data/repositories/user_repository.dart';
import 'package:aroundu/features/safety/data/repositories/block_service.dart';

class _MockHttpClient extends http.BaseClient {
  final Future<http.Response> Function(http.BaseRequest request, String body)
      _handler;

  _MockHttpClient(this._handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bodyBytes = await request.finalize().toBytes();
    final resp = await _handler(request, utf8.decode(bodyBytes));
    return http.StreamedResponse(
      Stream.value(resp.bodyBytes),
      resp.statusCode,
      headers: resp.headers,
      request: request,
    );
  }
}

void main() {
  group('Input sanitization & media URL allowlisting', () {
    test('sanitizePostgrestId rejects filter injection characters and accepts UUIDs', () {
      expect(
        sanitizePostgrestId('550e8400-e29b-41d4-a716-446655440000'),
        equals('550e8400-e29b-41d4-a716-446655440000'),
      );
      expect(sanitizePostgrestId('u_123-abc'), equals('u_123-abc'));
      expect(isValidUuid('550e8400-e29b-41d4-a716-446655440000'), isTrue);
      expect(isValidUuid('not-a-uuid'), isFalse);

      for (final bad in [
        'u1,is_admin.eq.true',
        'u1.eq.1',
        'u1)or(id.neq.0',
        'u1 space',
        'u1*',
        '',
      ]) {
        expect(() => sanitizePostgrestId(bad), throwsArgumentError);
      }
    });

    test('isSafeNetworkMediaUrl allows trusted HTTPS storage/OAuth origins and blocks trackers/HTTP', () {
      expect(
        isSafeNetworkMediaUrl(
          'https://pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev/profiles/u1/pfp.jpg',
        ),
        isTrue,
      );
      expect(
        isSafeNetworkMediaUrl(
          'https://lmbilqgougwqazkdsxaq.supabase.co/storage/v1/object/public/avatars/profiles/u1/pfp.jpg',
        ),
        isTrue,
      );
      expect(
        isSafeNetworkMediaUrl(
          'https://evil-project.supabase.co/storage/v1/object/public/avatars/profiles/u1/pfp.jpg',
        ),
        isFalse,
      );
      expect(
        isSafeNetworkMediaUrl(
          'https://evil-bucket.r2.dev/profiles/u1/pfp.jpg',
        ),
        isFalse,
      );
      expect(
        isSafeNetworkMediaUrl('https://evilappleid.apple.com/avatar.png'),
        isFalse,
      );
      // OAuth provider photos are never trusted AroundU media: the Google
      // profile picture is not auto-added or accepted as a profile picture.
      expect(
        isSafeNetworkMediaUrl('https://lh3.googleusercontent.com/a/photo'),
        isFalse,
      );
      expect(
        isSafeNetworkMediaUrl('https://appleid.apple.com/avatar.png'),
        isFalse,
      );

      expect(
        isSafeNetworkMediaUrl('http://pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev/a.jpg'),
        isFalse,
      );
      expect(
        isSafeNetworkMediaUrl('https://attacker.example/track.png'),
        isFalse,
      );
      expect(
        isSafeNetworkMediaUrl('https://pub-abc.r2.dev/../secrets/a.jpg'),
        isFalse,
      );
    });

    test('isSafeRasterDataUrl allows raster images and rejects SVG XSS payloads', () {
      expect(isSafeRasterDataUrl('data:image/jpeg;base64,/9j/4AAQ'), isTrue);
      expect(isSafeRasterDataUrl('data:image/png;base64,iVBOR'), isTrue);
      expect(isSafeRasterDataUrl('data:image/svg+xml;base64,PHN2Zz4='), isFalse);
      expect(isSafeRasterDataUrl('data:text/html;base64,PHNjcmlwdD4='), isFalse);
    });
  });

  group('Admin & moderation hardening', () {
    test('AdminRepository.checkIsAdmin does not trust hardcoded client email and verifies via RPC', () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, _) async {
          if (req.url.path.endsWith('/rest/v1/rpc/is_admin_user')) {
            return http.Response(
              'false',
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }),
      );

      final repo = AdminRepository(client: client);
      final isAdmin = await repo.checkIsAdmin(
        'u-1',
        email: 'manasnautiyal2@gmail.com',
      );
      expect(isAdmin, isFalse);
    });

    test('AdminRepository.setBanStatus calls admin-moderation Edge Function first', () async {
      final hits = <String>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, body) async {
          hits.add(req.url.path);
          if (req.url.path.endsWith('/functions/v1/admin-moderation')) {
            final parsed = jsonDecode(body) as Map<String, dynamic>;
            expect(parsed['action'], equals('set_ban_status'));
            expect(parsed['targetUserId'], equals('u-target'));
            expect(parsed['isBanned'], isTrue);
            return http.Response(
              jsonEncode({'success': true}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }),
      );

      final repo = AdminRepository(client: client);
      await repo.setBanStatus('u-target', true);
      expect(hits, equals(['/functions/v1/admin-moderation']));
    });
  });

  group('Privacy, URL & RPC protections in repositories', () {
    test('UserRepository.createUserProfile fuzzes raw coordinates and rejects external URLs', () async {
      Map<String, dynamic>? savedPayload;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, body) async {
          if (req.url.path.endsWith('/rest/v1/users')) {
            savedPayload = jsonDecode(body) as Map<String, dynamic>;
            return http.Response('[]', 200, headers: {'content-type': 'application/json'});
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }),
      );

      final repo = UserRepository(client: client);
      const rawLat = 12.971612;
      const rawLng = 77.594589;
      final expected = DiscoveryRepository.fuzzCoordinates(rawLat, rawLng);

      await repo.createUserProfile(
        uid: 'u-1',
        name: 'Alice',
        bio: 'Hi there',
        profilePicture: 'https://pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev/profiles/u-1/pfp.jpg',
        // Mandatory photo alongside the profile picture.
        posts: const [
          'https://pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev/posts/u-1/post1.jpg',
        ],
        location: {'latitude': rawLat, 'longitude': rawLng},
        age: 24,
      );

      final parsedSaved = parseGeoLocation({'location': savedPayload?['location']});
      expect(parsedSaved?['latitude'], equals(expected.latitude));
      expect(parsedSaved?['longitude'], equals(expected.longitude));

      await expectLater(
        repo.createUserProfile(
          uid: 'u-1',
          name: 'Alice',
          bio: 'Hi there',
          profilePicture: 'https://evil-tracker.com/pixel.png',
          posts: const [
            'https://pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev/posts/u-1/post1.jpg',
          ],
          age: 24,
        ),
        throwsA(isA<UserProfileValidationException>()),
      );

      // Mandatory pictures: no profile picture, or no photo, is rejected.
      await expectLater(
        repo.createUserProfile(
          uid: 'u-1',
          name: 'Alice',
          bio: 'Hi there',
          posts: const [
            'https://pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev/posts/u-1/post1.jpg',
          ],
          age: 24,
        ),
        throwsA(isA<UserProfileValidationException>()),
      );
      await expectLater(
        repo.createUserProfile(
          uid: 'u-1',
          name: 'Alice',
          bio: 'Hi there',
          profilePicture: 'https://pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev/profiles/u-1/pfp.jpg',
          age: 24,
        ),
        throwsA(isA<UserProfileValidationException>()),
      );
    });

    test('UserRepository.getUserProfile uses get_profiles_summary RPC for non-self lookups', () async {
      final hits = <String>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, _) async {
          hits.add(req.url.path);
          if (req.url.path.endsWith('/rest/v1/rpc/get_profiles_summary')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'u-2',
                  'name': 'Bob',
                  'bio': 'Hey',
                  'profile_picture': '',
                  'photos': <String>[],
                  'is_profile_completed': true,
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }),
      );

      final repo = UserRepository(client: client);
      final user = await repo.getUserProfile('u-2', currentUserId: 'u-1');
      expect(user?.name, equals('Bob'));
      expect(hits, equals(['/rest/v1/rpc/get_profiles_summary']));
    });

    test('ChatRepository fuzzes proximity room coordinates and rejects untrusted media URLs', () async {
      Map<String, dynamic>? roomPayload;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, body) async {
          if (req.url.path.endsWith('/rest/v1/proximity_rooms')) {
            roomPayload = jsonDecode(body) as Map<String, dynamic>;
            return http.Response('[]', 200, headers: {'content-type': 'application/json'});
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }),
      );

      final chatRepo = ChatRepository(client: client);
      final expected = DiscoveryRepository.fuzzCoordinates(19.076012, 72.877654);

      await chatRepo.createProximityRoom(
        name: 'Coffee Spot',
        creatorId: 'u-1',
        latitude: 19.076012,
        longitude: 72.877654,
      );

      final parsedLoc = parseGeoLocation({'location': roomPayload?['location']});
      expect(parsedLoc?['latitude'], equals(expected.latitude));
      expect(parsedLoc?['longitude'], equals(expected.longitude));

      await expectLater(
        chatRepo.sendProximityRoomMessage(
          roomId: 'r-1',
          senderId: 'u-1',
          text: 'pic',
          type: MessageType.image,
          mediaUrl: 'https://evil-tracker.com/steal-ip.jpg',
        ),
        throwsArgumentError,
      );
    });

    test('BlockService invokes atomic block_user_safe RPC and AuthRepository hides non-existent accounts on reset', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final rpcCalls = <String>[];
      final resetCalls = <String>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(
          autoRefreshToken: false,
          authFlowType: AuthFlowType.implicit,
        ),
        httpClient: _MockHttpClient((req, _) async {
          if (req.url.path.contains('/rest/v1/rpc/')) {
            rpcCalls.add(req.url.path.split('/rest/v1/rpc/').last);
            return http.Response('null', 200, headers: {'content-type': 'application/json'});
          }
          if (req.url.path.endsWith('/auth/v1/recover')) {
            resetCalls.add(req.url.path);
            return http.Response('{}', 200, headers: {'content-type': 'application/json'});
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }),
      );

      final blockService = BlockService(client: client);
      await blockService.blockUser(blockerId: 'u-1', blockedId: 'u-2');
      expect(rpcCalls, contains('block_user_safe'));

      final authRepo = AuthRepository(
        client: client,
        emailDeliverabilityChecker: (_) async => null,
      );
      await authRepo.sendPasswordResetEmail('unknown@gmail.com');
      expect(resetCalls, equals(['/auth/v1/recover']));
    });

    test('isSafeNetworkMediaUrl and getUserImageProvider/Widget block untrusted https and arbitrary fallbacks', () {
      expect(
        isSafeNetworkMediaUrl('https://pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev/profiles/u-1/pfp.jpg'),
        isTrue,
      );
      registerTrustedMediaHost('https://images.custom-cdn.example/bucket');
      expect(
        isSafeNetworkMediaUrl('https://images.custom-cdn.example/posts/u-1/a.jpg'),
        isTrue,
      );

      final evilProvider = getUserImageProvider('https://evil-tracker.com/pixel.png');
      // No default profile picture: unsafe/empty references resolve to a
      // transparent provider, never the app logo or any fallback avatar.
      expect(evilProvider, isA<MemoryImage>());
      expect(evilProvider, isNot(isA<AssetImage>()));

      final httpProvider = getUserImageProvider('http://pub-abc.r2.dev/profiles/u-1/pfp.jpg');
      expect(httpProvider, isA<MemoryImage>());

      final rawUnknownProvider = getUserImageProvider('not-a-valid-image-or-base64!');
      expect(rawUnknownProvider, isA<MemoryImage>());

      final svgProvider = getUserImageProvider('data:image/svg+xml;base64,PHN2Zz4=');
      expect(svgProvider, isA<MemoryImage>());

      final emptyProvider = getUserImageProvider('');
      expect(emptyProvider, isA<MemoryImage>());

      final validProvider = getUserImageProvider('https://pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev/profiles/u-1/pfp.jpg');
      expect(validProvider, isA<CachedNetworkImageProvider>());

      final evilWidget = getUserImageWidget('https://evil-tracker.com/pixel.png');
      expect(evilWidget, isA<SizedBox>());
      expect(evilWidget, isNot(isA<CachedNetworkImage>()));

      final unknownWidget = getUserImageWidget('ftp://evil-tracker.com/file');
      expect(unknownWidget, isA<SizedBox>());
      expect(unknownWidget, isNot(isA<CachedNetworkImage>()));

      final emptyWidget = getUserImageWidget('');
      expect(emptyWidget, isA<SizedBox>());
    });

    test('StorageService.uploadImage and UserRepository.uploadProfilePicture reject untrusted URLs', () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final storage = StorageService(client: client);
      addTearDown(storage.dispose);
      final userRepo = UserRepository(client: client, storageService: storage);

      await expectLater(
        storage.uploadImage(filePath: 'http://pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev/profiles/u-1/a.jpg'),
        throwsA(isA<StorageUploadException>()),
      );
      await expectLater(
        storage.uploadImage(filePath: 'https://evil-tracker.com/pixel.png'),
        throwsA(isA<StorageUploadException>()),
      );
      await expectLater(
        storage.uploadImage(filePath: 'data:image/svg+xml;base64,PHN2Zz4='),
        throwsA(isA<StorageUploadException>()),
      );

      await expectLater(
        userRepo.uploadProfilePicture(
          uid: 'u-1',
          slot: 'pfp',
          localPath: 'https://evil-tracker.com/pixel.png',
        ),
        throwsA(isA<UserProfileValidationException>()),
      );
      await expectLater(
        userRepo.createUserProfile(
          uid: 'u-1',
          name: 'Alice',
          bio: 'Hi',
          gender: 'x' * 41,
        ),
        throwsA(isA<UserProfileValidationException>()),
      );
    });

    test('AdminRepository does not bypass 403 Edge Function failures with direct table updates', () async {
      int tableUpdates = 0;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, _) async {
          if (req.url.path.endsWith('/functions/v1/admin-moderation')) {
            return http.Response(
              jsonEncode({'error': 'Forbidden'}),
              403,
              headers: {'content-type': 'application/json'},
            );
          }
          if (req.url.path.contains('/rest/v1/')) {
            tableUpdates++;
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }),
      );

      final repo = AdminRepository(client: client);
      await expectLater(repo.setBanStatus('u-target', true), throwsException);
      await expectLater(
        repo.updateReportStatus('00000000-0000-0000-0000-000000000001', 'resolved_banned'),
        throwsException,
      );
      expect(tableUpdates, equals(0));
    });

    test('AuthRepository.hasOAuthProvider ignores user-editable userMetadata.iss spoofing', () {
      final spoofedEmailUser = User(
        id: 'u-spoof',
        appMetadata: const {'provider': 'email', 'providers': ['email']},
        userMetadata: const {'iss': 'https://accounts.google.com'},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
      expect(AuthRepository.hasOAuthProvider(spoofedEmailUser, 'google'), isFalse);
      expect(spoofedEmailUser.isOAuthUser, isFalse);
    });

    test('UserRepository.updateGhostMode clears stored location when Ghost Mode is enabled', () async {
      final payloads = <Map<String, dynamic>>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, body) async {
          if (req.method == 'PATCH' && req.url.path.endsWith('/rest/v1/users')) {
            payloads.add(jsonDecode(body) as Map<String, dynamic>);
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }),
      );

      final repo = UserRepository(client: client);
      await repo.updateGhostMode('u-1', true);
      expect(payloads, hasLength(1));
      expect(payloads.first['is_ghost_mode'], isTrue);
      expect(payloads.first.containsKey('location'), isTrue);
      expect(payloads.first['location'], isNull);

      await repo.updateGhostMode('u-1', false);
      expect(payloads, hasLength(2));
      expect(payloads[1]['is_ghost_mode'], isFalse);
      expect(payloads[1].containsKey('location'), isFalse);
    });

    test('AdminRepository.deleteProximityRoom purges R2 media and logs moderation action', () async {
      final actions = <String>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, body) async {
          if (req.url.path.endsWith('/functions/v1/r2-presign')) {
            final parsed = jsonDecode(body) as Map<String, dynamic>;
            actions.add('r2:${parsed['action']}');
            return http.Response(jsonEncode({'deleted': true}), 200);
          }
          if (req.url.path.endsWith('/functions/v1/admin-moderation')) {
            final parsed = jsonDecode(body) as Map<String, dynamic>;
            actions.add('mod:${parsed['action']}');
            return http.Response(jsonEncode({'success': true}), 200);
          }
          return http.Response('[]', 200);
        }),
      );

      final storage = StorageService(client: client);
      addTearDown(storage.dispose);
      final adminRepo = AdminRepository(client: client, storageService: storage);
      await adminRepo.deleteProximityRoom('room-99');
      expect(actions, equals(['r2:delete_room_media', 'mod:delete_proximity_room']));
    });

    test('BlockService.blockUser rethrows unexpected block_user_safe RPC failures', () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: _MockHttpClient((req, _) async {
          if (req.url.path.endsWith('/rest/v1/rpc/block_user_safe')) {
            return http.Response(
              jsonEncode({'message': 'Internal database failure', 'code': 'XX000'}),
              500,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }),
      );

      final blockService = BlockService(client: client);
      await expectLater(
        blockService.blockUser(blockerId: 'u-1', blockedId: 'u-2'),
        throwsException,
      );
    });
  });
}
