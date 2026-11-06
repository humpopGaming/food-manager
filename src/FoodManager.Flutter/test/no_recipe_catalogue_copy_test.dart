import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/paywall_slides.dart';

// Decided 2026-10-21: the Recipes tab shows only the user's own recipes (no licence to keep a
// catalogue). Words that promise a library must not appear in the store listing or the paywall.
final RegExp _catalogueClaim = RegExp(
  r'(browse|discover|explore|thousands|hundreds|library|catalogue|catalog|database)\W+(?:\w+\W+){0,3}recipes'
  r'|recipes\W+(?:\w+\W+){0,3}(library|catalogue|catalog|database)',
  caseSensitive: false,
);

void main() {
  test('the store listing never promises a library of recipes', () {
    final Directory listing = Directory('android/fastlane');
    final List<File> files = listing
        .listSync(recursive: true)
        .whereType<File>()
        .where(
            (File f) => f.path.endsWith('.txt') || f.path.contains('whatsnew'))
        .toList();
    expect(files, isNotEmpty,
        reason: 'the fastlane listing text must be found');
    for (final File f in files) {
      expect(_catalogueClaim.hasMatch(f.readAsStringSync()), isFalse,
          reason: f.path);
    }
  });

  test('the paywall never promises a library of recipes', () {
    for (final PaywallSlide s in paywallSlides) {
      expect(_catalogueClaim.hasMatch('${s.title} ${s.subtitle}'), isFalse,
          reason: s.title);
    }
  });

  test('the app gives the Recipes tab no catalogue source', () {
    final String shell =
        File('lib/pages/root_shell_page.dart').readAsStringSync();
    final int start = shell.indexOf('RecipesPage(');
    final String call = shell.substring(start, shell.indexOf('),', start));
    expect(call.contains('source:'), isFalse,
        reason: 'passing a source turns on the public Browse tab');
  });
}
