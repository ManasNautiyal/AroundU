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

/// Unified Object Storage Service for AroundU.
///
/// Priority Architecture:
/// 1. Cloudflare R2: Direct SigV4 signed upload ($0 egress costs, lightning fast CDN).
/// 2. Firebase Storage: Seamless fallback if R2 is unreachable.
/// 3. Compact Base64: Fallback for offline/local resilience.
class StorageService {
  final FirebaseStorage _storage;
  final FirebaseAuth _auth;

  // Cloudflare R2 Credentials & Configuration
  static const String _r2AccountId = '759627de875e00f6adbc95e0b2eb0b31';
  static const String _r2AccessKey = '2559fef0129203a0011a89f26711b3c9';
  static const String _r2SecretKey = 'a42fc37caeccd3c72fee5eca1f851885a19f55ab0f657b189afee086f008c00d';
  static const String _r2BucketName = 'aroundu-media';
  static const String _r2PublicDomain = 'pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev';

  StorageService({
    FirebaseStorage? storage,
    FirebaseAuth? auth,
  })  : _storage = storage ?? FirebaseStorage.instance,
        _auth = auth ?? FirebaseAuth.instance;

  /// Signs and uploads raw bytes directly to Cloudflare R2 using AWS SigV4.
  Future<String?> _uploadDirectToR2({
    required List<int> bytes,
    required String key,
    required String contentType,
  }) async {
    const host = '$_r2AccountId.r2.cloudflarestorage.com';
    const region = 'auto';
    const service = 's3';

    final now = DateTime.now().toUtc();
    String pad(int n) => n.toString().padLeft(2, '0');
    final dateStamp = '${now.year}${pad(now.month)}${pad(now.day)}';
    final amzDate = '${dateStamp}T${pad(now.hour)}${pad(now.minute)}${pad(now.second)}Z';

    final canonicalUri = '/$_r2BucketName/$key';
    final payloadHash = sha256.convert(bytes).toString();

    final headersToSign = <String, String>{
      'content-type': contentType,
      'host': host,
      'x-amz-content-sha256': payloadHash,
      'x-amz-date': amzDate,
    };

    final sortedKeys = headersToSign.keys.toList()..sort();
    final canonicalHeaders = sortedKeys.map((k) => '$k:${headersToSign[k]}\n').join();
    final signedHeaders = sortedKeys.join(';');

    final canonicalRequest = 'PUT\n$canonicalUri\n\n$canonicalHeaders\n$signedHeaders\n$payloadHash';
    final credentialScope = '$dateStamp/$region/$service/aws4_request';
    final stringToSign = 'AWS4-HMAC-SHA256\n$amzDate\n$credentialScope\n${sha256.convert(utf8.encode(canonicalRequest))}';

    List<int> hmacSha256(List<int> key, List<int> data) {
      return Hmac(sha256, key).convert(data).bytes;
    }

    final kDate = hmacSha256(utf8.encode('AWS4$_r2SecretKey'), utf8.encode(dateStamp));
    final kRegion = hmacSha256(kDate, utf8.encode(region));
    final kService = hmacSha256(kRegion, utf8.encode(service));
    final kSigning = hmacSha256(kService, utf8.encode('aws4_request'));

    final signature = Hmac(sha256, kSigning).convert(utf8.encode(stringToSign)).toString();
    final authHeader = 'AWS4-HMAC-SHA256 Credential=$_r2AccessKey/$credentialScope, SignedHeaders=$signedHeaders, Signature=$signature';

    final putUri = Uri.parse('https://$host$canonicalUri');
    final response = await http.put(
      putUri,
      headers: {
        if (!kIsWeb) 'Host': host,
        'Content-Type': contentType,
        'x-amz-date': amzDate,
        'x-amz-content-sha256': payloadHash,
        'Authorization': authHeader,
      },
      body: bytes,
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return 'https://$_r2PublicDomain/$key';
    }

    debugPrint('[StorageService] R2 direct upload returned ${response.statusCode}: ${response.body}');
    return null;
  }

  /// Uploads a local image file or bytes to Object Storage and returns the public CDN URL.
  Future<String> uploadImage({
    required String filePath,
    String folder = 'profiles',
    String? fileName,
    Uint8List? fileBytes,
  }) async {
    // If the path is already an online URL or encoded Base64, no upload is needed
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
      } else if (cleanPath.startsWith('blob:')) {
        try {
          final res = await http.get(Uri.parse(cleanPath));
          bytes = res.bodyBytes;
        } catch (e) {
          throw Exception('Unable to read selected image data: $e');
        }
      } else {
        throw Exception('Direct file path access is unsupported on Web. Pass fileBytes.');
      }
      targetFileName = fileName ?? '${DateTime.now().millisecondsSinceEpoch}_image.jpg';
    } else {
      final file = File(
        cleanPath.startsWith('file://') ? cleanPath.substring(7) : cleanPath,
      );
      if (!await file.exists()) {
        throw Exception('Selected image file does not exist at $filePath');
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

    final uid = _auth.currentUser?.uid ?? 'guest';
    final r2Key = '$folder/$uid/$targetFileName';

    // ── 1. Direct Cloudflare R2 Upload (Zero Egress Costs) ──
    try {
      final r2PublicUrl = await _uploadDirectToR2(
        bytes: bytes,
        key: r2Key,
        contentType: detectedContentType,
      );

      if (r2PublicUrl != null) {
        debugPrint('[StorageService] Successfully uploaded to Cloudflare R2: $r2PublicUrl');
        return r2PublicUrl;
      }
    } catch (e) {
      debugPrint('[StorageService] R2 upload error ($e). Falling back to Firebase Storage.');
    }

    // ── 2. Fallback to Firebase Storage ──
    try {
      final storageRef = _storage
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
      debugPrint('[StorageService] Firebase Storage upload error ($e). Falling back to Base64.');
    }

    // ── 3. Ultimate Fallback: Compact In-Document Base64 ──
    return await compressAndEncodeImage('', imageBytes: bytes, maxDimension: 480, quality: 65);
  }
}

@riverpod
StorageService storageService(StorageServiceRef ref) {
  return StorageService();
}
