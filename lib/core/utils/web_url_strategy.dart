import 'package:flutter_web_plugins/url_strategy.dart';

/// Collapses multiple leading slashes (`//`, `///foo`) into a single `/`.
///
/// Browser `history.replaceState` / `pushState` treats a URL starting with
/// `//` as a protocol-relative URL (resolving `//` on `http://...` to
/// `http:`), which throws a cross-origin `SecurityError`.
String collapseLeadingSlashes(String url) {
  if (url.startsWith('//')) {
    return url.replaceFirst(RegExp(r'^/+'), '/');
  }
  return url;
}

/// Normalizes an internal route path so it is never empty and never begins
/// with redundant leading slashes (`//`).
String normalizeUrlPath(String path) {
  if (path.isEmpty) return '/';
  return collapseLeadingSlashes(path);
}

/// A [PathUrlStrategy] that ensures incoming browser paths and outgoing
/// external URLs never begin with `//`.
class SafePathUrlStrategy extends PathUrlStrategy {
  SafePathUrlStrategy([super.platformLocation, super.includeHash]);

  @override
  String getPath() => normalizeUrlPath(super.getPath());

  @override
  String prepareExternalUrl(String internalUrl) {
    final normalizedInternal = normalizeUrlPath(internalUrl);
    return collapseLeadingSlashes(super.prepareExternalUrl(normalizedInternal));
  }
}

/// Registers [SafePathUrlStrategy] for Flutter Web path-based routing.
void useSafePathUrlStrategy() {
  setUrlStrategy(SafePathUrlStrategy());
}


