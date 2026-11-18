import 'dart:io';
import 'package:cloud_functions/cloud_functions.dart';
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
/// 1. Cloudflare R2: Cloud Function presigned URL ($0 egress costs, lightning fast CDN).
/// 2. Firebase Storage: Seamless fallback if R2 is unreachable.
/// 3. Compact Base64: Fallback for offline/local resilience.
class StorageService {
  final FirebaseStorage _storage;
  final FirebaseAuth _auth;

  StorageService({
    FirebaseStorage? storage,
    FirebaseAuth? auth,
  })  : _storage = storage ?? FirebaseStorage.instance,
        _auth = auth ?? FirebaseAuth.instance;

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

    // ── 1. Cloudflare R2 via Cloud Function Presigned URL (Zero Egress Costs) ──
    try {
      final callable = FirebaseFunctions.instance.httpsCallable('getR2UploadUrl');
      final result = await callable.call<Map<String, dynamic>>({
        'folder': folder,
        'fileName': targetFileName,
        'contentType': detectedContentType,
      });

      final data = Map<String, dynamic>.from(result.data);
      final storageProvider = data['storageProvider'] as String?;

      if (storageProvider == 'cloudflare_r2' && data['uploadUrl'] != null) {
        final uploadUrl = data['uploadUrl'] as String;
        final publicUrl = data['publicUrl'] as String;

        final response = await http.put(
          Uri.parse(uploadUrl),
          headers: {'Content-Type': detectedContentType},
          body: bytes,
        );

        if (response.statusCode >= 200 && response.statusCode < 300) {
          debugPrint('[StorageService] Successfully uploaded to R2 via presigned URL: $publicUrl');
          return publicUrl;
        }
        debugPrint('[StorageService] R2 presigned upload failed: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('[StorageService] R2 Cloud Function error ($e). Falling back to Firebase Storage.');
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
