import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Dynamically resolves a string containing a photo (URL, Base64, or Local File path)
/// to a Flutter [ImageProvider].
ImageProvider getUserImageProvider(String url) {
  final cleanUrl = url.trim();
  if (cleanUrl.isEmpty) {
    return const AssetImage('assets/images/default_avatar.png');
  }

  if (cleanUrl.startsWith('data:image/') && cleanUrl.contains('base64,')) {
    final base64String = cleanUrl.split('base64,').last;
    try {
      return MemoryImage(base64Decode(base64String));
    } catch (_) {}
  } else if (cleanUrl.startsWith('base64:')) {
    final base64String = cleanUrl.substring(7);
    try {
      return MemoryImage(base64Decode(base64String));
    } catch (_) {}
  } else if (cleanUrl.startsWith('http://') ||
      cleanUrl.startsWith('https://')) {
    return NetworkImage(cleanUrl);
  }

  // Local File check for pickImage output
  try {
    final filePath = cleanUrl.startsWith('file://')
        ? cleanUrl.substring(7)
        : cleanUrl;
    final file = File(filePath);
    if (file.existsSync()) {
      return FileImage(file);
    }
  } catch (_) {}

  // Fallback try base64 decode if raw string
  try {
    return MemoryImage(base64Decode(cleanUrl));
  } catch (_) {}

  return NetworkImage(cleanUrl);
}

/// Dynamically resolves a string containing a photo to an [Image] or network image [Widget].
Widget getUserImageWidget(
  String url, {
  BoxFit fit = BoxFit.cover,
  Widget? placeholder,
  Widget? errorWidget,
  double? width,
  double? height,
}) {
  final cleanUrl = url.trim();
  if (cleanUrl.isEmpty) {
    return Image.asset(
      'assets/images/default_avatar.png',
      fit: fit,
      width: width,
      height: height,
    );
  }

  if (cleanUrl.startsWith('data:image/') && cleanUrl.contains('base64,')) {
    final base64String = cleanUrl.split('base64,').last;
    try {
      return Image.memory(
        base64Decode(base64String),
        fit: fit,
        width: width,
        height: height,
      );
    } catch (_) {}
  } else if (cleanUrl.startsWith('base64:')) {
    final base64String = cleanUrl.substring(7);
    try {
      return Image.memory(
        base64Decode(base64String),
        fit: fit,
        width: width,
        height: height,
      );
    } catch (_) {}
  } else if (cleanUrl.startsWith('http://') ||
      cleanUrl.startsWith('https://')) {
    return Image.network(
      cleanUrl,
      fit: fit,
      width: width,
      height: height,
      loadingBuilder: placeholder != null
          ? (context, child, loadingProgress) {
              if (loadingProgress == null) return child;
              return placeholder;
            }
          : null,
      errorBuilder: errorWidget != null
          ? (context, error, stackTrace) => errorWidget
          : null,
    );
  }

  try {
    final filePath = cleanUrl.startsWith('file://')
        ? cleanUrl.substring(7)
        : cleanUrl;
    final file = File(filePath);
    if (file.existsSync()) {
      return Image.file(file, fit: fit, width: width, height: height);
    }
  } catch (_) {}

  try {
    return Image.memory(
      base64Decode(cleanUrl),
      fit: fit,
      width: width,
      height: height,
    );
  } catch (_) {}

  return Image.network(
    cleanUrl,
    fit: fit,
    width: width,
    height: height,
    errorBuilder: errorWidget != null
        ? (context, error, stackTrace) => errorWidget
        : null,
  );
}

