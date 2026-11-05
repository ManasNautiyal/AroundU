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
/// Priority Architecture (Cost & Scalability Optimization):
/// 1. Cloudflare R2: $0 egress bandwidth (eliminates 100% of download costs).
/// 2. Firebase Storage: Seamless fallback if R2 credentials are not yet configured.
/// 3. Compact Base64: Fallback for offline/local resilience.
class StorageService {
  final FirebaseFunctions _functions;
  final FirebaseStorage _storage;
  final FirebaseAuth _auth;

  StorageService({
    FirebaseFunctions? functions,
    FirebaseStorage? storage,
    FirebaseAuth? auth,
  })  : _functions = functions ?? FirebaseFunctions.instance,
        _storage = storage ?? FirebaseStorage.instance,
        _auth = auth ?? FirebaseAuth.instance;

  /// Uploads a local image file to Object Storage and returns the public CDN URL.
  Future<String> uploadImage({
    required String filePath,
    String folder = 'profiles',
    String? fileName,
  }) async {
    // If the path is already an online URL or encoded Base64, no upload is needed
    final cleanPath = filePath.trim();
    if (cleanPath.startsWith('http://') ||
        cleanPath.startsWith('https://') ||
        cleanPath.startsWith('base64:') ||
        cleanPath.startsWith('data:image/')) {
      return cleanPath;
    }

    final file = File(
      cleanPath.startsWith('file://') ? cleanPath.substring(7) : cleanPath,
    );
    if (!await file.exists()) {
      throw Exception('Selected image file does not exist at $filePath');
    }

    final targetFileName = fileName ??
        '${DateTime.now().millisecondsSinceEpoch}_${file.path.split(Platform.pathSeparator).last}';

    final lowerPath = file.path.toLowerCase();
    String detectedContentType = 'image/jpeg';
    if (lowerPath.endsWith('.png')) {
      detectedContentType = 'image/png';
    } else if (lowerPath.endsWith('.webp')) {
      detectedContentType = 'image/webp';
    } else if (lowerPath.endsWith('.gif')) {
      detectedContentType = 'image/gif';
    }

    // ── 1. Attempt Cloudflare R2 Upload (Zero Egress Costs) ──
    try {
      final callable = _functions.httpsCallable('getR2UploadUrl');
      final result = await callable.call<Map<String, dynamic>>({
        'folder': folder,
        'fileName': targetFileName,
        'contentType': detectedContentType,
      });

      final data = Map<String, dynamic>.from(result.data);
      if (data['storageProvider'] == 'cloudflare_r2' &&
          data['uploadUrl'] != null &&
          data['publicUrl'] != null) {
        final uploadUrl = data['uploadUrl'] as String;
        final publicUrl = data['publicUrl'] as String;

        final bytes = await file.readAsBytes();
        final response = await http.put(
          Uri.parse(uploadUrl),
          headers: {'Content-Type': detectedContentType},
          body: bytes,
        );

        if (response.statusCode >= 200 && response.statusCode < 300) {
          debugPrint('[StorageService] Successfully uploaded to Cloudflare R2: $publicUrl');
          return publicUrl;
        }
      }
    } catch (e) {
      debugPrint('[StorageService] R2 upload unavailable ($e). Falling back to Firebase Storage.');
    }

    // ── 2. Fallback to Firebase Storage ──
    try {
      final uid = _auth.currentUser?.uid ?? 'guest';
      final storageRef = _storage
          .ref()
          .child(folder)
          .child(uid)
          .child(targetFileName);

      final uploadTask = await storageRef.putFile(
        file,
        SettableMetadata(contentType: 'image/jpeg'),
      );
      final downloadUrl = await uploadTask.ref.getDownloadURL();
      debugPrint('[StorageService] Successfully uploaded to Firebase Storage: $downloadUrl');
      return downloadUrl;
    } catch (e) {
      debugPrint('[StorageService] Firebase Storage upload error ($e). Falling back to Base64.');
    }

    // ── 3. Ultimate Fallback: Compact In-Document Base64 ──
    return await compressAndEncodeImage(file.path, maxDimension: 480, quality: 65);
  }
}

@riverpod
StorageService storageService(StorageServiceRef ref) {
  return StorageService();
}

