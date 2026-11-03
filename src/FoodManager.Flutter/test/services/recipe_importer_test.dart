import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/page_fetcher.dart';
import 'package:food_manager/services/recipe_importer.dart';

String _recipePage() => '<script type="application/ld+json">${jsonEncode(<String, Object?>{
          '@type': 'Recipe',
          'name': 'Soup',
          'recipeYield': 2,
          'recipeIngredient': <Object?>['1 cup water'],
        })}</script>';

void main() {
  group('parseAddress', () {
    test('adds https, upgrades http, drops the fragment and keeps the path and query', () {
      expect(RecipeImporter.parseAddress('example.com/recipes/soup')!.toString(), 'https://example.com/recipes/soup');
      expect(RecipeImporter.parseAddress('  http://www.example.com/r?id=3#top ')!.toString(),
          'https://www.example.com/r?id=3');
      expect(RecipeImporter.parseAddress('https://example.com')!.host, 'example.com');
    });

    test('anything that is not a plain web address is refused', () {
      for (final String bad in <String>[
        '',
        '   ',
        'just some words',
        'example',
        'ftp://example.com/x',
        'file:///etc/passwd',
        'javascript:alert(1)',
        'https://user:pass@example.com/x',
        'https://.example.com',
        'https://example.com./x',
        'https://exa mple.com',
        'https://example.com/${'a' * 2100}',
      ]) {
        expect(RecipeImporter.parseAddress(bad), isNull, reason: bad);
      }
    });
  });

  group('import', () {
    late FakePageFetcher pages;
    late List<Object> reported;
    late RecipeImporter importer;

    setUp(() {
      pages = FakePageFetcher();
      reported = <Object>[];
      importer = RecipeImporter(pages: pages, onError: (Object e, StackTrace? s, String area) => reported.add(area));
    });

    test('a recipe page gives a recipe to check, fetched from the https address', () async {
      pages.result = PageResult.ok(_recipePage());

      final ImportResult result = await importer.import('example.com/soup');

      expect(result.recipe!.title, 'Soup');
      expect(result.recipe!.sourceUrl, 'https://example.com/soup');
      expect(pages.calls.single.toString(), 'https://example.com/soup');
    });

    test('a bad address never reaches the network', () async {
      final ImportResult result = await importer.import('not an address');

      expect(result.failure, ImportFailure.invalidAddress);
      expect(pages.calls, isEmpty);
    });

    test('each way a page can fail has its own answer, and none is reported', () async {
      final Map<PageFailure, ImportFailure> expected = <PageFailure, ImportFailure>{
        PageFailure.unavailable: ImportFailure.unavailable,
        PageFailure.blocked: ImportFailure.blocked,
        PageFailure.notFound: ImportFailure.notARecipe,
      };
      for (final MapEntry<PageFailure, ImportFailure> e in expected.entries) {
        pages.result = PageResult.failed(e.key);
        expect((await importer.import('example.com/x')).failure, e.value, reason: '${e.key}');
      }
      expect(reported, isEmpty);
    });

    test('a page that is not a recipe says so', () async {
      pages.result = const PageResult.ok('<html><body>About us</body></html>');

      expect((await importer.import('example.com/about')).failure, ImportFailure.notARecipe);
    });

    test('an unexpected error is reported and reads as "try again", never thrown', () async {
      final RecipeImporter exploding = RecipeImporter(
        pages: _ThrowingPages(),
        onError: (Object e, StackTrace? s, String area) => reported.add(area),
      );

      expect((await exploding.import('example.com/x')).failure, ImportFailure.unavailable);
      expect(reported, <Object>['recipes.import']);
    });
  });
}

class _ThrowingPages implements PageFetcher {
  @override
  Future<PageResult> fetch(Uri url) => throw StateError('boom');
}
