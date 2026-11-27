import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/supabase_config.dart';
import '../utils/input_sanitizer.dart';
import '../widgets/image_helper.dart';

part 'storage_service.g.dart';

class StorageUploadException implements Exception {
  final String message;
  const StorageUploadException(this.message);

  @override
  String toString() => message;
}

/// Target object storage backend for an uploaded media asset.
///
/// Only the primary profile picture (`pfp`) is stored in Supabase Object Storage
/// (`avatars` bucket). All other pictures (profile gallery posts and chat images)
/// are stored in Cloudflare R2.
enum StorageTarget {
  supabase,
  cloudflareR2,
}

/// Result of uploading profile media across Supabase Storage (PFP) and R2 (posts).
class UploadedProfileMedia {
  final String? profilePictureUrl;
  final List<String> postUrls;
  final List<String> allPictures;

  const UploadedProfileMedia({
    required this.profilePictureUrl,
    required this.postUrls,
    required this.allPictures,
  });
}

/// Unified Object Storage Service for AroundU.
///
/// Storage Strategy:
/// - All user media (profile pictures, gallery posts, direct chat & room chat
///   photos) -> Cloudflare R2 via server-issued presigned PUT URL
///   (`R2_PRESIGN_ENDPOINT` or Supabase Edge Function `r2-presign` when
///   `USE_R2_PRESIGN=true`), eliminating Supabase Storage egress ($0 R2 egress).
/// - Legacy Supabase Storage (`avatars` bucket) URLs remain readable and are
///   cleaned up automatically when replaced or on account deletion.
class StorageService {
  static const String _r2PresignEndpoint = String.fromEnvironment(
    'R2_PRESIGN_ENDPOINT',
    defaultValue: '',
  );
  static const bool _useR2EdgeFunction = bool.fromEnvironment(
    'USE_R2_PRESIGN',
    defaultValue: true,
  );
  static const String _r2PublicDomain = String.fromEnvironment(
    'R2_PUBLIC_DOMAIN',
    defaultValue: 'pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev',
  );
  static const bool _allowInlineBase64Fallback = bool.fromEnvironment(
    'ALLOW_INLINE_BASE64_FALLBACK',
    defaultValue: false,
  );
  static const String _immutableCacheControl = '31536000';
  static const int maxR2UploadBytes = 10 * 1024 * 1024; // 10 MB

  /// Recommended client compression bounds to keep storage and CDN egress lean.
  static const double profileImageMaxDim = 960;
  static const double chatImageMaxDim = 1280;
  static const int uploadImageQuality = 78;

  final SupabaseClient? _overrideClient;
  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final Set<String> _knownR2Domains = <String>{};

  StorageService({
    SupabaseClient? client,
    http.Client? httpClient,
  })  : _overrideClient = client,
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  SupabaseClient get _client => _overrideClient ?? SupabaseConfig.client;

  bool get _isR2PresignConfigured =>
      _r2PresignEndpoint.isNotEmpty || _useR2EdgeFunction;

  static String _normalizeDomain(String rawDomain) {
    return rawDomain
        .split('#')
        .first
        .trim()
        .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
        .replaceAll(RegExp(r'/+$'), '');
  }

  static String _sanitizeFileName(String rawName) {
    final sanitized = rawName
        .trim()
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        .replaceAll(RegExp(r'\.{2,}'), '.');
    if (sanitized.isEmpty || sanitized == '.') {
      return '${DateTime.now().millisecondsSinceEpoch}_image.jpg';
    }
    return sanitized;
  }

  static String _sanitizeFolder(String rawFolder) {
    final sanitized = rawFolder.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    return sanitized.isEmpty ? 'posts' : sanitized;
  }

  /// Extracts the storage object key inside [bucket] from a Supabase public/signed URL.
  @visibleForTesting
  static String? extractSupabaseObjectPath(
    String rawUrl, {
    String bucket = 'avatars',
  }) {
    final clean = rawUrl.trim();
    if (clean.isEmpty) return null;
    final uri = Uri.tryParse(clean);
    if (uri == null) return null;
    final markers = [
      '/storage/v1/object/public/$bucket/',
      '/storage/v1/object/sign/$bucket/',
    ];
    for (final marker in markers) {
      final idx = uri.path.indexOf(marker);
      if (idx != -1) {
        final key = uri.path.substring(idx + marker.length);
        if (key.isNotEmpty) return Uri.decodeComponent(key);
      }
    }
    return null;
  }

