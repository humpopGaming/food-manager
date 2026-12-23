import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/shared_name_cleaner.dart';

// Spec 033, D-8. The server refuses what this should have removed (CategorisationRecordValidator);
// both suites read the same fixtures.
const String _fixtures = '../../tests/fixtures/shared-name';

final RegExp _unassigned = RegExp(r'^\p{Cn}$', unicode: true);

Set<int> _refused() => <int>{
      for (final String line in File('$_fixtures/refused-ranges.txt').readAsLinesSync())
        if (line.isNotEmpty && !line.startsWith('#'))
          for (int c = int.parse(line.split('-').first, radix: 16);
              c <= int.parse(line.split('-').last, radix: 16);
              c++)
            c,
    };

void main() {
  test('keeps between two letters only the code points the shared fixture does not refuse', () {
    final Set<int> refused = _refused();
    final List<String> wrong = <String>[];
    int kept = 0;
    for (int c = 0; c <= 0x10FFFF; c++) {
      if (c >= 0xD800 && c <= 0xDFFF) continue;
      final String character = String.fromCharCode(c);
      final String name = 'a${character}b';
      final bool keeps = cleanSharedName(name) == name;
      if (keeps == (refused.contains(c) || _unassigned.hasMatch(character))) wrong.add(c.toRadixString(16));
      if (keeps) kept++;
    }
    expect(wrong.take(20), isEmpty, reason: '${wrong.length} code points differ');
    expect(kept, greaterThan(140000)); // the loop really did let real text through
  });

  test('cleans the shared list of names as it says, and cleaning again changes nothing', () {
    final List<dynamic> cases = jsonDecode(File('$_fixtures/names.json').readAsStringSync()) as List<dynamic>;
    for (final Map<String, dynamic> c in cases.cast<Map<String, dynamic>>()) {
      final String? clean = cleanSharedName(c['dirty'] as String);
      expect(clean, c['clean'], reason: (c['dirty'] as String).runes.map((int r) => r.toRadixString(16)).join(' '));
      if (clean != null) expect(cleanSharedName(clean), clean);
    }
  });

  // Every variation selector and both joiners, where each is spelling and where it could only hide.
  test('keeps a selector or joiner only where it spells something', () {
    final Map<String, List<String>> selectorPlaces = <String, List<String>>{
      // before, after -> the two selectors (U+FE0E, U+FE0F) stay
      'spelt': <String>['\u2764|', '\u203C|', '\u2139|', '\u303D|', '1|\u20E3', '#|\u20E3', '*|\u20E3'],
      'hidden': <String>['a|b', '1|2', '\u00E9|b', '\u725B|\u5976', ' |x', '|x', 'x|', '+|x', 'a|\u20E3'],
    };
    final List<int> selectors = <int>[
      for (int c = 0xFE00; c <= 0xFE0F; c++) c,
      for (int c = 0xE0100; c <= 0xE01EF; c++) c,
    ];
    expect(selectors, hasLength(256));
    for (final MapEntry<String, List<String>> places in selectorPlaces.entries) {
      for (final String place in places.value) {
        final List<String> around = place.split('|');
        for (final int c in selectors) {
          final String name = '${around[0]}${String.fromCharCode(c)}${around[1]}';
          final bool spelt = places.key == 'spelt' && (c == 0xFE0E || c == 0xFE0F);
          expect(cleanSharedName(name), spelt ? name : '${around[0]}${around[1]}'.trim(),
              reason: '$place ${c.toRadixString(16)}');
        }
      }
    }

    // place -> the joiners that stay there
    const Map<String, List<int>> joinerPlaces = <String, List<int>>{
      '\u0645|\u0634': <int>[0x200C, 0x200D],
      '\u0915\u094D|\u0937': <int>[0x200C, 0x200D],
      '\u1780|\u1781': <int>[0x200C, 0x200D],
      '\u{1F468}|\u{1F469}': <int>[0x200D],
      '\u{1F3F3}\uFE0F|\u{1F308}': <int>[0x200D],
      'a|b': <int>[],
      '\u00E9|\u00E9': <int>[],
      '\u725B|\u5976': <int>[],
      '\u0645|a': <int>[],
      '\u0645|\u{1F469}': <int>[],
      '\u{1F468}|a': <int>[],
      '\u0660|\u0661': <int>[], // Arabic digits are neither letters nor marks
      '|x': <int>[],
      'x|': <int>[],
    };
    for (final MapEntry<String, List<int>> place in joinerPlaces.entries) {
      final List<String> around = place.key.split('|');
      for (final int c in <int>[0x200C, 0x200D]) {
        final String name = '${around[0]}${String.fromCharCode(c)}${around[1]}';
        expect(cleanSharedName(name), place.value.contains(c) ? name : '${around[0]}${around[1]}',
            reason: '${place.key} ${c.toRadixString(16)}');
      }
    }
  });

  test('keeps case, digits, words, accents, emoji and markup-looking text', () {
    for (final String name in <String>['Oat Milk 2L', 'Crème fraîche 🥛', "=SUM(A1) <b>'x'</b>", 'Grandma\'s pills']) {
      expect(cleanSharedName(name), name);
    }
  });

  test('removes control, zero-width and bidi-control characters', () {
    const String dirty = 'm\u0000i\u0009l\u000Ak\u0085 \u200Bs\u200Fh\u2060a\uFEFFk\u202Ae\u202E \u2066t\u2069ea';
    expect(cleanSharedName(dirty), 'milk shake tea');
  });

  // The same cases as CategorisationRecordValidatorTests.
  test('removes every other kind of hidden character, line breaks included', () {
    for (final String hidden in <String>[
      '\u2028', '\u2029', '\u061C', '\u00AD', '\u180E', '\u2061', '\u2064', //
      '\u{E0041}', '\u{E0001}', '\u{E0000}',
    ]) {
      expect(cleanSharedName('ab${hidden}cd'), 'abcd', reason: hidden.runes.first.toRadixString(16));
    }
  });

  test('keeps a joiner that spells something: emoji families, Persian, Devanagari', () {
    for (final String name in <String>[
      '\u{1F468}\u200D\u{1F469}\u200D\u{1F467} snacks',
      '\u{1F3F3}\uFE0F\u200D\u{1F308}',
      '\u0645\u06CC\u200C\u0634\u0648\u062F',
      '\u0915\u094D\u200D\u0937',
    ]) {
      expect(cleanSharedName(name), name);
    }
  });

  test('removes a joiner anywhere else, where it could only hide something', () {
    expect(cleanSharedName('zero\u200Cwi\u200Ddth'), 'zerowidth');
    expect(cleanSharedName('\u200Dleading'), 'leading');
    expect(cleanSharedName('trailing\u200D'), 'trailing');
    expect(cleanSharedName('\u0645\u200C\u200C\u0634'), '\u0645\u0634');
    expect(cleanSharedName('\u0645\u200C \u0634'), '\u0645 \u0634');
    // Cut at the length cap, between the two halves of a joined pair, and between a keycap's
    // selector and its ring.
    expect(cleanSharedName('${'\u0645' * 79}\u200C\u0645'), '\u0645' * 79);
    expect(cleanSharedName('${'a' * 78}1\uFE0F\u20E3'), '${'a' * 78}1');
  });

  test('removes unpaired surrogates', () {
    expect(cleanSharedName('a\uD800b\uDC00c'), 'abc');
  });

  test('trims, and caps at 80 without splitting a surrogate pair', () {
    expect(cleanSharedName('  milk  '), 'milk');
    expect(cleanSharedName('a' * 100), 'a' * 80);
    expect(cleanSharedName('${'a' * 79}🥛'), 'a' * 79);
    expect(cleanSharedName('${'a' * 79} b'), 'a' * 79);
  });

  test('nothing left is null', () {
    expect(cleanSharedName(''), isNull);
    expect(cleanSharedName(' \u200B\u202E '), isNull);
  });
}
