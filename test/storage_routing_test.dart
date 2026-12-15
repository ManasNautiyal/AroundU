import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/services/storage_service.dart';
import 'package:aroundu/core/widgets/image_helper.dart';
import 'package:aroundu/features/chat/data/repositories/chat_repository.dart';
import 'package:aroundu/features/discovery/data/repositories/user_repository.dart';

class _MockHttpClient extends http.BaseClient {
  final Future<http.Response> Function(http.BaseRequest request, Uint8List body)
      _handler;

  _MockHttpClient(this._handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bodyBytes = await request.finalize().toBytes();
    final resp = await _handler(request, bodyBytes);
    return http.StreamedResponse(
      Stream.value(resp.bodyBytes),
      resp.statusCode,
      headers: resp.headers,
      request: request,
    );
  }
}

void main() {
  final sampleJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
  final samplePng = Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  ]);

  group('Storage routing (All user media -> Cloudflare R2, legacy avatars cleanup)', () {
    test('uploadImage with StorageTarget.supabase remains supported for explicit callers', () async {
      final supabasePaths = <String>[];
      int presignCalls = 0;

      final supabaseHttp = _MockHttpClient((req, body) async {
        if (req.url.path.contains('/functions/v1/r2-presign')) {
          presignCalls++;
          return http.Response('{"error":"should not be called"}', 500);
        }
        if (req.url.path.contains('/storage/v1/object/avatars/')) {
          supabasePaths.add(req.url.path);
          return http.Response(
            jsonEncode({'Key': 'avatars/profiles/guest/pfp.jpg'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200);
      });

      final r2Http = _MockHttpClient((req, body) async {
        fail('R2 HTTP client should never be called for PFP uploads');
      });

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: supabaseHttp,
      );
      final storage = StorageService(client: client, httpClient: r2Http);

      final url = await storage.uploadImage(
        filePath: 'pfp.jpg',
        fileBytes: sampleJpeg,
        folder: 'profiles',
        fileName: 'pfp.jpg',
        target: StorageTarget.supabase,
      );

      expect(presignCalls, equals(0));
      expect(supabasePaths, hasLength(1));
      expect(
        supabasePaths.first,
        contains('/storage/v1/object/avatars/profiles/guest/pfp.jpg'),
      );
      expect(
        url,
        equals(
          'https://example.supabase.co/storage/v1/object/public/avatars/profiles/guest/pfp.jpg',
        ),
      );
      storage.dispose();
    });

    test('uploadImage defaults to Cloudflare R2 and never falls back to Supabase Storage', () async {
      final supabaseStorageUploads = <String>[];
      final r2PutUrls = <Uri>[];
      final presignPayloads = <Map<String, dynamic>>[];

      final supabaseHttp = _MockHttpClient((req, body) async {
        if (req.url.path.contains('/functions/v1/r2-presign')) {
          final decoded = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
          presignPayloads.add(decoded);
          final key = decoded['key'] as String;
          return http.Response(
            jsonEncode({
              'uploadUrl': 'https://acct.r2.cloudflarestorage.com/aroundu-media/$key?sig=1',
              'publicUrl': 'https://pub-test.r2.dev/$key',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.url.path.contains('/storage/v1/object/')) {
          supabaseStorageUploads.add(req.url.path);
          return http.Response('{}', 200);
        }
        return http.Response('{}', 200);
      });

      final r2Http = _MockHttpClient((req, body) async {
        if (req.method == 'PUT') {
          r2PutUrls.add(req.url);
          expect(req.headers['content-type'], equals('image/png'));
          return http.Response('', 200);
        }
        return http.Response('', 404);
      });

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: supabaseHttp,
      );
      final storage = StorageService(client: client, httpClient: r2Http);

      final url = await storage.uploadImage(
        filePath: 'photo (1).png',
        fileBytes: samplePng,
        folder: 'posts',
        fileName: 'photo (1).png',
      );

      expect(supabaseStorageUploads, isEmpty);
      expect(presignPayloads, hasLength(1));
      expect(presignPayloads.first['action'], equals('upload'));
      expect(presignPayloads.first['key'], equals('posts/guest/photo__1_.png'));
      expect(presignPayloads.first['contentType'], equals('image/png'));
      expect(r2PutUrls, hasLength(1));
      expect(url, equals('https://pub-test.r2.dev/posts/guest/photo__1_.png'));
      storage.dispose();
    });

    test('uploadImage to R2 throws StorageUploadException on failure instead of leaking to Supabase Storage', () async {
      int supabaseStorageUploads = 0;

      final supabaseHttp = _MockHttpClient((req, body) async {
        if (req.url.path.contains('/functions/v1/r2-presign')) {
          return http.Response(
            jsonEncode({'error': 'R2 environment not configured'}),
            500,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.url.path.contains('/storage/v1/object/')) {
          supabaseStorageUploads++;
          return http.Response('{}', 200);
        }
        return http.Response('{}', 200);
      });

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: supabaseHttp,
      );
      final storage = StorageService(
        client: client,
        httpClient: _MockHttpClient((_, _) async => http.Response('', 500)),
      );

      await expectLater(
        storage.uploadImage(
          filePath: 'chat.jpg',
          fileBytes: sampleJpeg,
          folder: 'chats',
          target: StorageTarget.cloudflareR2,
        ),
        throwsA(isA<StorageUploadException>()),
      );
      expect(supabaseStorageUploads, equals(0));
      storage.dispose();
    });

    test(r'uploadProfileMedia stores both PFP and posts in Cloudflare R2 ($0 egress) with matching extensions', () async {
      XFileCache.set('local_pfp.jpg', sampleJpeg);
      XFileCache.set('local_post1.jpg', sampleJpeg);
      XFileCache.set('local_post2.png', samplePng);
      addTearDown(XFileCache.clear);

      final supabaseUploads = <String>[];
      final r2Keys = <String>[];
      final deletedR2Keys = <String>[];
      int batchCalls = 0;

      final supabaseHttp = _MockHttpClient((req, body) async {
        if (req.url.path.contains('/functions/v1/r2-presign')) {
          final decoded = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
          if (decoded['action'] == 'delete') {
            deletedR2Keys.add(decoded['key'] as String);
            return http.Response(
              jsonEncode({'deleted': true}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (decoded['action'] == 'upload_batch') {
            batchCalls++;
            final rawItems = decoded['items'] as List;
            final respItems = rawItems.map((entry) {
              final m = entry as Map<String, dynamic>;
              final key = m['key'] as String;
              r2Keys.add(key);
              return {
                'key': key,
                'uploadUrl': 'https://acct.r2.cloudflarestorage.com/aroundu-media/$key?sig=1',
                'publicUrl': 'https://media.aroundu.app/$key',
              };
            }).toList();
            return http.Response(
              jsonEncode({'items': respItems}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          final key = decoded['key'] as String;
          r2Keys.add(key);
          return http.Response(
            jsonEncode({
              'uploadUrl': 'https://acct.r2.cloudflarestorage.com/aroundu-media/$key?sig=1',
              'publicUrl': 'https://media.aroundu.app/$key',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.url.path.contains('/storage/v1/object/avatars/')) {
          supabaseUploads.add(req.url.path);
          return http.Response(
            jsonEncode({'Key': req.url.path}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200);
      });

      final r2Http = _MockHttpClient((req, body) async {
        if (req.method == 'PUT') return http.Response('', 200);
        return http.Response('', 404);
      });

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: supabaseHttp,
      );
      final storage = StorageService(client: client, httpClient: r2Http);

      final result = await storage.uploadProfileMedia(
        uid: 'user-123',
        profilePicture: 'local_pfp.jpg',
        posts: ['local_post1.jpg', 'local_post2.png'],
      );

      expect(supabaseUploads, isEmpty);
      expect(batchCalls, equals(1));
      expect(r2Keys, hasLength(3));
      expect(r2Keys[0], startsWith('profiles/guest/user-123_pfp_'));
      expect(r2Keys[0], endsWith('.jpg'));
      expect(r2Keys[1], startsWith('posts/guest/user-123_post_0_'));
      expect(r2Keys[1], endsWith('.jpg'));
      expect(r2Keys[2], startsWith('posts/guest/user-123_post_1_'));
      expect(r2Keys[2], endsWith('.png'));
      expect(result.profilePictureUrl, startsWith('https://media.aroundu.app/profiles/'));
      expect(result.postUrls, hasLength(2));
      expect(result.postUrls.every((u) => u.startsWith('https://media.aroundu.app/posts/')), isTrue);
      expect(result.allPictures, equals([result.profilePictureUrl!, ...result.postUrls]));

      // Custom domain learned at runtime is also recognized by deleteImageByUrl.
      await storage.deleteImageByUrl(result.profilePictureUrl);
      await storage.deleteImageByUrl(result.postUrls.first);
      expect(deletedR2Keys, equals([r2Keys[0], r2Keys[1]]));
      storage.dispose();
    });

    test('uploadProfileMedia keeps retained custom-domain URLs without re-uploading them (fresh session)', () async {
      XFileCache.set('local_pfp.jpg', sampleJpeg);
      addTearDown(XFileCache.clear);

      final r2Keys = <String>[];
      final supabaseHttp = _MockHttpClient((req, body) async {
        if (req.url.path.contains('/functions/v1/r2-presign')) {
          final decoded = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
          final key = decoded['key'] as String;
          r2Keys.add(key);
          return http.Response(
            jsonEncode({
              'uploadUrl': 'https://acct.r2.cloudflarestorage.com/aroundu-media/$key?sig=1',
              'publicUrl': 'https://media.aroundu.app/$key',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200);
      });

      final r2Http = _MockHttpClient((req, body) async {
        if (req.method == 'PUT') return http.Response('', 200);
        return http.Response('', 404);
      });

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: supabaseHttp,
      );
      final storage = StorageService(client: client, httpClient: r2Http);

      // Changing the PFP (new local pick) while keeping an existing post
      // already hosted on the custom R2 domain must not throw
      // "Untrusted external image URL" in a fresh session.
      final result = await storage.uploadProfileMedia(
        uid: 'user-123',
        profilePicture: 'local_pfp.jpg',
        posts: const ['https://media.aroundu.app/posts/user-123/old.jpg'],
      );

      expect(result.profilePictureUrl, startsWith('https://media.aroundu.app/profiles/'));
      expect(
        result.postUrls,
        equals(['https://media.aroundu.app/posts/user-123/old.jpg']),
      );
      // Only the new local PFP was uploaded; the retained post passed through.
      expect(r2Keys, hasLength(1));
      expect(r2Keys.first, startsWith('profiles/guest/user-123_pfp_'));
      storage.dispose();
    });

    test('uploadProfileMedia imports a legacy external PFP into AroundU storage instead of rejecting it', () async {
      XFileCache.set('local_post1.jpg', sampleJpeg);
      addTearDown(XFileCache.clear);

      final downloadedUrls = <Uri>[];
      final supabaseHttp = _MockHttpClient((req, body) async {
        if (req.url.path.contains('/functions/v1/r2-presign')) {
          final decoded = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
          final key = decoded['key'] as String;
          return http.Response(
            jsonEncode({
              'uploadUrl': 'https://acct.r2.cloudflarestorage.com/aroundu-media/$key?sig=1',
              'publicUrl': 'https://media.aroundu.app/$key',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200);
      });

      final r2Http = _MockHttpClient((req, body) async {
        if (req.method == 'PUT') return http.Response('', 200);
        if (req.method == 'GET') {
          downloadedUrls.add(req.url);
          return http.Response.bytes(sampleJpeg, 200);
        }
        return http.Response('', 404);
      });

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: supabaseHttp,
      );
      final storage = StorageService(client: client, httpClient: r2Http);

      // Legacy profile whose PFP is still an external (old OAuth) URL:
      // saving must import it into AroundU storage so the profile keeps
      // its mandatory PFP + post instead of failing as "untrusted".
      final result = await storage.uploadProfileMedia(
        uid: 'user-123',
        profilePicture: 'https://lh3.googleusercontent.com/a/photo',
        posts: const ['local_post1.jpg'],
      );

      expect(downloadedUrls, hasLength(1));
      expect(downloadedUrls.first.host, equals('lh3.googleusercontent.com'));
      expect(result.profilePictureUrl, startsWith('https://media.aroundu.app/profiles/'));
      expect(result.postUrls, hasLength(1));
      expect(result.postUrls.first, startsWith('https://media.aroundu.app/posts/'));
      expect(result.allPictures, equals([result.profilePictureUrl!, ...result.postUrls]));
      storage.dispose();
    });

    test('ChatRepository.deleteProximityRoom invokes delete_room_media before deleting room', () async {
      final callOrder = <String>[];

      final supabaseHttp = _MockHttpClient((req, body) async {
        if (req.url.path.contains('/functions/v1/r2-presign')) {
          final decoded = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
          callOrder.add('r2:${decoded['action']}:${decoded['roomId']}');
          return http.Response(
            jsonEncode({'deleted': true, 'deletedCount': 1}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.method == 'DELETE' && req.url.path.contains('/rest/v1/proximity_rooms')) {
          callOrder.add('db:delete_room');
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
      });

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: supabaseHttp,
      );
      final storage = StorageService(client: client);
      final chatRepo = ChatRepository(client: client, storageService: storage);

      await chatRepo.deleteProximityRoom('room-42');

      expect(callOrder, equals(['r2:delete_room_media:room-42', 'db:delete_room']));
      storage.dispose();
    });

    test('ChatRepository.uploadChatImage routes chat photos to Cloudflare R2', () async {
      final presignKeys = <String>[];
      int supabaseUploads = 0;

      final supabaseHttp = _MockHttpClient((req, body) async {
        if (req.url.path.contains('/functions/v1/r2-presign')) {
          final decoded = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
          final key = decoded['key'] as String;
          presignKeys.add(key);
          return http.Response(
            jsonEncode({
              'uploadUrl': 'https://acct.r2.cloudflarestorage.com/aroundu-media/$key',
              'publicUrl': 'https://pub-test.r2.dev/$key',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.url.path.contains('/storage/v1/object/')) {
          supabaseUploads++;
        }
        return http.Response('{}', 200);
      });

      final r2Http = _MockHttpClient((req, body) async {
        return req.method == 'PUT' ? http.Response('', 200) : http.Response('', 404);
      });

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: supabaseHttp,
      );
      final storage = StorageService(client: client, httpClient: r2Http);
      final chatRepo = ChatRepository(client: client, storageService: storage);

      final chatUrl = await chatRepo.uploadChatImage(
        matchId: 'match-1',
        filePath: 'pic.jpg',
        fileBytes: sampleJpeg,
        fileName: 'pic.jpg',
      );

      expect(supabaseUploads, equals(0));
      expect(presignKeys, equals(['chats/guest/pic.jpg']));
      expect(chatUrl, equals('https://pub-test.r2.dev/chats/guest/pic.jpg'));
      storage.dispose();
    });

    test('UserRepository.deleteUserStorageData triggers both Supabase and R2 cleanup', () async {
      final r2Actions = <String>[];
      final supabaseListPrefixes = <String>[];

      final supabaseHttp = _MockHttpClient((req, body) async {
        if (req.url.path.contains('/storage/v1/object/list/avatars')) {
          final decoded = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
          supabaseListPrefixes.add(decoded['prefix']?.toString() ?? '');
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }
        if (req.url.path.contains('/functions/v1/r2-presign')) {
          final decoded = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
          r2Actions.add(decoded['action']?.toString() ?? '');
          return http.Response(
            jsonEncode({'deleted': true, 'deletedCount': 2}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
      });

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: supabaseHttp,
      );
      final storage = StorageService(client: client);
      final userRepo = UserRepository(client: client, storageService: storage);

      await userRepo.deleteUserStorageData('u-99');

      expect(
        supabaseListPrefixes,
        containsAll(['u-99', 'profiles/u-99', 'chats/u-99']),
      );
      expect(r2Actions, equals(['delete_user_media']));
      storage.dispose();
    });

    test('uploadProfileMedia falls back to single presign calls if upload_batch is unsupported (400)', () async {
      XFileCache.set('fb_pfp.jpg', sampleJpeg);
      XFileCache.set('fb_post.png', samplePng);
      addTearDown(XFileCache.clear);

      final actions = <String>[];
      final supabaseHttp = _MockHttpClient((req, body) async {
        if (req.url.path.contains('/functions/v1/r2-presign')) {
          final decoded = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
          final action = decoded['action']?.toString() ?? '';
          actions.add(action);
          if (action == 'upload_batch') {
            return http.Response(
              jsonEncode({'error': 'Unsupported action'}),
              400,
              headers: {'content-type': 'application/json'},
            );
          }
          final key = decoded['key'] as String;
          return http.Response(
            jsonEncode({
              'uploadUrl': 'https://acct.r2.cloudflarestorage.com/aroundu-media/$key',
              'publicUrl': 'https://pub-test.r2.dev/$key',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200);
      });

      final r2Http = _MockHttpClient((req, _) async {
        expect(req.headers['cache-control'], equals('public, max-age=31536000, immutable'));
        return http.Response('', 200);
      });

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: supabaseHttp,
      );
      final storage = StorageService(client: client, httpClient: r2Http);

      final result = await storage.uploadProfileMedia(
        uid: 'u-fb',
        profilePicture: 'fb_pfp.jpg',
        posts: ['fb_post.png'],
      );

      expect(actions, equals(['upload_batch', 'upload', 'upload']));
      expect(result.profilePictureUrl, contains('profiles/guest/u-fb_pfp_'));
      expect(result.postUrls, hasLength(1));
      storage.dispose();
    });

    test('StorageService.deleteMatchR2MediaBetweenUsers cleans up R2 match chat media cleanly', () async {
      final callOrder = <String>[];

      final supabaseHttp = _MockHttpClient((req, body) async {
        if (req.method == 'GET' && req.url.path.contains('/rest/v1/matches')) {
          callOrder.add('db:find_matches');
          return http.Response(
            jsonEncode([{'id': 'match-99'}]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.url.path.contains('/functions/v1/r2-presign')) {
          final decoded = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
          callOrder.add('r2:${decoded['action']}:${decoded['matchId']}');
          return http.Response(
            jsonEncode({'deleted': true, 'deletedCount': 3}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
      });

      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: supabaseHttp,
      );
      final storage = StorageService(client: client);

      await storage.deleteMatchR2MediaBetweenUsers('u-1', 'u-2');

      expect(
        callOrder,
        equals(['db:find_matches', 'r2:delete_match_media:match-99']),
      );
      storage.dispose();
    });
  });
}
