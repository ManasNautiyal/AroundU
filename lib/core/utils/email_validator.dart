import 'dart:convert';
import 'package:http/http.dart' as http;

/// Validates email syntax, blocks placeholder/disposable domains, detects
/// common provider typos, and verifies domain mail-exchange (MX) records
/// before triggering Supabase transactional emails.
class EmailValidator {
  static final RegExp _emailRegex = RegExp(
    r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*\.[a-zA-Z]{2,63}$",
  );

  static const Set<String> _reservedTlds = {
    'test',
    'example',
    'invalid',
    'localhost',
    'local',
    'internal',
    'lan',
    'home',
    'corp',
  };

  static const Set<String> _blockedPlaceholderDomains = {
    'localhost',
    'localhost.localdomain',
    'example.com',
    'example.org',
    'example.net',
    'example.edu',
    'test.com',
    'test.org',
    'test.net',
    'testing.com',
    'fake.com',
    'fakeemail.com',
    'dummy.com',
    'noemail.com',
    'nomail.com',
    'invalid.com',
    'nonexistent.com',
    'doesnotexist.com',
    'sample.com',
  };

  static const Set<String> _disposableDomains = {
    'mailinator.com',
    'guerrillamail.com',
    'guerrillamail.net',
    'guerrillamail.org',
    'sharklasers.com',
    'tempmail.com',
    'temp-mail.org',
    'throwawaymail.com',
    'yopmail.com',
    '10minutemail.com',
    'trashmail.com',
    'maildrop.cc',
    'dispostable.com',
    'getnada.com',
    'fakeinbox.com',
    'burnermail.io',
  };

  static const Map<String, String> _commonDomainTypos = {
    'gmial.com': 'gmail.com',
    'gmal.com': 'gmail.com',
    'gmai.com': 'gmail.com',
    'gamil.com': 'gmail.com',
    'gnail.com': 'gmail.com',
    'gimail.com': 'gmail.com',
    'gmaill.com': 'gmail.com',
    'gmail.con': 'gmail.com',
    'gmail.cm': 'gmail.com',
    'gmail.om': 'gmail.com',
    'gmail.cim': 'gmail.com',
    'gmail.co': 'gmail.com',
    'gmai.con': 'gmail.com',
    'yaho.com': 'yahoo.com',
    'yahooo.com': 'yahoo.com',
    'yhoo.com': 'yahoo.com',
    'yahoo.con': 'yahoo.com',
    'yahoo.cm': 'yahoo.com',
    'hotmal.com': 'hotmail.com',
    'hotmial.com': 'hotmail.com',
    'hotmai.com': 'hotmail.com',
    'hotmail.con': 'hotmail.com',
    'outlok.com': 'outlook.com',
    'outloo.com': 'outlook.com',
    'outllok.com': 'outlook.com',
    'outlook.con': 'outlook.com',
    'iclod.com': 'icloud.com',
    'icoud.com': 'icloud.com',
    'icloud.con': 'icloud.com',
    'icloud.co': 'icloud.com',
    'protonmal.com': 'protonmail.com',
    'protonmail.con': 'protonmail.com',
  };

  /// Synchronous validation for form fields and pre-flight checks.
  ///
  /// When [checkTyposAndDisposable] is true (default, recommended for Sign Up,
  /// Password Reset, and Verification Resend), blocks disposable email domains
  /// and flags unmistakable typos on major email providers.
  static String? validateFormat(
    String? email, {
    bool checkTyposAndDisposable = true,
  }) {
    if (email == null || email.trim().isEmpty) {
      return 'Please enter your email';
    }

    final trimmed = email.trim().toLowerCase();
    if (trimmed.length > 254 || RegExp(r'\s').hasMatch(trimmed)) {
      return 'Please enter a valid email';
    }

    if (!_emailRegex.hasMatch(trimmed)) {
      return 'Please enter a valid email';
    }

    final atIndex = trimmed.indexOf('@');
    if (atIndex <= 0 || atIndex == trimmed.length - 1) {
      return 'Please enter a valid email';
    }

    final localPart = trimmed.substring(0, atIndex);
    final domain = trimmed.substring(atIndex + 1);

    if (localPart.length > 64 ||
        domain.length > 253 ||
        localPart.startsWith('.') ||
        localPart.endsWith('.') ||
        localPart.contains('..') ||
        domain.contains('..')) {
      return 'Please enter a valid email';
    }

    final tld = domain.split('.').last;
    if (_reservedTlds.contains(tld) ||
        _blockedPlaceholderDomains.contains(domain)) {
      return 'Please use a real, active email address rather than a test domain.';
    }

    if (checkTyposAndDisposable) {
      if (_disposableDomains.contains(domain)) {
        return 'Temporary or disposable email addresses are not supported.';
      }

      final suggestedDomain = _commonDomainTypos[domain];
      if (suggestedDomain != null) {
        return 'Did you mean $localPart@$suggestedDomain? Please check your email address.';
      }
    }

    return null;
  }

