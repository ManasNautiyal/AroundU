import 'package:flutter/foundation.dart';

/// Logs diagnostic messages strictly in debug builds so release builds do not
/// leak error details, user identifiers, or internal state to device logs.
void appLog(String message) {
  if (kDebugMode) {
    debugPrint(message);
  }
}

final RegExp _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

final RegExp _safePostgrestIdPattern = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');

/// Returns true if [value] is a strictly formatted UUID string.
bool isValidUuid(String value) => _uuidPattern.hasMatch(value.trim());

/// Validates that [value] contains only safe identifier characters (`a-zA-Z0-9_-`)
/// before interpolating into PostgREST `.or(...)` filter expressions.
String sanitizePostgrestId(String value, {String label = 'id'}) {
  final trimmed = value.trim();
  if (!_safePostgrestIdPattern.hasMatch(trimmed)) {
    throw ArgumentError.value(value, label, 'Contains unsafe filter characters.');
  }
  return trimmed;
}

final Set<String> _runtimeTrustedMediaHosts = <String>{};

const String _configuredR2PublicDomain = String.fromEnvironment(
  'R2_PUBLIC_DOMAIN',
  defaultValue: '',
);

/// Registers a trusted Cloudflare R2 public CDN host learned at runtime from
/// authenticated `r2-presign` responses so image widgets can validate it safely.
void registerTrustedMediaHost(String rawHostOrUrl) {
  final cleaned = rawHostOrUrl
      .split('#')
      .first
      .trim()
      .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
      .replaceAll(RegExp(r'/.*$'), '')
      .toLowerCase();
  if (cleaned.isNotEmpty) {
    _runtimeTrustedMediaHosts.add(cleaned);
  }
}

/// Validates that [url] is an empty string/null or uses a trusted HTTPS storage
/// or OAuth avatar origin (prevents external tracker URL injection / cleartext HTTP).
bool isSafeNetworkMediaUrl(
  String? url, {
  bool allowOAuthAvatar = true,
  String? expectedR2Domain,
}) {
  final clean = (url ?? '').trim();
  if (clean.isEmpty) return true;
  if (clean.length > 1024 || clean.contains('..') || clean.contains('\\')) {
    return false;
  }

  final uri = Uri.tryParse(clean);
  if (uri == null || uri.scheme.toLowerCase() != 'https' || uri.host.isEmpty) {
    return false;
  }

  final host = uri.host.toLowerCase();
  String normalizeDomain(String raw) => raw
      .split('#')
      .first
      .trim()
      .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
      .replaceAll(RegExp(r'/.*$'), '')
      .toLowerCase();

  if (expectedR2Domain != null && expectedR2Domain.trim().isNotEmpty) {
    if (host == normalizeDomain(expectedR2Domain)) return true;
  }

  if (_configuredR2PublicDomain.trim().isNotEmpty &&
      host == normalizeDomain(_configuredR2PublicDomain)) {
    return true;
  }

  if (_runtimeTrustedMediaHosts.contains(host)) return true;

  if (host.endsWith('.r2.dev')) {
    return true;
  }

  if (host.endsWith('.supabase.co') &&
      (uri.path.contains('/storage/v1/object/public/avatars/') ||
          uri.path.contains('/storage/v1/object/sign/avatars/'))) {
    return true;
  }

  if (allowOAuthAvatar &&
      (host == 'lh3.googleusercontent.com' ||
          host.endsWith('.googleusercontent.com') ||
          host.endsWith('.ggpht.com') ||
          host.endsWith('appleid.apple.com'))) {
    return true;
  }

  return false;
}

/// Allows only raster base64 data URLs (blocks SVG/HTML payloads).
bool isSafeRasterDataUrl(String url) {
  final lower = url.trim().toLowerCase();
  return lower.startsWith('data:image/jpeg;base64,') ||
      lower.startsWith('data:image/jpg;base64,') ||
      lower.startsWith('data:image/png;base64,') ||
      lower.startsWith('data:image/webp;base64,') ||
      lower.startsWith('data:image/gif;base64,');
}
