import '../models/shopping_item.dart' show kMaxItemNameLength;

/// Hidden characters, by Unicode category so none is missed: control, format (zero-width, bidi
/// controls, soft hyphen, tags), line and paragraph separators, halves of a broken surrogate pair,
/// and the whole tag block, unassigned code points included.
final RegExp _hidden = RegExp(r'[\p{Cc}\p{Cf}\p{Zl}\p{Zp}\p{Cs}\u{E0000}-\u{E007F}]', unicode: true);

/// Zero-width non-joiner and joiner: format characters that emoji families and Persian or Indic
/// words are spelt with.
bool _isJoiner(int c) => c == 0x200C || c == 0x200D;

/// A joiner stays only between two visible non-ASCII characters; anywhere else it spells nothing.
bool _joinable(int c) => c > 0x7F && !_isJoiner(c) && String.fromCharCode(c).trim().isNotEmpty;

/// Makes an Item name safe to send and to read in the maintainer's report (spec 033, D-8): hidden
/// characters go; the words, case and digits are untouched. Null when nothing is left. The server
/// applies the same rules.
String? cleanSharedName(String name) {
  final List<int> visible = <int>[
    for (final int c in name.runes)
      if (_isJoiner(c) || !_hidden.hasMatch(String.fromCharCode(c))) c,
  ];
  final List<int> kept = <int>[];
  int length = 0;
  for (int i = 0; i < visible.length; i++) {
    final int c = visible[i];
    if (_isJoiner(c) &&
        !(i > 0 && i < visible.length - 1 && _joinable(visible[i - 1]) && _joinable(visible[i + 1]))) {
      continue;
    }
    // A capped name never ends part-way through a character.
    length += c > 0xFFFF ? 2 : 1;
    if (length > kMaxItemNameLength) break;
    kept.add(c);
  }
  if (kept.isNotEmpty && _isJoiner(kept.last)) kept.removeLast();
  final String cleaned = String.fromCharCodes(kept).trim();
  return cleaned.isEmpty ? null : cleaned;
}
