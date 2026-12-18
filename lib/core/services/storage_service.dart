import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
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

class _PreparedUpload {
  final String key;
  final Uint8List bytes;
  final String contentType;

  const _PreparedUpload({
    required this.key,
    required this.bytes,
    required this.contentType,
  });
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
  static const Uuid _uuid = Uuid();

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

  SupabaseClient? get overrideClient => _overrideClient;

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
      return '${_uuid.v4()}_image.jpg';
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

  /// Detects a raster image MIME type from magic bytes, or null when the
  /// bytes are not a recognised raster image.
  static String? _detectRasterContentType(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46) {
      return 'image/gif';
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
      return 'image/webp';
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
      return 'image/jpeg';
    }
    return null;
  }

  /// Downloads an existing remote photo and returns its bytes only when it
  /// is a size-bounded raster image. Used to import legacy external photos
  /// (e.g. an old OAuth avatar or a previous CDN domain) into AroundU
  /// storage instead of rejecting the whole profile save.
  Future<Uint8List?> _downloadRasterBytes(String url) async {
    try {
      final res = await _httpClient
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 20));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final bytes = res.bodyBytes;
      if (bytes.isEmpty || bytes.length > maxR2UploadBytes) return null;
      if (_detectRasterContentType(bytes) == null) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// Builds a prepared upload from in-memory bytes (shared by local files
  /// and imported remote photos).
  Future<({String? resolvedUrl, _PreparedUpload? upload})>
  _preparedUploadFromBytes({
    required Uint8List bytes,
    required String folder,
    String? fileName,
  }) async {
    final detectedContentType =
        _detectRasterContentType(bytes) ?? 'image/jpeg';
    final extension = switch (detectedContentType) {
      'image/png' => '.png',
      'image/webp' => '.webp',
      'image/gif' => '.gif',
      _ => '.jpg',
    };
    String uid = 'guest';
    try {
      uid = _client.auth.currentUser?.id ?? 'guest';
    } catch (_) {}
    final safeFolder = _sanitizeFolder(folder);
    final safeFileName = _sanitizeFileName(
      fileName ?? '${_uuid.v4()}_image$extension',
    );
    final key = '$safeFolder/$uid/$safeFileName';
    return (
      resolvedUrl: null,
      upload: _PreparedUpload(
        key: key,
        bytes: bytes,
        contentType: detectedContentType,
      ),
    );
  }

  Future<({String? resolvedUrl, _PreparedUpload? upload})> _prepareUploadPayload({
    required String filePath,
    String folder = 'posts',
    String? fileName,
    Uint8List? fileBytes,
  }) async {
    final cleanPath = filePath.trim();
    if (cleanPath.startsWith('http://')) {
      throw const StorageUploadException(
        'Insecure HTTP image URLs are not supported.',
      );
    }
    if (cleanPath.startsWith('https://')) {
      if (isSafeNetworkMediaUrl(
            cleanPath,
            expectedR2Domain: _normalizeDomain(_r2PublicDomain),
          ) ||
          _extractKnownR2ObjectKey(cleanPath) != null) {
        return (resolvedUrl: cleanPath, upload: null);
      }
      // Not on trusted AroundU storage (yet): this is an existing photo
      // retained from the user's profile — a legacy external/OAuth avatar
      // or a previous CDN domain not yet learned this session. Import it
      // into AroundU storage (raster-validated) instead of failing the
      // whole save, so the profile always keeps its mandatory PFP + photo
      // and changing the PFP during account creation always works. Local
      // picks never reach this branch (they are file paths / blob URLs).
      final downloaded = await _downloadRasterBytes(cleanPath);
      if (downloaded == null) {
        throw const StorageUploadException(
          'One of your existing photos could not be verified. Please pick a new photo for it.',
        );
      }
      return await _preparedUploadFromBytes(
        bytes: downloaded,
        folder: folder,
        fileName: fileName,
      );
    }
    if (cleanPath.startsWith('data:')) {
      if (!isSafeRasterDataUrl(cleanPath)) {
        throw const StorageUploadException(
          'Only raster image data URLs are supported.',
        );
      }
      return (resolvedUrl: cleanPath, upload: null);
    }
    if (cleanPath.startsWith('base64:')) {
      return (resolvedUrl: cleanPath, upload: null);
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
      rawFileName = fileName ?? '${_uuid.v4()}_image.jpg';
    } else {
      if (fileBytes != null) {
        bytes = fileBytes;
        rawFileName = fileName ??
            '${_uuid.v4()}_${cleanPath.split(RegExp(r'[/\\]')).last}';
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
            '${_uuid.v4()}_${file.path.split(Platform.pathSeparator).last}';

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

    return (
      resolvedUrl: null,
      upload: _PreparedUpload(
        key: key,
        bytes: bytes,
        contentType: detectedContentType,
      ),
    );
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
    final prepared = await _prepareUploadPayload(
      filePath: filePath,
      folder: folder,
      fileName: fileName,
      fileBytes: fileBytes,
    );
    if (prepared.resolvedUrl != null) {
      return prepared.resolvedUrl!;
    }
    final payload = prepared.upload!;

    if (target == StorageTarget.supabase) {
      return _uploadProfilePictureToSupabase(
        key: payload.key,
        bytes: payload.bytes,
        contentType: payload.contentType,
      );
    }

    return _uploadOtherPictureToR2(
      key: payload.key,
      bytes: payload.bytes,
      contentType: payload.contentType,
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
  ///
  /// When 2 or more local images need uploading, batches presigned URL generation
  /// into a single `upload_batch` Edge Function call to cut invocation & DB cost.
  Future<UploadedProfileMedia> uploadProfileMedia({
    required String uid,
    String? profilePicture,
    List<String> posts = const [],
  }) async {
    Future<({String? resolvedUrl, _PreparedUpload? upload})> prepareSlot(
      String path,
      String slot,
      String folder,
    ) async {
      final cached = XFileCache.get(path) ?? XFileCache.get(path.trim());
      final ext = _resolveExtension(path: path, bytes: cached);
      return await _prepareUploadPayload(
        filePath: path,
        fileBytes: cached,
        folder: folder,
        fileName: '${uid}_${slot}_${_uuid.v4()}$ext',
      );
    }

    bool isRemoteRef(String path) {
      final trimmed = path.trim();
      return trimmed.startsWith('https://') ||
          trimmed.startsWith('data:') ||
          trimmed.startsWith('base64:');
    }

    Future<Map<String, String>> uploadPending(
      List<_PreparedUpload> pending,
    ) async {
      if (pending.length == 1) {
        final single = pending.first;
        return {
          single.key: await _uploadOtherPictureToR2(
            key: single.key,
            bytes: single.bytes,
            contentType: single.contentType,
          ),
        };
      }
      if (pending.length >= 2) {
        return await _uploadBatchToR2(pending);
      }
      return const {};
    }

    final hasPfp = profilePicture != null && profilePicture.trim().isNotEmpty;

    // Phase 1: prepare + upload newly picked local files first. Their
    // presign responses register this session's R2 public domain, so
    // retained photos already on that domain pass through untouched in
    // phase 2 instead of being rejected (or re-uploaded) in a fresh
    // session — e.g. when changing the PFP during account creation while
    // keeping an existing post.
    final preparedPostsByIndex =
        List<({String? resolvedUrl, _PreparedUpload? upload})?>.filled(
          posts.length,
          null,
        );
    ({String? resolvedUrl, _PreparedUpload? upload})? preparedPfp;

    final localPending = <_PreparedUpload>[];
    if (hasPfp && !isRemoteRef(profilePicture)) {
      preparedPfp = await prepareSlot(profilePicture, 'pfp', 'profiles');
      if (preparedPfp.upload != null) localPending.add(preparedPfp.upload!);
    }
    final localPostEntries = posts.asMap().entries
        .where((entry) => !isRemoteRef(entry.value))
        .toList();
    final preparedLocalPosts = await Future.wait(
      localPostEntries.map(
        (entry) => prepareSlot(entry.value, 'post_${entry.key}', 'posts'),
      ),
    );
    for (var i = 0; i < localPostEntries.length; i++) {
      preparedPostsByIndex[localPostEntries[i].key] = preparedLocalPosts[i];
      final upload = preparedLocalPosts[i].upload;
      if (upload != null) localPending.add(upload);
    }

    final uploadedByKey = <String, String>{};
    uploadedByKey.addAll(await uploadPending(localPending));

    // Phase 2: retained remote references. Trusted ones (including the
    // domain learned in phase 1) pass through as-is; legacy external
    // photos are downloaded, raster-validated and imported into AroundU
    // storage by _prepareUploadPayload.
    final remotePending = <_PreparedUpload>[];
    if (hasPfp && preparedPfp == null) {
      preparedPfp = await prepareSlot(profilePicture, 'pfp', 'profiles');
      if (preparedPfp.upload != null) {
        remotePending.add(preparedPfp.upload!);
      }
    }
    final remotePostEntries = posts.asMap().entries
        .where((entry) => isRemoteRef(entry.value))
        .toList();
    final preparedRemotePosts = await Future.wait(
      remotePostEntries.map(
        (entry) => prepareSlot(entry.value, 'post_${entry.key}', 'posts'),
      ),
    );
    for (var i = 0; i < remotePostEntries.length; i++) {
      preparedPostsByIndex[remotePostEntries[i].key] = preparedRemotePosts[i];
      final upload = preparedRemotePosts[i].upload;
      if (upload != null) remotePending.add(upload);
    }
    uploadedByKey.addAll(await uploadPending(remotePending));

    final preparedPosts = preparedPostsByIndex
        .map((p) => p ?? (resolvedUrl: null, upload: null))
        .toList();

    final uploadedProfilePic = preparedPfp == null
        ? null
        : (preparedPfp.resolvedUrl ?? uploadedByKey[preparedPfp.upload!.key]);

    final rawUploadedPosts = <String>[
      for (final p in preparedPosts)
        p.resolvedUrl ?? uploadedByKey[p.upload!.key] ?? '',
    ];

    final List<String> uploadedPosts = rawUploadedPosts
        .where((p) => p.isNotEmpty && p != uploadedProfilePic)
        .toList();

    // No empty-slot sentinel: a profile picture is mandatory, so the
    // picture list is simply [profilePicture, ...posts] when present.
    final List<String> finalPictures = [];
    if (uploadedProfilePic != null && uploadedProfilePic.isNotEmpty) {
      finalPictures.add(uploadedProfilePic);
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
      'Couldn\'t upload your photo. Try a smaller one or check your connection.',
    );
  }

  Future<String> _uploadOtherPictureToR2({
    required String key,
    required Uint8List bytes,
    required String contentType,
  }) async {
    if (bytes.length > maxR2UploadBytes) {
      throw const StorageUploadException(
        'Photo must be under 10 MB.',
      );
    }

    if (!_isR2PresignConfigured) {
      final inlineFallback = _tryInlineDataUrlFallback(
        bytes: bytes,
        contentType: contentType,
      );
      if (inlineFallback != null) return inlineFallback;

      throw const StorageUploadException(
        'Photo upload isn\'t available right now.',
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
      'Couldn\'t upload photo. Check your connection and try again.',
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
      final endpointUri = Uri.tryParse(_r2PresignEndpoint);
      final host = endpointUri?.host.toLowerCase() ?? '';
      final isLocalHost = host == 'localhost' || host == '127.0.0.1';
      if (endpointUri == null ||
          host.isEmpty ||
          (endpointUri.scheme.toLowerCase() != 'https' && !isLocalHost)) {
        appLog('[StorageService] Unsafe R2 presign endpoint scheme rejected.');
        return null;
      }
      String? token;
      try {
        token = _client.auth.currentSession?.accessToken;
      } catch (_) {}
      final res = await _httpClient.post(
        endpointUri,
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

  Future<Map<String, String>> _uploadBatchToR2(
    List<_PreparedUpload> uploads,
  ) async {
    for (final u in uploads) {
      if (u.bytes.length > maxR2UploadBytes) {
        throw const StorageUploadException(
          'Photo must be under 10 MB.',
        );
      }
    }

    if (!_isR2PresignConfigured) {
      final fallback = <String, String>{};
      for (final u in uploads) {
        final inline = _tryInlineDataUrlFallback(
          bytes: u.bytes,
          contentType: u.contentType,
        );
        if (inline == null) {
          throw const StorageUploadException(
            'Photo upload isn\'t available right now.',
          );
        }
        fallback[u.key] = inline;
      }
      return fallback;
    }

    const batchSize = 10;
    final uploadedUrls = <String, String>{};

    for (var i = 0; i < uploads.length; i += batchSize) {
      final chunk = uploads.sublist(
        i,
        i + batchSize > uploads.length ? uploads.length : i + batchSize,
      );

      Map<String, dynamic>? batchResp;
      bool fallbackToSingle = false;
      try {
        batchResp = await _callPresignService({
          'action': 'upload_batch',
          'items': [
            for (final item in chunk)
              {
                'key': item.key,
                'contentType': item.contentType,
                'sizeBytes': item.bytes.length,
              },
          ],
        });
      } on FunctionException catch (fe) {
        final detailsStr = '${fe.details}'.toLowerCase();
        if (fe.status == 400 && detailsStr.contains('unsupported action')) {
          fallbackToSingle = true;
        } else {
          appLog(
            '[StorageService] r2-presign batch error (${fe.status}): ${fe.details}',
          );
          rethrow;
        }
      }

      final rawItems = batchResp?['items'];
      if (!fallbackToSingle && rawItems is List && rawItems.length == chunk.length) {
        final normalizedDomain = _normalizeDomain(_r2PublicDomain);
        final byKey = {for (final u in chunk) u.key: u};
        final results = await Future.wait(
          rawItems.map((entry) async {
            if (entry is! Map) {
              throw const StorageUploadException(
                'Couldn\'t upload photos. Please try again.',
              );
            }
            final key = entry['key']?.toString() ?? '';
            final uploadUrl = entry['uploadUrl']?.toString() ?? '';
            final payload = byKey[key];
            if (payload == null || uploadUrl.isEmpty) {
              throw const StorageUploadException(
                'Couldn\'t upload photos. Please try again.',
              );
            }
            final publicUrl = entry['publicUrl']?.toString() ??
                'https://$normalizedDomain/$key';
            final putOk = await _putPresignedBytes(
              uploadUrl: uploadUrl,
              bytes: payload.bytes,
              contentType: payload.contentType,
            );
            if (!putOk) {
              throw const StorageUploadException(
                'Couldn\'t upload photo. Check your connection and try again.',
              );
            }
            _rememberUploadedDomain(publicUrl);
            appLog('[StorageService] Uploaded media to Cloudflare R2: $publicUrl');
            return MapEntry(key, publicUrl);
          }),
        );
        uploadedUrls.addEntries(results);
        continue;
      }

      // Fallback when connected to a legacy single-item r2-presign deployment.
      final singleEntries = await Future.wait(
        chunk.map((item) async {
          final url = await _uploadOtherPictureToR2(
            key: item.key,
            bytes: item.bytes,
            contentType: item.contentType,
          );
          return MapEntry(item.key, url);
        }),
      );
      uploadedUrls.addEntries(singleEntries);
    }

    return uploadedUrls;
  }

  void _rememberUploadedDomain(String publicUrl) {
    final host = Uri.tryParse(publicUrl)?.host.toLowerCase() ?? '';
    if (host.isNotEmpty) {
      _knownR2Domains.add(host);
      registerTrustedMediaHost(host);
    }
  }

  Future<bool> _putPresignedBytes({
    required String uploadUrl,
    required Uint8List bytes,
    required String contentType,
  }) async {
    final parsedUpload = Uri.tryParse(uploadUrl);
    if (parsedUpload == null ||
        parsedUpload.scheme.toLowerCase() != 'https' ||
        !parsedUpload.host.toLowerCase().endsWith('.r2.cloudflarestorage.com')) {
      appLog('[StorageService] Rejected unexpected presigned upload URL host.');
      return false;
    }

    final putResponse = await _httpClient.put(
      parsedUpload,
      headers: {
        'content-type': contentType,
        'cache-control': 'public, max-age=$_immutableCacheControl, immutable',
      },
      body: bytes,
    );

    if (putResponse.statusCode >= 200 && putResponse.statusCode < 300) {
      return true;
    }

    appLog(
      '[StorageService] R2 presigned PUT failed (${putResponse.statusCode}): ${putResponse.body}',
    );
    return false;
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

    final ok = await _putPresignedBytes(
      uploadUrl: uploadUrl,
      bytes: bytes,
      contentType: contentType,
    );
    if (ok) {
      _rememberUploadedDomain(publicUrl);
      return publicUrl;
    }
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

  Future<void> _deleteScopedR2Media({
    required String action,
    required String idKey,
    required String idValue,
    required String label,
    Map<String, dynamic>? extraBody,
  }) async {
    final trimmed = idValue.trim();
    if (!_isR2PresignConfigured || trimmed.isEmpty) return;
    try {
      await _callPresignService({
        'action': action,
        idKey: trimmed,
        ...?extraBody,
      });
    } catch (e) {
      appLog('[StorageService] $label R2 cleanup skipped: $e');
    }
  }

  /// Best-effort deletion of all Cloudflare R2 media uploaded in [roomId].
  Future<void> deleteRoomR2Media(String roomId) => _deleteScopedR2Media(
        action: 'delete_room_media',
        idKey: 'roomId',
        idValue: roomId,
        label: 'Room',
      );

  /// Best-effort deletion of all Cloudflare R2 media uploaded in [matchId].
  Future<void> deleteMatchR2Media(String matchId) => _deleteScopedR2Media(
        action: 'delete_match_media',
        idKey: 'matchId',
        idValue: matchId,
        label: 'Match',
      );

  /// Best-effort deletion of R2 media only for portions of [matchId] already
  /// deleted on both sides (or when the peer account is deleted).
  Future<void> deleteDeletedMatchR2Media(String matchId) => _deleteScopedR2Media(
        action: 'delete_match_media',
        idKey: 'matchId',
        idValue: matchId,
        label: 'Deleted match',
        extraBody: const {'deletedOnly': true},
      );

  /// Best-effort purge of R2 media inside any match between [uidA] and [uidB]
  /// before deleting the `matches` row.
  Future<void> deleteMatchR2MediaBetweenUsers(String uidA, String uidB) async {
    if (!_isR2PresignConfigured) return;
    try {
      final safeA = sanitizePostgrestId(uidA, label: 'uidA');
      final safeB = sanitizePostgrestId(uidB, label: 'uidB');
      final existingMatches = await _client
          .from('matches')
          .select('id')
          .or('and(user1_id.eq.$safeA,user2_id.eq.$safeB),and(user1_id.eq.$safeB,user2_id.eq.$safeA)');
      for (final row in existingMatches) {
        final matchId = row['id']?.toString() ?? '';
        if (matchId.isNotEmpty) {
          await deleteMatchR2Media(matchId);
        }
      }
    } catch (_) {}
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


