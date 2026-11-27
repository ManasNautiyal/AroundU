import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../utils/input_sanitizer.dart';

/// In-memory LRU cache for decoded Base64 image bytes to prevent repeated
/// synchronous decoding on the UI thread during scrolling/rebuilding.
class _Base64ImageCache {
  static const int _maxEntries = 80;
  static final Map<String, Uint8List> _cache = {};

  static Uint8List? get(String key) => _cache[key];

  static void set(String key, Uint8List bytes) {
    if (_cache.length >= _maxEntries) {
      // Evict oldest entry (LinkedHashMap maintains insertion order)
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = bytes;
  }

  static Uint8List decodeAndCache(String base64String) {
    final cached = get(base64String);
    if (cached != null) return cached;
    final bytes = base64Decode(base64String);
    set(base64String, bytes);
    return bytes;
  }
}

/// In-memory cache for picked XFile image bytes (especially critical on Flutter Web
/// where local filesystem access is unavailable and blob: URLs can be fragile/transient).
class XFileCache {
  static const int _maxEntries = 50;
  static final Map<String, Uint8List> _cache = {};

  static Uint8List? get(String path) => _cache[path];

  static void set(String path, Uint8List bytes) {
    if (_cache.length >= _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[path] = bytes;
  }

  static void remove(String path) {
    _cache.remove(path);
  }

  static void clear() {
    _cache.clear();
  }
}

/// Precaches a list of image URLs or Base64 payloads into Flutter's image cache.
void precacheUserImages(BuildContext context, Iterable<String> urls) {
  for (final url in urls) {
    final clean = url.trim();
    if (clean.isNotEmpty) {
      try {
        precacheImage(getUserImageProvider(clean), context);
      } catch (_) {}
    }
  }
}

/// Dynamically resolves a string containing a photo (URL, Base64, or Local File path)
/// to a Flutter [ImageProvider].
ImageProvider getUserImageProvider(String url) {
  final cleanUrl = url.trim();
  if (cleanUrl.isEmpty) {
    return const AssetImage('assets/images/default_avatar.png');
  }

  // In-memory XFile cache check (works reliably on Web and Mobile)
  final cachedXFileBytes = XFileCache.get(cleanUrl);
  if (cachedXFileBytes != null) {
    return MemoryImage(cachedXFileBytes);
  }

  if (isSafeRasterDataUrl(cleanUrl)) {
    final base64String = cleanUrl.split('base64,').last;
    try {
      return MemoryImage(_Base64ImageCache.decodeAndCache(base64String));
    } catch (_) {}
  } else if (cleanUrl.startsWith('data:')) {
    // Reject non-raster data URLs (e.g. data:image/svg+xml)
    return const AssetImage('assets/images/default_avatar.png');
  } else if (cleanUrl.startsWith('base64:')) {
    final base64String = cleanUrl.substring(7);
    try {
      return MemoryImage(_Base64ImageCache.decodeAndCache(base64String));
    } catch (_) {}
  } else if (cleanUrl.startsWith('https://')) {
    if (!isSafeNetworkMediaUrl(cleanUrl, allowOAuthAvatar: true)) {
      return const AssetImage('assets/images/default_avatar.png');
    }
    return CachedNetworkImageProvider(cleanUrl);
  } else if (cleanUrl.startsWith('http://')) {
    // Reject insecure cleartext HTTP URLs
    return const AssetImage('assets/images/default_avatar.png');
  } else if (cleanUrl.startsWith('assets/')) {
    return AssetImage(cleanUrl);
  } else if (kIsWeb && cleanUrl.startsWith('blob:')) {
    return NetworkImage(cleanUrl);
  }

  // Local File check for pickImage output (mobile only)
  if (!kIsWeb) {
    try {
      final filePath = cleanUrl.startsWith('file://')
          ? cleanUrl.substring(7)
          : cleanUrl;
      final file = File(filePath);
      if (file.existsSync()) {
        return FileImage(file);
      }
    } catch (_) {}
  }

  // Fallback try base64 decode if raw string
  try {
    return MemoryImage(_Base64ImageCache.decodeAndCache(cleanUrl));
  } catch (_) {}

  return const AssetImage('assets/images/default_avatar.png');
}

/// Dynamically resolves a string containing a photo to an [Image] or network image [Widget].
Widget getUserImageWidget(
  String url, {
  BoxFit fit = BoxFit.cover,
  Widget? placeholder,
  Widget? errorWidget,
  double? width,
  double? height,
  int? memCacheWidth,
  int? memCacheHeight,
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

  final effectiveMemWidth = memCacheWidth ??
      ((width != null && width.isFinite && width < 600)
          ? (width * 2).toInt()
          : null);
  final effectiveMemHeight = memCacheHeight ??
      ((height != null && height.isFinite && height < 600)
          ? (height * 2).toInt()
          : null);

  // In-memory XFile cache check (works reliably on Web and Mobile)
  final cachedXFileBytes = XFileCache.get(cleanUrl);
  if (cachedXFileBytes != null) {
    return Image.memory(
      cachedXFileBytes,
      fit: fit,
      width: width,
      height: height,
      cacheWidth: effectiveMemWidth,
      cacheHeight: effectiveMemHeight,
    );
  }

  if (isSafeRasterDataUrl(cleanUrl)) {
    final base64String = cleanUrl.split('base64,').last;
    try {
      return Image.memory(
        _Base64ImageCache.decodeAndCache(base64String),
        fit: fit,
        width: width,
        height: height,
        cacheWidth: effectiveMemWidth,
        cacheHeight: effectiveMemHeight,
      );
    } catch (_) {}
  } else if (cleanUrl.startsWith('data:')) {
    return errorWidget ??
        Image.asset(
          'assets/images/default_avatar.png',
          fit: fit,
          width: width,
          height: height,
        );
  } else if (cleanUrl.startsWith('base64:')) {
    final base64String = cleanUrl.substring(7);
    try {
      return Image.memory(
        _Base64ImageCache.decodeAndCache(base64String),
        fit: fit,
        width: width,
        height: height,
        cacheWidth: effectiveMemWidth,
        cacheHeight: effectiveMemHeight,
      );
    } catch (_) {}
  } else if (kIsWeb && cleanUrl.startsWith('blob:')) {
    return Image.network(
      cleanUrl,
      fit: fit,
      width: width,
      height: height,
      cacheWidth: effectiveMemWidth,
      cacheHeight: effectiveMemHeight,
      errorBuilder: (context, error, stackTrace) =>
          errorWidget ??
          Image.asset(
            'assets/images/default_avatar.png',
            fit: fit,
            width: width,
            height: height,
          ),
    );
  } else if (cleanUrl.startsWith('https://')) {
    if (!isSafeNetworkMediaUrl(cleanUrl, allowOAuthAvatar: true)) {
      return errorWidget ??
          Image.asset(
            'assets/images/default_avatar.png',
            fit: fit,
            width: width,
            height: height,
          );
    }
    return CachedNetworkImage(
      imageUrl: cleanUrl,
      fit: fit,
      width: width,
      height: height,
      memCacheWidth: effectiveMemWidth,
      memCacheHeight: effectiveMemHeight,
      placeholder: placeholder != null
          ? (context, url) => placeholder
          : (context, url) => Container(color: Colors.grey.shade900),
      errorWidget: errorWidget != null
          ? (context, url, error) => errorWidget
          : (context, url, error) => Image.asset(
                'assets/images/default_avatar.png',
                fit: fit,
                width: width,
                height: height,
              ),
      fadeInDuration: const Duration(milliseconds: 200),
    );
  } else if (cleanUrl.startsWith('http://')) {
    return errorWidget ??
        Image.asset(
          'assets/images/default_avatar.png',
          fit: fit,
          width: width,
          height: height,
        );
  } else if (cleanUrl.startsWith('assets/')) {
    return Image.asset(
      cleanUrl,
      fit: fit,
      width: width,
      height: height,
    );
  }

  if (!kIsWeb) {
    try {
      final filePath = cleanUrl.startsWith('file://')
          ? cleanUrl.substring(7)
          : cleanUrl;
      final file = File(filePath);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: fit,
          width: width,
          height: height,
          cacheWidth: effectiveMemWidth,
          cacheHeight: effectiveMemHeight,
        );
      }
    } catch (_) {}
  }