  /// Extracts the R2 object key from a public CDN URL on [publicDomain].
  @visibleForTesting
  static String? extractR2ObjectKey(
    String rawUrl, {
    String publicDomain = _r2PublicDomain,
  }) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.host.isEmpty) return null;
    final normalizedDomain = _normalizeDomain(publicDomain);
    if (normalizedDomain.isEmpty ||
        uri.host.toLowerCase() != normalizedDomain.toLowerCase()) {
      return null;
    }
    final path = uri.path.startsWith('/') ? uri.path.substring(1) : uri.path;
    return path.isNotEmpty ? Uri.decodeComponent(path) : null;
  }

  String? _extractKnownR2ObjectKey(String rawUrl) {
    final configuredMatch = extractR2ObjectKey(rawUrl);
    if (configuredMatch != null) return configuredMatch;

    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.host.isEmpty) return null;
    final hostLower = uri.host.toLowerCase();
    if (_knownR2Domains.contains(hostLower) || hostLower.endsWith('.r2.dev')) {
      final path = uri.path.startsWith('/') ? uri.path.substring(1) : uri.path;
      return path.isNotEmpty ? Uri.decodeComponent(path) : null;
    }
    return null;
  }

  /// Uploads a local image file or bytes to the designated [target] storage
  /// backend and returns its public URL.
  ///
  /// - [StorageTarget.supabase]: Strictly uploads to Supabase Storage (`avatars`).
  ///   Reserved exclusively for user profile pictures (PFPs).
  /// - [StorageTarget.cloudflareR2] (default): Strictly uploads to Cloudflare R2
  ///   via presigned URL without falling back to Supabase Storage.
  Future<String> uploadImage({
    required String filePath,
    String folder = 'posts',
    String? fileName,
    Uint8List? fileBytes,
    StorageTarget target = StorageTarget.cloudflareR2,
  }) async {
    final cleanPath = filePath.trim();
    if (cleanPath.startsWith('http://')) {
      throw const StorageUploadException(
        'Insecure HTTP image URLs are not supported.',
      );
    }
    if (cleanPath.startsWith('https://')) {
      if (!isSafeNetworkMediaUrl(
            cleanPath,
            allowOAuthAvatar: true,
            expectedR2Domain: _normalizeDomain(_r2PublicDomain),
          ) &&
          _extractKnownR2ObjectKey(cleanPath) == null) {
        throw const StorageUploadException(
          'Untrusted external image URL.',
        );
      }
      return cleanPath;
    }
    if (cleanPath.startsWith('data:')) {
      if (!isSafeRasterDataUrl(cleanPath)) {
        throw const StorageUploadException(
          'Only raster image data URLs are supported.',
        );
      }
      return cleanPath;
    }
    if (cleanPath.startsWith('base64:')) {
      return cleanPath;
    }

    final Uint8List bytes;
    final String rawFileName;
    String detectedContentType = 'image/jpeg';

    if (kIsWeb) {
      if (fileBytes != null) {
        bytes = fileBytes;
      } else if (XFileCache.get(cleanPath) != null) {
        bytes = XFileCache.get(cleanPath)!;
      } else if (XFileCache.get(filePath) != null) {
        bytes = XFileCache.get(filePath)!;
      } else if (cleanPath.startsWith('blob:')) {
        try {
          final res = await _httpClient.get(Uri.parse(cleanPath));
          bytes = res.bodyBytes;
        } catch (e) {
          throw StorageUploadException('Unable to read selected image data: $e');
        }
      } else {
        throw const StorageUploadException(
          'Direct file path access is unsupported on Web. Pass fileBytes.',
        );
      }
      rawFileName =
          fileName ?? '${DateTime.now().millisecondsSinceEpoch}_image.jpg';
    } else {
      if (fileBytes != null) {
        bytes = fileBytes;
        rawFileName = fileName ??
            '${DateTime.now().millisecondsSinceEpoch}_${cleanPath.split(RegExp(r'[/\\]')).last}';
        final lowerPath = cleanPath.toLowerCase();
        if (lowerPath.endsWith('.png')) {
          detectedContentType = 'image/png';
        } else if (lowerPath.endsWith('.webp')) {
          detectedContentType = 'image/webp';
        } else if (lowerPath.endsWith('.gif')) {
          detectedContentType = 'image/gif';
        }
      } else {
        final file = File(
          cleanPath.startsWith('file://') ? cleanPath.substring(7) : cleanPath,
        );
        if (!await file.exists()) {
          throw StorageUploadException(
            'Selected image file does not exist at $filePath',
          );
        }
        bytes = await file.readAsBytes();
        rawFileName = fileName ??
            '${DateTime.now().millisecondsSinceEpoch}_${file.path.split(Platform.pathSeparator).last}';

        final lowerPath = file.path.toLowerCase();
        if (lowerPath.endsWith('.png')) {
          detectedContentType = 'image/png';
        } else if (lowerPath.endsWith('.webp')) {
          detectedContentType = 'image/webp';
        } else if (lowerPath.endsWith('.gif')) {
          detectedContentType = 'image/gif';
        }
      }
    }

    // Auto-detect MIME type from magic bytes (robust across both Web & Mobile)
    if (bytes.length >= 4) {
      if (bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4E &&
          bytes[3] == 0x47) {
        detectedContentType = 'image/png';
      } else if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
        detectedContentType = 'image/gif';
      } else if (bytes.length >= 12 &&
          bytes[0] == 0x52 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46 &&
          bytes[3] == 0x46 &&
          bytes[8] == 0x57 &&
          bytes[9] == 0x45 &&
          bytes[10] == 0x42 &&
          bytes[11] == 0x50) {
        detectedContentType = 'image/webp';
      } else if (bytes[0] == 0xFF && bytes[1] == 0xD8) {
        detectedContentType = 'image/jpeg';
      }
    }

    String uid = 'guest';
    try {
      uid = _client.auth.currentUser?.id ?? 'guest';
    } catch (_) {}
    final safeFolder = _sanitizeFolder(folder);
    final safeFileName = _sanitizeFileName(rawFileName);
    final key = '$safeFolder/$uid/$safeFileName';

    if (target == StorageTarget.supabase) {
      return _uploadProfilePictureToSupabase(
        key: key,
        bytes: bytes,
        contentType: detectedContentType,
      );
    }

    return _uploadOtherPictureToR2(
      key: key,
      bytes: bytes,
      contentType: detectedContentType,
    );
  }

  static String _resolveExtension({
    required String path,
    Uint8List? bytes,
  }) {
    if (bytes != null && bytes.length >= 4) {
      if (bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4E &&
          bytes[3] == 0x47) {
        return '.png';
      }
      if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
        return '.gif';
      }
      if (bytes.length >= 12 &&
          bytes[0] == 0x52 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46 &&
          bytes[3] == 0x46 &&
          bytes[8] == 0x57 &&
          bytes[9] == 0x45 &&
          bytes[10] == 0x42 &&
          bytes[11] == 0x50) {
        return '.webp';
      }
      if (bytes[0] == 0xFF && bytes[1] == 0xD8) {
        return '.jpg';
      }
    }
    final lower = path.trim().toLowerCase();
    if (lower.endsWith('.png')) return '.png';
    if (lower.endsWith('.webp')) return '.webp';
    if (lower.endsWith('.gif')) return '.gif';
    return '.jpg';
  }

  /// Uploads profile picture and gallery posts to Cloudflare R2 ($0 egress)
  /// cleanly for both onboarding and profile editing.
  Future<UploadedProfileMedia> uploadProfileMedia({
    required String uid,
    String? profilePicture,
    List<String> posts = const [],
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch;

    Future<String> uploadSlot(
      String path,
      String slot, {
      required StorageTarget target,
      required String folder,
    }) async {
      final cached = XFileCache.get(path) ?? XFileCache.get(path.trim());
      final ext = _resolveExtension(path: path, bytes: cached);
      return await uploadImage(
        filePath: path,
        fileBytes: cached,
        folder: folder,
        fileName: '${uid}_${slot}_$ts$ext',
        target: target,
      );
    }

    String? uploadedProfilePic;
    if (profilePicture != null && profilePicture.trim().isNotEmpty) {
      uploadedProfilePic = await uploadSlot(
        profilePicture,
        'pfp',
        target: StorageTarget.cloudflareR2,
        folder: 'profiles',
      );
    }

    final List<String> rawUploadedPosts = await Future.wait(
      posts.asMap().entries.map(
            (entry) => uploadSlot(
              entry.value,
              'post_${entry.key}',
              target: StorageTarget.cloudflareR2,
              folder: 'posts',
            ),
          ),
    );

    final List<String> uploadedPosts = rawUploadedPosts
        .where((p) => p.isNotEmpty && p != uploadedProfilePic)
        .toList();

    final List<String> finalPictures = [];
    if (uploadedProfilePic != null && uploadedProfilePic.isNotEmpty) {
      finalPictures.add(uploadedProfilePic);
      finalPictures.addAll(uploadedPosts);
    } else if (uploadedPosts.isNotEmpty) {
      finalPictures.add('');
      finalPictures.addAll(uploadedPosts);
    }

    return UploadedProfileMedia(
      profilePictureUrl: uploadedProfilePic,
      postUrls: uploadedPosts,
      allPictures: finalPictures,
    );
  }

  Future<String> _uploadProfilePictureToSupabase({
    required String key,
    required Uint8List bytes,
    required String contentType,
  }) async {
    try {
      if (_overrideClient != null || SupabaseConfig.isConfigured) {
        final bucket = _client.storage.from('avatars');
        final typedOptions = FileOptions(
          contentType: contentType,
          cacheControl: _immutableCacheControl,
          upsert: true,
        );
        try {
          await bucket.uploadBinary(key, bytes, fileOptions: typedOptions);
        } on StorageException catch (se) {
          if (se.message.toLowerCase().contains('not found') ||
              se.statusCode == '404') {
            await _client.storage.createBucket(
              'avatars',
              const BucketOptions(public: true),
            );
            await bucket.uploadBinary(key, bytes, fileOptions: typedOptions);
          } else {
            rethrow;
          }
        }
        final downloadUrl = bucket.getPublicUrl(key);
        appLog(
          '[StorageService] Uploaded PFP to Supabase Storage: $downloadUrl',
        );
        return downloadUrl;
      }
    } catch (e) {
      appLog('[StorageService] Supabase Storage PFP upload error ($e).');
    }

    final inlineFallback = _tryInlineDataUrlFallback(
      bytes: bytes,
      contentType: contentType,
    );
    if (inlineFallback != null) return inlineFallback;

    throw const StorageUploadException(
      'Failed to upload profile picture to storage. Please choose a smaller image or check your connection.',
    );
  }

  Future<String> _uploadOtherPictureToR2({
    required String key,
    required Uint8List bytes,
    required String contentType,
  }) async {
    if (bytes.length > maxR2UploadBytes) {
      throw const StorageUploadException(
        'Image exceeds the 10 MB upload limit. Please choose a smaller image.',
      );
    }

    if (!_isR2PresignConfigured) {
      final inlineFallback = _tryInlineDataUrlFallback(
        bytes: bytes,
        contentType: contentType,
      );
      if (inlineFallback != null) return inlineFallback;

      throw const StorageUploadException(
        'Cloudflare R2 upload endpoint is not configured.',
      );
    }

    try {
      final r2Url = await _uploadViaPresignedUrl(
        bytes: bytes,
        key: key,
        contentType: contentType,
      );
      if (r2Url != null) {
        final host = Uri.tryParse(r2Url)?.host.toLowerCase() ?? '';
        if (host.isNotEmpty) {
          _knownR2Domains.add(host);
          registerTrustedMediaHost(host);
        }
        appLog('[StorageService] Uploaded media to Cloudflare R2: $r2Url');
        return r2Url;
      }
    } on StorageUploadException {
      rethrow;
    } catch (e) {
      appLog(
        '[StorageService] Cloudflare R2 upload error ($e). Ensure Supabase Edge Function "r2-presign" is deployed, R2 secrets are set, and R2 CORS allows PUT.',
      );
    }

    final inlineFallback = _tryInlineDataUrlFallback(
      bytes: bytes,
      contentType: contentType,
    );
    if (inlineFallback != null) return inlineFallback;

    throw const StorageUploadException(
      'Failed to upload image to Cloudflare R2 storage. Please check your connection and try again.',
    );
  }

  String? _tryInlineDataUrlFallback({
    required Uint8List bytes,
    required String contentType,
  }) {
    const int maxInlineBytes = 128 * 1024;
    final allowUnconfigured =
        _overrideClient == null && !SupabaseConfig.isConfigured;
    if ((_allowInlineBase64Fallback || allowUnconfigured) &&
        bytes.length <= maxInlineBytes) {
      try {
        final base64Data = base64Encode(bytes);
        appLog(
          '[StorageService] Inline Data URL fallback (bytes: ${bytes.length}).',
        );
        return 'data:$contentType;base64,$base64Data';
      } catch (_) {}
    }
    return null;
  }

  Future<Map<String, dynamic>?> _callPresignService(
    Map<String, dynamic> body,
  ) async {
    if (_r2PresignEndpoint.isNotEmpty) {
      String? token;
      try {
        token = _client.auth.currentSession?.accessToken;
      } catch (_) {}
      final res = await _httpClient.post(
        Uri.parse(_r2PresignEndpoint),
        headers: {
          'content-type': 'application/json',
          if (token != null && token.isNotEmpty) 'authorization': 'Bearer $token',
        },
        body: jsonEncode(body),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } else {
        appLog(
          '[StorageService] R2 presign endpoint failed (${res.statusCode}): ${res.body}',
        );
      }
      return null;
    }

    if (_useR2EdgeFunction) {
      try {
        final res = await _client.functions.invoke('r2-presign', body: body);
        if (res.status >= 200 && res.status < 300) {
          if (res.data is Map) {
            return Map<String, dynamic>.from(res.data as Map);
          }
          if (res.data is String && (res.data as String).trim().isNotEmpty) {
            final decoded = jsonDecode(res.data as String);
            if (decoded is Map) return Map<String, dynamic>.from(decoded);
          }
        }
        appLog(
          '[StorageService] r2-presign unexpected response (${res.status}): ${res.data}',
        );
      } on FunctionException catch (fe) {
        appLog(
          '[StorageService] r2-presign Edge Function error (${fe.status}): ${fe.details}',
        );
        rethrow;
      }
    }
    return null;
  }

  Future<String?> _uploadViaPresignedUrl({
    required Uint8List bytes,
    required String key,
    required String contentType,
  }) async {
    final presign = await _callPresignService({
      'action': 'upload',
      'key': key,
      'contentType': contentType,
      'sizeBytes': bytes.length,
    });
    if (presign == null) return null;

    final uploadUrl = presign['uploadUrl']?.toString() ?? '';
    final normalizedDomain = _normalizeDomain(_r2PublicDomain);
    final publicUrl = presign['publicUrl']?.toString() ??
        'https://$normalizedDomain/$key';
    if (uploadUrl.isEmpty) return null;

    final putResponse = await _httpClient.put(
      Uri.parse(uploadUrl),
      headers: {
        'content-type': contentType,
        'cache-control': 'public, max-age=$_immutableCacheControl, immutable',
      },
      body: bytes,
    );

    if (putResponse.statusCode >= 200 && putResponse.statusCode < 300) {
      return publicUrl;
    }

    appLog(
      '[StorageService] R2 presigned PUT failed (${putResponse.statusCode}): ${putResponse.body}',
    );
    return null;
  }

  /// Best-effort deletion of an uploaded media object (Supabase Storage or R2)
  /// so replaced photos or deleted messages do not accumulate orphan storage cost.
  Future<void> deleteImageByUrl(String? rawUrl) async {
    if (rawUrl == null || rawUrl.trim().isEmpty) return;
    final cleanUrl = rawUrl.trim();
    if (cleanUrl.startsWith('data:') || cleanUrl.startsWith('base64:')) return;

    try {
      final supabaseKey = extractSupabaseObjectPath(cleanUrl);
      if (supabaseKey != null) {
        await _client.storage.from('avatars').remove([supabaseKey]);
        return;
      }

      if (_isR2PresignConfigured) {
        final r2Key = _extractKnownR2ObjectKey(cleanUrl);
        if (r2Key != null) {
          await _callPresignService({
            'action': 'delete',
            'key': r2Key,
          });
        }
      }
    } catch (e) {
      appLog('[StorageService] Orphan media cleanup skipped: $e');
    }
  }

  /// Best-effort deletion of all Cloudflare R2 media owned by the signed-in user.
  Future<void> deleteUserR2Media() async {
    if (!_isR2PresignConfigured) return;
    try {
      await _callPresignService({
        'action': 'delete_user_media',
      });
    } catch (e) {
      appLog('[StorageService] User R2 cleanup skipped: $e');
    }
  }

  /// Best-effort deletion of all Cloudflare R2 media uploaded in [roomId].
  Future<void> deleteRoomR2Media(String roomId) async {
    if (!_isR2PresignConfigured || roomId.trim().isEmpty) return;
    try {
      await _callPresignService({
        'action': 'delete_room_media',
        'roomId': roomId.trim(),
      });
    } catch (e) {
      appLog('[StorageService] Room R2 cleanup skipped: $e');
    }
  }

  void dispose() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }
}

@riverpod
StorageService storageService(StorageServiceRef ref) {
  final service = StorageService();
  ref.onDispose(service.dispose);
  return service;
}
