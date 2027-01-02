import 'package:intl/intl.dart';

/// Formats counts in the user's locale (`12345` → `12,345` or `12.345`).
extension NumX on num {
  String humanizedCount({int? decimalDigits}) {
    return NumberFormat.decimalPatternDigits(
      decimalDigits: decimalDigits,
    ).format(this);
  }

  String humanizedCompact() => NumberFormat.compact().format(this);
}