  try {
    return Image.memory(
      _Base64ImageCache.decodeAndCache(cleanUrl),
      fit: fit,
      width: width,
      height: height,
      cacheWidth: effectiveMemWidth,
      cacheHeight: effectiveMemHeight,
    );
  } catch (_) {}

  return errorWidget ??
      Image.asset(
        'assets/images/default_avatar.png',
        fit: fit,
        width: width,
        height: height,
      );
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
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.escape) {
            Navigator.pop(context);
            return KeyEventResult.handled;
          } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            if (_pageController.hasClients && _currentIndex > 0) {
              _pageController.previousPage(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
              );
              return KeyEventResult.handled;
            }
          } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            if (_pageController.hasClients &&
                _currentIndex < widget.images.length - 1) {
              _pageController.nextPage(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
              );
              return KeyEventResult.handled;
            }
          }
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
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
                    tooltip: 'Close (Esc)',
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
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          // Symmetrical Photo Slide Arrows (Left & Right)
          if (widget.images.length > 1 &&
              (MediaQuery.sizeOf(context).width >= 600 || kIsWeb)) ...[
            if (_currentIndex > 0)
              Positioned(
                left: 16,
                top: 0,
                bottom: 0,
                child: Center(
                  child: Tooltip(
                    message: 'Previous Photo',
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black.withValues(alpha: 0.55),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.2),
                          width: 0.8,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black45,
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            if (_pageController.hasClients) {
                              _pageController.previousPage(
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeOutCubic,
                              );
                            }
                          },
                          child: const Center(
                            child: Icon(
                              Icons.chevron_left_rounded,
                              size: 26,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_currentIndex < widget.images.length - 1)
              Positioned(
                right: 16,
                top: 0,
                bottom: 0,
                child: Center(
                  child: Tooltip(
                    message: 'Next Photo',
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black.withValues(alpha: 0.55),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.2),
                          width: 0.8,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black45,
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            if (_pageController.hasClients) {
                              _pageController.nextPage(
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeOutCubic,
                              );
                            }
                          },
                          child: const Center(
                            child: Icon(
                              Icons.chevron_right_rounded,
                              size: 26,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    ),
  );
}
}
