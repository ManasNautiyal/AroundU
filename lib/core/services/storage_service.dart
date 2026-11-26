import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/supabase_config.dart';
import '../widgets/image_helper.dart';

part 'storage_service.g.dart';

class StorageUploadException implements Exception {
  final String message;
  const StorageUploadException(this.message);

  @override
  String toString() => message;
}

/// Unified Object Storage Service for AroundU.
///
/// Priority Architecture:
/// 1. Cloudflare R2 via server-issued presigned PUT URL (`R2_PRESIGN_ENDPOINT`
///    or Supabase Edge Function `r2-presign` when `USE_R2_PRESIGN=true`),
///    avoiding embedded R2 secrets in client binaries and giving $0 egress.
/// 2. Supabase Storage (`avatars` bucket) with long-lived Cache-Control headers.
class StorageService {
  static const String _r2PresignEndpoint = String.fromEnvironment(
    'R2_PRESIGN_ENDPOINT',
    defaultValue: '',
  );
  static const bool _useR2EdgeFunction = bool.fromEnvironment(
    'USE_R2_PRESIGN',
    defaultValue: false,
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

  /// Recommended client compression bounds to keep storage and CDN egress lean.
  static const double profileImageMaxDim = 960;
  static const double chatImageMaxDim = 1280;
  static const int uploadImageQuality = 78;

  final SupabaseClient? _overrideClient;
  final http.Client _httpClient;
  final bool _ownsHttpClient;

  StorageService({
    SupabaseClient? client,
    http.Client? httpClient,
  })  : _overrideClient = client,
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  SupabaseClient get _client => _overrideClient ?? SupabaseConfig.client;

  bool get _isR2PresignConfigured =>
      _r2PresignEndpoint.isNotEmpty || _useR2EdgeFunction;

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
    if (uri.host.toLowerCase() != publicDomain.toLowerCase()) return null;
    final path = uri.path.startsWith('/') ? uri.path.substring(1) : uri.path;
    return path.isNotEmpty ? path : null;
  }

  /// Uploads a local image file or bytes and returns the public CDN URL.
  Future<String> uploadImage({
    required String filePath,
    String folder = 'profiles',
    String? fileName,
    Uint8List? fileBytes,
  }) async {
    final cleanPath = filePath.trim();
    if (cleanPath.startsWith('http://') ||
        cleanPath.startsWith('https://') ||
        cleanPath.startsWith('base64:') ||
        cleanPath.startsWith('data:image/')) {
      return cleanPath;
    }

    final Uint8List bytes;
    final String targetFileName;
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
      targetFileName =
          fileName ?? '${DateTime.now().millisecondsSinceEpoch}_image.jpg';
    } else {
      final file = File(
        cleanPath.startsWith('file://') ? cleanPath.substring(7) : cleanPath,
      );
      if (!await file.exists()) {
        throw StorageUploadException(
          'Selected image file does not exist at $filePath',
        );
      }
      bytes = fileBytes ?? await file.readAsBytes();
      targetFileName = fileName ??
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
    final key = '$folder/$uid/$targetFileName';

    // 1. Server-issued presigned upload to Cloudflare R2 ($0 egress, zero client secrets)
    if (_isR2PresignConfigured) {
      try {
        final r2Url = await _uploadViaPresignedUrl(
          bytes: bytes,
          key: key,
          contentType: detectedContentType,
        );
        if (r2Url != null) {
          return r2Url;
        }
      } catch (e) {
        debugPrint(
          '[StorageService] R2 presigned upload error ($e). Falling back to Supabase Storage.',
        );
      }
    }

    // 2. Supabase Storage fallback with 1-year CDN Cache-Control
    try {
      if (_overrideClient != null || SupabaseConfig.isConfigured) {
        final bucket = _client.storage.from('avatars');
        const options = FileOptions(
          cacheControl: _immutableCacheControl,
          upsert: true,
        );
        final typedOptions = FileOptions(
          contentType: detectedContentType,
          cacheControl: options.cacheControl,
          upsert: options.upsert,
        );
        try {
          await bucket.uploadBinary(key, bytes, fileOptions: typedOptions);
        } on StorageException catch (se) {
          if (se.message.toLowerCase().contains('not found') ||
              se.statusCode == '404') {
            try {
              await _client.storage.createBucket(
                'avatars',
                const BucketOptions(public: true),
              );
              await bucket.uploadBinary(key, bytes, fileOptions: typedOptions);
            } catch (_) {}
          } else {
            rethrow;
          }
        }
        final downloadUrl = bucket.getPublicUrl(key);
        debugPrint(
          '[StorageService] Uploaded to Supabase Storage: $downloadUrl',
        );
        return downloadUrl;
      }
    } catch (e) {
      debugPrint('[StorageService] Supabase Storage upload error ($e).');
    }

    // 3. Tightened Data URL fallback only when unconfigured/explicitly enabled
    const int maxInlineBytes = 128 * 1024;
    if ((_allowInlineBase64Fallback || !SupabaseConfig.isConfigured) &&
        bytes.length <= maxInlineBytes) {
      try {
        final base64Data = base64Encode(bytes);
        debugPrint(
          '[StorageService] Inline Data URL fallback (bytes: ${bytes.length}).',
        );
        return 'data:$detectedContentType;base64,$base64Data';
      } catch (_) {}
    }

    throw const StorageUploadException(
      'Failed to upload image to storage. Please choose a smaller image or check your connection.',
    );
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
      }
      return null;
    }

    if (_useR2EdgeFunction) {
      final res = await _client.functions.invoke('r2-presign', body: body);
      if (res.status >= 200 && res.status < 300 && res.data is Map) {
        return Map<String, dynamic>.from(res.data as Map);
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
    final publicUrl = presign['publicUrl']?.toString() ?? 'https://$_r2PublicDomain/$key';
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

    debugPrint(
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
        final r2Key = extractR2ObjectKey(cleanUrl);
        if (r2Key != null) {
          await _callPresignService({
            'action': 'delete',
            'key': r2Key,
          });
        }
      }
    } catch (e) {
      debugPrint('[StorageService] Orphan media cleanup skipped: $e');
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
