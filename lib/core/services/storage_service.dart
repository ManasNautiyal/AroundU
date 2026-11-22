import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riverpod_annotation/riverpod_annotation.dart';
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
/// 1. Cloudflare R2: Direct SigV4 signed PUT request ($0 egress costs, lightning fast CDN).
/// 2. Firebase Storage: Seamless secondary fallback if R2 is unreachable.
class StorageService {
  static const String _r2AccountId = String.fromEnvironment(
    'R2_ACCOUNT_ID',
    defaultValue: '759627de875e00f6adbc95e0b2eb0b31',
  );
  static const String _r2AccessKeyId = String.fromEnvironment(
    'R2_ACCESS_KEY_ID',
    defaultValue: '2559fef0129203a0011a89f26711b3c9',
  );
  static const String _r2SecretAccessKey = String.fromEnvironment(
    'R2_SECRET_ACCESS_KEY',
    defaultValue:
        'a42fc37caeccd3c72fee5eca1f851885a19f55ab0f657b189afee086f008c00d',
  );
  static const String _r2Bucket = String.fromEnvironment(
    'R2_BUCKET_NAME',
    defaultValue: 'aroundu-media',
  );
  static const String _r2PublicDomain = String.fromEnvironment(
    'R2_PUBLIC_DOMAIN',
    defaultValue: 'pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev',
  );

  final FirebaseStorage? storage;
  final FirebaseAuth? auth;

  StorageService({
    this.storage,
    this.auth,
  });

  /// Uploads a local image file or bytes to Cloudflare R2 Object Storage and returns the public CDN URL.
  Future<String> uploadImage({
    required String filePath,
    String folder = 'profiles',
    String? fileName,
    Uint8List? fileBytes,
  }) async {
    // If the path is already an online URL, no upload is needed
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
          final res = await http.get(Uri.parse(cleanPath));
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
        throw StorageUploadException('Selected image file does not exist at $filePath');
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
      if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) {
        detectedContentType = 'image/png';
      } else if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
        detectedContentType = 'image/gif';
      } else if (bytes.length >= 12 &&
          bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 &&
          bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50) {
        detectedContentType = 'image/webp';
      } else if (bytes[0] == 0xFF && bytes[1] == 0xD8) {
        detectedContentType = 'image/jpeg';
      }
    }

    String uid = 'guest';
    try {
      uid = (auth ?? FirebaseAuth.instance).currentUser?.uid ?? 'guest';
    } catch (_) {}
    final key = '$folder/$uid/$targetFileName';

    // ── 1. Cloudflare R2 Direct SigV4 Upload (Zero Egress Costs & Direct CDN) ──
    try {
      final r2Url = await _uploadToR2(
        bytes: bytes,
        key: key,
        contentType: detectedContentType,
      );
      if (r2Url != null) {
        return r2Url;
      }
    } catch (e) {
      debugPrint('[StorageService] R2 direct upload error ($e). Falling back to Firebase Storage.');
    }

    // ── 2. Fallback to Firebase Storage ──
    try {
      final storageInstance = storage ?? FirebaseStorage.instance;
      final storageRef = storageInstance
          .ref()
          .child(folder)
          .child(uid)
          .child(targetFileName);

      final uploadTask = await storageRef.putData(
        bytes,
        SettableMetadata(contentType: detectedContentType),
      );
      final downloadUrl = await uploadTask.ref.getDownloadURL();
      debugPrint('[StorageService] Successfully uploaded to Firebase Storage: $downloadUrl');
      return downloadUrl;
    } catch (e) {
      debugPrint('[StorageService] Firebase Storage upload error ($e).');
    }

    // ── 3. Web Data URL Fallback (guarantees web desktop users are never blocked) ──
    if (kIsWeb) {
      try {
        final base64Data = base64Encode(bytes);
        // Only allow if reasonable size (<= 500KB) to remain safely within Firestore document limits
        if (base64Data.length < 500000) {
          debugPrint('[StorageService] Falling back to Web Data URL for image.');
          return 'data:$detectedContentType;base64,$base64Data';
        }
      } catch (_) {}
    }

    throw const StorageUploadException(
      'Failed to upload image to object storage. Please check your network connection and try again.',
    );
  }

  /// Direct AWS Signature Version 4 upload to Cloudflare R2 object storage.
  ///
  /// Designed to be 100% compliant with browser security rules (CORS & forbidden headers):
  /// - Excludes `content-length` from signed headers (browser manages content-length).
  /// - Signs `host` (mandatory for S3/R2) but omits `host` from `http.put` headers map
  ///   (browsers forbid manual `host` header manipulation; browser sets host automatically).
  /// - Only passes CORS-permitted headers in the PUT request:
  ///   `authorization`, `content-type`, `x-amz-date`, `x-amz-content-sha256`.
  Future<String?> _uploadToR2({
    required Uint8List bytes,
    required String key,
    required String contentType,
  }) async {
    try {
      final now = DateTime.now().toUtc();
      final formatted =
          now.toIso8601String().replaceAll(RegExp(r'[-:]'), '').split('.').first;
      final amzDate = '${formatted}Z';
      final dateStamp = amzDate.substring(0, 8);
      final host = '$_r2AccountId.r2.cloudflarestorage.com';

      final payloadHash = sha256.convert(bytes).toString();

      final canonicalHeaders =
          'content-type:$contentType\nhost:$host\nx-amz-content-sha256:$payloadHash\nx-amz-date:$amzDate\n';
      const signedHeaders =
          'content-type;host;x-amz-content-sha256;x-amz-date';

      final canonicalRequest =
          'PUT\n/$_r2Bucket/$key\n\n$canonicalHeaders\n$signedHeaders\n$payloadHash';
      final canonicalRequestHash =
          sha256.convert(utf8.encode(canonicalRequest)).toString();

      final credentialScope = '$dateStamp/auto/s3/aws4_request';
      final stringToSign =
          'AWS4-HMAC-SHA256\n$amzDate\n$credentialScope\n$canonicalRequestHash';

      Uint8List hmacSha256(List<int> key, List<int> data) {
        return Uint8List.fromList(Hmac(sha256, key).convert(data).bytes);
      }

      final kDate = hmacSha256(
        utf8.encode('AWS4$_r2SecretAccessKey'),
        utf8.encode(dateStamp),
      );
      final kRegion = hmacSha256(kDate, utf8.encode('auto'));
      final kService = hmacSha256(kRegion, utf8.encode('s3'));
      final kSigning = hmacSha256(kService, utf8.encode('aws4_request'));
      final signature =
          Hmac(sha256, kSigning).convert(utf8.encode(stringToSign)).toString();

      final authHeader =
          'AWS4-HMAC-SHA256 Credential=$_r2AccessKeyId/$credentialScope, SignedHeaders=$signedHeaders, Signature=$signature';

      final uri = Uri.parse('https://$host/$_r2Bucket/$key');
      final response = await http.put(
        uri,
        headers: {
          'content-type': contentType,
          'x-amz-date': amzDate,
          'x-amz-content-sha256': payloadHash,
          'authorization': authHeader,
        },
        body: bytes,
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final publicUrl = 'https://$_r2PublicDomain/$key';
        debugPrint('[StorageService] Successfully uploaded to R2: $publicUrl');
        return publicUrl;
      }

      debugPrint(
        '[StorageService] R2 SigV4 upload failed (${response.statusCode}): ${response.body}',
      );
      return null;
    } catch (e, stack) {
      debugPrint('[StorageService] R2 upload exception: $e\n$stack');
      return null;
    }
  }
}

@riverpod
StorageService storageService(StorageServiceRef ref) {
  return StorageService();
}
