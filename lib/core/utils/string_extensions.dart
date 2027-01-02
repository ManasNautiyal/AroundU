/// Guards against showing `null`, the literal string `"null"`, or an empty
/// string on screen for user-provided text (names, bios, emails).
extension StringX on String? {
  bool get isUsable => this != null && this!.trim().isNotEmpty && this != 'null';

  String orPlaceholder([String placeholder = '-']) {
    if (!isUsable) return placeholder;
    return this!.trim();
  }
}
