import 'package:intl/intl.dart';

/// Shared timezone-safe helpers for parsing backend timestamps, writing UTC
/// ISO-8601 timestamps, and formatting dates/times in the user's local clock.

/// Parses a raw backend timestamp ([DateTime], ISO-8601 [String], or epoch ms
/// [int]) and converts it to the device's local timezone, or returns `null`.
DateTime? tryParseLocalDateTime(dynamic rawTs) {
  if (rawTs is DateTime) {
    return rawTs.toLocal();
  }
  if (rawTs is String) {
    final trimmed = rawTs.trim();
    if (trimmed.isEmpty) return null;
    return DateTime.tryParse(trimmed)?.toLocal();
  }
  if (rawTs is int) {
    return DateTime.fromMillisecondsSinceEpoch(rawTs).toLocal();
  }
  return null;
}

/// Parses a raw backend timestamp into local time, falling back to
/// [fallback] or `DateTime.now()` when missing or invalid.
DateTime parseLocalDateTime(dynamic rawTs, {DateTime? fallback}) {
  return tryParseLocalDateTime(rawTs) ?? fallback ?? DateTime.now();
}

/// Returns the current instant as an explicit UTC ISO-8601 string (`...Z`).
String nowUtcIsoString() => DateTime.now().toUtc().toIso8601String();

/// Parses a date-only value (e.g. a `DATE` column such as `date_of_birth`)
/// into a local midnight [DateTime], or returns `null`.
DateTime? tryParseDateOnly(dynamic rawDate) {
  if (rawDate is DateTime) {
    return DateTime(rawDate.year, rawDate.month, rawDate.day);
  }
  if (rawDate is String) {
    final trimmed = rawDate.trim();
    if (trimmed.isEmpty) return null;
    final parsed = DateTime.tryParse(trimmed);
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }
  return null;
}

/// Formats a date-only value for storage as `YYYY-MM-DD`.
String formatIsoDateOnly(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-$month-$day';
}

/// Formats a date-only value for display, e.g. `Dec 19, 2026`.
String formatDateOnly(DateTime date) {
  return DateFormat('MMM d, y').format(date);
}

/// Formats [timestamp] in the device's local timezone as `h:mm a` (e.g. `12:48 AM`).
String formatLocalTime(DateTime timestamp) {
  return DateFormat('h:mm a').format(timestamp.toLocal());
}

/// Formats [timestamp] in the device's local timezone as `MMM d, y h:mm a`.
String formatLocalDateTime(DateTime timestamp) {
  return DateFormat.yMMMd().add_jm().format(timestamp.toLocal());
}

/// Returns `true` when [a] and [b] fall on different calendar days in local time.
bool isDifferentLocalDay(DateTime a, DateTime b) {
  final la = a.toLocal();
  final lb = b.toLocal();
  return la.year != lb.year || la.month != lb.month || la.day != lb.day;
}

/// Formats [timestamp] as a local calendar divider label (`Today`, `Yesterday`,
/// or `MMMM d, yyyy`).
String formatLocalDateLabel(DateTime timestamp, {DateTime? now}) {
  final localTs = timestamp.toLocal();
  final localNow = (now ?? DateTime.now()).toLocal();
  if (!isDifferentLocalDay(localTs, localNow)) {
    return 'Today';
  }
  final yesterday = DateTime(localNow.year, localNow.month, localNow.day - 1);
  if (!isDifferentLocalDay(localTs, yesterday)) {
    return 'Yesterday';
  }
  return DateFormat('MMMM d, yyyy').format(localTs);
}


