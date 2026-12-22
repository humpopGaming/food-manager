import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/shared_name_cleaner.dart';

// Spec 033, D-8. The server refuses what this should have removed (CategorisationRecordValidator).
void main() {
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
    // Cut at the length cap, between the two halves of a joined pair.
    expect(cleanSharedName('${'é' * 79}\u200Dé'), 'é' * 79);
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
