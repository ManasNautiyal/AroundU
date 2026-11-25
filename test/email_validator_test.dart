import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:aroundu/core/utils/email_validator.dart';

void main() {
  group('EmailValidator.validateFormat', () {
    test('accepts valid standard emails', () {
      expect(EmailValidator.validateFormat('user@gmail.com'), isNull);
      expect(EmailValidator.validateFormat('  first.last+tag@university.edu  '), isNull);
      expect(EmailValidator.validateFormat('name@subdomain.company.co.uk'), isNull);
    });

    test('rejects empty, malformed, single-char TLD, and numeric TLD emails', () {
      expect(EmailValidator.validateFormat(null), isNotNull);
      expect(EmailValidator.validateFormat(''), isNotNull);
      expect(EmailValidator.validateFormat('not-an-email'), isNotNull);
      expect(EmailValidator.validateFormat('a@b.c'), isNotNull);
      expect(EmailValidator.validateFormat('user@domain.123'), isNotNull);
      expect(EmailValidator.validateFormat('user..name@gmail.com'), isNotNull);
      expect(EmailValidator.validateFormat('user name@gmail.com'), isNotNull);
    });

    test('blocks reserved, test, and placeholder domains', () {
      expect(EmailValidator.validateFormat('test@test.com'), isNotNull);
      expect(EmailValidator.validateFormat('user@example.com'), isNotNull);
      expect(EmailValidator.validateFormat('dev@localhost'), isNotNull);
      expect(EmailValidator.validateFormat('user@app.test'), isNotNull);
      expect(EmailValidator.validateFormat('user@demo.local'), isNotNull);
      expect(EmailValidator.validateFormat('user@fake.com'), isNotNull);
    });

    test('blocks disposable email domains when strict check is enabled', () {
      expect(EmailValidator.validateFormat('temp@mailinator.com'), isNotNull);
      expect(EmailValidator.validateFormat('anon@yopmail.com'), isNotNull);
      expect(
        EmailValidator.validateFormat(
          'temp@mailinator.com',
          checkTyposAndDisposable: false,
        ),
        isNull,
      );
    });

    test('detects common provider domain typos and suggests correction', () {
      expect(
        EmailValidator.validateFormat('alex@gmial.com'),
        contains('alex@gmail.com'),
      );
      expect(
        EmailValidator.validateFormat('alex@gmail.co'),
        contains('alex@gmail.com'),
      );
      expect(
        EmailValidator.validateFormat('alex@hotmal.com'),
        contains('alex@hotmail.com'),
      );
      expect(
        EmailValidator.validateFormat('alex@outlok.com'),
        contains('alex@outlook.com'),
      );
    });
  });

  group('EmailValidator.verifyDeliverable', () {
    test('accepts domain with valid MX record', () async {
      final client = MockClient((request) async {
        expect(request.url.queryParameters['type'], equals('MX'));
        return http.Response(
          jsonEncode({
            'Status': 0,
            'Answer': [
              {'name': 'gmail.com.', 'type': 15, 'data': '5 gmail-smtp-in.l.google.com.'},
            ],
          }),
          200,
        );
      });

      final err = await EmailValidator.verifyDeliverable(
        'person@gmail.com',
        httpClient: client,
      );
      expect(err, isNull);
    });

    test('rejects non-existent domain (NXDOMAIN Status 3)', () async {
      final client = MockClient((request) async {
        return http.Response(jsonEncode({'Status': 3}), 200);
      });

      final err = await EmailValidator.verifyDeliverable(
        'person@nonexistentdomainxyz999.com',
        httpClient: client,
      );
      expect(err, contains('does not exist'));
    });

    test('rejects Null MX (RFC 7505 "0 .") domains', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'Status': 0,
            'Answer': [
              {'name': 'nomail.org.', 'type': 15, 'data': '0 .'},
            ],
          }),
          200,
        );
      });

      final err = await EmailValidator.verifyDeliverable(
        'person@nomail.org',
        httpClient: client,
      );
      expect(err, contains('does not accept incoming emails'));
    });

    test('falls back to A/AAAA check when MX is empty and accepts valid A record', () async {
      final client = MockClient((request) async {
        final type = request.url.queryParameters['type'];
        if (type == 'MX') {
          return http.Response(jsonEncode({'Status': 0}), 200);
        }
        if (type == 'A') {
          return http.Response(
            jsonEncode({
              'Status': 0,
              'Answer': [
                {'name': 'smallorg.org.', 'type': 1, 'data': '93.184.216.34'},
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'Status': 0}), 200);
      });

      final err = await EmailValidator.verifyDeliverable(
        'person@smallorg.org',
        httpClient: client,
      );
      expect(err, isNull);
    });

    test('rejects domain with neither MX nor A/AAAA records', () async {
      final client = MockClient((request) async {
        return http.Response(jsonEncode({'Status': 0}), 200);
      });

      final err = await EmailValidator.verifyDeliverable(
        'person@deadmailhost.org',
        httpClient: client,
      );
      expect(err, contains('cannot receive emails'));
    });

    test('fails open when DNS lookup encounters HTTP error or network exception', () async {
      final client = MockClient((request) async {
        return http.Response('Service Unavailable', 503);
      });

      final err = await EmailValidator.verifyDeliverable(
        'person@gmail.com',
        httpClient: client,
      );
      expect(err, isNull);
    });
  });
}