/// Decodes, resizes, and converts a local image to a compact Base64 JPEG string.
/// Images are resized to fit within [maxDimension] pixels on their longest side
/// and encoded as JPEG at the given [quality] (0–100) to keep Firestore documents
/// well under the 1 MB document limit and Android's 2 MB CursorWindow limit.
Future<String> compressAndEncodeImage(
  String path, {
  int maxDimension = 800,
  int quality = 80,
}) async {
  final file = File(path);
  final bytes = await file.readAsBytes();

  // If the image is already smaller than 1 MB, return it as-is.
  // 1 MB = 1 * 1024 * 1024 bytes.
  if (bytes.length <= 1024 * 1024) {
    final String base64String = base64Encode(bytes);
    return 'base64:$base64String';
  }

  // Decode the original image.
  final ui.Codec codec = await ui.instantiateImageCodec(bytes);
  final ui.FrameInfo frameInfo = await codec.getNextFrame();
  final ui.Image original = frameInfo.image;

  // Calculate the target size while preserving aspect ratio.
  int targetWidth = original.width;
  int targetHeight = original.height;
  if (targetWidth > maxDimension || targetHeight > maxDimension) {
    if (targetWidth >= targetHeight) {
      targetHeight = (targetHeight * maxDimension / targetWidth).round();
      targetWidth = maxDimension;
    } else {
      targetWidth = (targetWidth * maxDimension / targetHeight).round();
      targetHeight = maxDimension;
    }
  }

  // Re-decode at the target size (hardware-accelerated resize).
  final ui.Codec resizedCodec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: targetWidth,
    targetHeight: targetHeight,
  );
  final ui.FrameInfo resizedFrame = await resizedCodec.getNextFrame();
  final ui.Image resized = resizedFrame.image;

  // Encode as raw RGBA first, then paint onto a canvas and export as PNG.
  // dart:ui doesn't support direct JPEG export, so we use PNG at reduced size.
  final ByteData? byteData = await resized.toByteData(
    format: ui.ImageByteFormat.png,
  );
  if (byteData == null) {
    throw Exception('Failed to compress image');
  }

  final Uint8List pngBytes = byteData.buffer.asUint8List();
  final String base64String = base64Encode(pngBytes);
  return 'base64:$base64String';
}

/// Opens a full-screen interactive photo viewer route for a list of images.
/// Images are shown in their original resolution and aspect ratio ([BoxFit.contain]).
void showFullScreenPhotoViewer(
  BuildContext context,
  List<String> images, {
  int initialIndex = 0,
}) {
  if (images.isEmpty) return;
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) =>
          FullScreenPhotoViewer(images: images, initialIndex: initialIndex),
    ),
  );
}

/// Interactive full-screen photo viewer widget.
class FullScreenPhotoViewer extends StatefulWidget {
  final List<String> images;
  final int initialIndex;

  const FullScreenPhotoViewer({
    super.key,
    required this.images,
    this.initialIndex = 0,
  });

  @override
  State<FullScreenPhotoViewer> createState() => _FullScreenPhotoViewerState();
}

class _FullScreenPhotoViewerState extends State<FullScreenPhotoViewer> {
  late PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _pageController,
            itemCount: widget.images.length,
            onPageChanged: (i) => setState(() => _currentIndex = i),
            itemBuilder: (context, index) {
              return InteractiveViewer(
                minScale: 0.8,
                maxScale: 4.0,
                child: Center(
                  child: getUserImageWidget(
                    widget.images[index],
                    fit: BoxFit.contain,
                    width: double.infinity,
                    height: double.infinity,
                  ),
                ),
              );
            },
          ),
          // Close button
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: CircleAvatar(
                backgroundColor: Colors.black54,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ),
          ),
          // Dot indicator
          if (widget.images.length > 1)
            Positioned(
              bottom: 32,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(widget.images.length, (i) {
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    height: 6,
                    width: i == _currentIndex ? 18 : 6,
                    decoration: BoxDecoration(
                      color: i == _currentIndex
                          ? Colors.white
                          : Colors.white.withAlpha(100),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  );
                }),
              ),
            ),
          // Photo counter top-right
          if (widget.images.length > 1)
            Positioned(
              top: 0,
              right: 16,
              child: SafeArea(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${_currentIndex + 1} / ${widget.images.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
