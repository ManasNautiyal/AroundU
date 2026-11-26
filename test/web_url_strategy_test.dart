import 'package:aroundu/core/utils/web_url_strategy.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

void main() {
  group('normalizeUrlPath & collapseLeadingSlashes', () {
    test('normalizes empty and redundant leading slashes to a single slash', () {
      expect(normalizeUrlPath(''), '/');
      expect(normalizeUrlPath('/'), '/');
      expect(normalizeUrlPath('//'), '/');
      expect(normalizeUrlPath('///'), '/');
      expect(normalizeUrlPath('//login'), '/login');
      expect(normalizeUrlPath('///profile/123'), '/profile/123');
      expect(normalizeUrlPath('//?code=abc'), '/?code=abc');
      expect(normalizeUrlPath('//#access_token=xyz'), '/#access_token=xyz');
    });

    test('preserves normal paths, queries, and relative names', () {
      expect(normalizeUrlPath('/home'), '/home');
      expect(
        normalizeUrlPath('/callback?next=https://aroundu.app/home'),
        '/callback?next=https://aroundu.app/home',
      );
      expect(normalizeUrlPath('/a//b'), '/a//b');
      expect(normalizeUrlPath('relative'), 'relative');
    });

    test('collapseLeadingSlashes leaves empty and single-slash URLs unchanged', () {
      expect(collapseLeadingSlashes(''), '');
      expect(collapseLeadingSlashes('/'), '/');
      expect(collapseLeadingSlashes('/app//'), '/app//');
      expect(collapseLeadingSlashes('//'), '/');
      expect(collapseLeadingSlashes('//app/'), '/app/');
    });
  });

  group('SafePathUrlStrategy', () {
    test('instantiates and normalizes paths without throwing', () {
      final strategy = SafePathUrlStrategy();
      expect(strategy, isA<PathUrlStrategy>());
      expect(strategy.getPath(), isNot(startsWith('//')));
      expect(strategy.prepareExternalUrl('//'), kIsWeb ? '/' : '');
      expect(
        strategy.prepareExternalUrl('///reset?code=1'),
        kIsWeb ? '/reset?code=1' : '',
      );
    });
  });
}