  /// Validates format and checks via DNS-over-HTTPS whether the recipient domain
  /// exists and advertises mail exchange (MX) or fallback A/AAAA records.
  ///
  /// Fails open (returns null) if DNS lookup is unreachable or times out so
  /// offline/restricted networks do not block valid users, while affirmatively
  /// rejecting NXDOMAIN, RFC 7505 Null MX (`0 .`), and domains with no mail host.
  static Future<String?> verifyDeliverable(
    String? email, {
    http.Client? httpClient,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final formatError = validateFormat(email, checkTyposAndDisposable: true);
    if (formatError != null) {
      return formatError;
    }

    final cleanEmail = email!.trim().toLowerCase();
    final domain = cleanEmail.substring(cleanEmail.indexOf('@') + 1);

    final client = httpClient ?? http.Client();
    final shouldCloseClient = httpClient == null;

    try {
      final mxResponse = await _queryDns(client, domain, 'MX', timeout);
      if (mxResponse == null) {
        // Network or DoH failure — fail open
        return null;
      }

      final status = mxResponse['Status'];
      if (status == 3) {
        return 'The domain "$domain" does not exist. Please check your email for typos.';
      }

      if (status == 0) {
        final answers = mxResponse['Answer'];
        if (answers is List && answers.isNotEmpty) {
          final mxAnswers =
              answers.where((a) => a is Map && a['type'] == 15).toList();
          if (mxAnswers.isNotEmpty) {
            // RFC 7505 Null MX record ("0 .") explicitly signals domain accepts no email
            final allNullMx = mxAnswers.every((a) {
              final data = (a['data'] ?? '').toString().trim();
              return data == '0 .' || data == '0.';
            });
            if (allNullMx) {
              return 'This email domain does not accept incoming emails. Please use a valid email address.';
            }
            return null;
          }
        }

        // RFC 5321 allows fallback to A/AAAA if no MX record exists
        final fallbackResponses = await Future.wait([
          _queryDns(client, domain, 'A', timeout),
          _queryDns(client, domain, 'AAAA', timeout),
        ]);
        final aResponse = fallbackResponses[0];
        final aaaaResponse = fallbackResponses[1];

        if (aResponse != null && aaaaResponse != null) {
          final hasA = _hasRecordType(aResponse, 1);
          final hasAaaa = _hasRecordType(aaaaResponse, 28);
          if (!hasA && !hasAaaa) {
            return 'The domain "$domain" cannot receive emails. Please check your email address.';
          }
        }
      }
    } catch (_) {
      // Fail open on unexpected network/parse exceptions
    } finally {
      if (shouldCloseClient) {
        client.close();
      }
    }

    return null;
  }

  static Future<Map<String, dynamic>?> _queryDns(
    http.Client client,
    String domain,
    String recordType,
    Duration timeout,
  ) async {
    try {
      final uri = Uri.https('dns.google', '/resolve', {
        'name': domain,
        'type': recordType,
      });
      final response = await client.get(uri).timeout(timeout);
      if (response.statusCode != 200) {
        return null;
      }
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (_) {}
    return null;
  }

  static bool _hasRecordType(Map<String, dynamic> dnsJson, int typeCode) {
    if (dnsJson['Status'] != 0) return false;
    final answers = dnsJson['Answer'];
    if (answers is! List) return false;
    return answers.any((a) => a is Map && a['type'] == typeCode);
  }
}
