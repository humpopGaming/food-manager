import '../models/shopping_item.dart' show kMaxItemNameLength;

/// Makes an Item name safe to send and to read in the maintainer's report (spec 033, D-8): control,
/// zero-width and bidi-control characters go, as do halves of a broken surrogate pair; the words,
/// case and digits are untouched. Null when nothing is left. The server applies the same rules.
String? cleanSharedName(String name) {
  final StringBuffer kept = StringBuffer();
  for (final int rune in name.runes) {
    if (_isUnsafe(rune)) continue;
    // A capped name never ends part-way through a character.
    if (kept.length + (rune > 0xFFFF ? 2 : 1) > kMaxItemNameLength) break;
    kept.writeCharCode(rune);
  }
  final String cleaned = kept.toString().trim();
  return cleaned.isEmpty ? null : cleaned;
}

bool _isUnsafe(int c) =>
    c <= 0x1F ||
    (c >= 0x7F && c <= 0x9F) ||
    (c >= 0x200B && c <= 0x200F) ||
    c == 0x2060 ||
    c == 0xFEFF ||
    (c >= 0x202A && c <= 0x202E) ||
    (c >= 0x2066 && c <= 0x2069) ||
    (c >= 0xD800 && c <= 0xDFFF);
