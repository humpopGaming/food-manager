import '../models/shopping_item.dart' show kMaxItemNameLength;

// Spec 033, D-8 (data-model.md "Validation rules"). The rule says what MAY appear, so a character
// nobody thought of is refused. The server applies the same rule (CategorisationRecordValidator).

/// Letters, marks, numbers, punctuation, symbols.
final RegExp _text = RegExp(r'[\p{L}\p{M}\p{N}\p{P}\p{S}]', unicode: true);

/// Characters of those categories that draw nothing. The last five are blanks no property names.
final RegExp _invisible =
    RegExp(r'[\p{Default_Ignorable_Code_Point}\u2800\u{1D159}\u{13441}\u{13442}\u{16FE4}]', unicode: true);

final RegExp _space = RegExp(r'\p{Zs}', unicode: true);
final RegExp _letterOrMark = RegExp(r'[\p{L}\p{M}]', unicode: true);
final RegExp _symbol = RegExp(r'\p{S}', unicode: true);
final RegExp _visible = RegExp(r'[\p{L}\p{N}\p{P}\p{S}]', unicode: true);

bool _is(RegExp pattern, int c) => pattern.hasMatch(String.fromCharCode(c));

// The only invisible characters ever kept, and only where they spell something.
bool _isJoiner(int c) => c == 0x200C || c == 0x200D;
bool _isSelector(int c) => c == 0xFE0E || c == 0xFE0F;

/// In a script that spells words with joiners.
bool _joinerScript(int c) =>
    ((c >= 0x0600 && c <= 0x0DFF) || (c >= 0x0F00 && c <= 0x109F) || (c >= 0x1780 && c <= 0x18AF)) &&
    _is(_letterOrMark, c);

bool _isEmoji(int c) => c > 0x7F && _is(_symbol, c);

/// Whether the joiner or selector at [i] of [name] spells something between its neighbours.
bool _spells(List<int> name, int i) {
  int at(int j) => j < 0 || j >= name.length ? 0 : name[j];
  final int before = at(i - 1), after = at(i + 1);
  if (_isSelector(name[i])) {
    // A text or emoji form of a symbol, or of a keycap's digit.
    return _isEmoji(before) ||
        const <int>[0x203C, 0x2049, 0x2139, 0x3030, 0x303D].contains(before) ||
        (after == 0x20E3 && '0123456789#*'.codeUnits.contains(before));
  }
  if (_joinerScript(before) && _joinerScript(after)) return true;
  // An emoji sequence; its left part may carry its own selector.
  return name[i] == 0x200D && _isEmoji(before == 0xFE0F ? at(i - 2) : before) && _isEmoji(after);
}

List<int> _spelling(List<int> name) => <int>[
      for (int i = 0; i < name.length; i++)
        if (!(_isJoiner(name[i]) || _isSelector(name[i])) || _spells(name, i)) name[i],
    ];

/// Makes an Item name safe to send and to read in the maintainer's report: hidden characters go and
/// unusual spaces become ordinary ones; the words, case and digits are untouched. Null when nothing
/// visible is left.
String? cleanSharedName(String name) {
  final List<int> allowed = <int>[
    for (final int c in name.runes)
      if (_isJoiner(c) || _isSelector(c))
        c
      else if (_is(_space, c))
        0x20
      else if (_is(_text, c) && !_is(_invisible, c))
        c,
  ];
  final List<int> capped = <int>[];
  int length = 0;
  for (final int c in _spelling(allowed)) {
    // A capped name never ends part-way through a character.
    length += c > 0xFFFF ? 2 : 1;
    if (length > kMaxItemNameLength) break;
    capped.add(c);
  }
  // Again: the cut may have taken what a joiner or selector was spelling.
  final String cleaned = String.fromCharCodes(_spelling(capped)).trim();
  return _visible.hasMatch(cleaned) ? cleaned : null;
}
