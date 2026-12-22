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
