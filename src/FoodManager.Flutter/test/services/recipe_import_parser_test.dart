import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/recipe_import_parser.dart';

String _page(Object? json, {String head = ''}) =>
    '<html><head>$head<script type="application/ld+json">${jsonEncode(json)}</script></head><body></body></html>';

Map<String, Object?> _recipe([Map<String, Object?> extra = const <String, Object?>{}]) => <String, Object?>{
      '@type': 'Recipe',
      'name': 'Lemon &amp; herb chicken',
      'recipeYield': '4 servings',
      'prepTime': 'PT15M',
      'cookTime': 'PT1H5M',
      'recipeIngredient': <Object?>['800 g chicken thighs', '2 lemons', '1½ cups baby potatoes', 'salt and pepper'],
      'recipeInstructions': <Object?>[
        <String, Object?>{'@type': 'HowToStep', 'text': 'ZZ-METHOD Roast everything.'}
      ],
      'description': 'ZZ-DESCRIPTION a lovely dish',
      ...extra,
    };

final Uri _url = Uri.parse('https://www.example.com/recipes/lemon-chicken');

void main() {
  test('reads the title, servings, times, ingredients and the link', () {
    final ImportedRecipe? r = extractRecipeForImport(_page(_recipe()), _url);

    expect(r, isNotNull);
    expect(r!.title, 'Lemon & herb chicken');
    expect(r.servings, 4);
    expect(r.prepMinutes, 15);
    expect(r.cookMinutes, 65);
    expect(r.sourceUrl, 'https://www.example.com/recipes/lemon-chicken');
    expect(r.sourceName, 'example.com');
    expect(r.ingredients.length, 4);
    expect(r.ingredients[0].quantity, 800);
    expect(r.ingredients[0].unit, 'g');
    expect(r.ingredients[0].name, 'chicken thighs');
    expect(r.ingredients[2].quantity, 1.5);
    expect(r.ingredients[3].quantity, isNull);
    expect(r.ingredients[3].name, 'salt and pepper');
  });

  test('the method is read as numbered steps, with section names as headings', () {
    final ImportedRecipe r = extractRecipeForImport(
      _page(_recipe(<String, Object?>{
        'recipeInstructions': <Object?>[
          <String, Object?>{
            '@type': 'HowToSection',
            'name': 'For the chicken',
            'itemListElement': <Object?>[
              <String, Object?>{'@type': 'HowToStep', 'text': 'Season the chicken.'},
              <String, Object?>{'@type': 'HowToStep', 'text': 'Roast for <b>40</b> minutes.'},
            ],
          },
          <String, Object?>{'@type': 'HowToStep', 'text': 'Rest, then serve.'},
        ],
      })),
      _url,
    )!;

    expect(r.method, 'For the chicken\n1. Season the chicken.\n2. Roast for 40 minutes.\n3. Rest, then serve.');
  });

  test('no method on the page leaves it empty, and the description is never read', () {
    final ImportedRecipe r =
        extractRecipeForImport(_page(_recipe(<String, Object?>{'recipeInstructions': null})), _url)!;

    expect(r.method, isNull);
    final String everything = '${r.title} ${r.method} ${r.imageUrl}';
    expect(everything, isNot(contains('ZZ-DESCRIPTION')));
  });

  group('the picture', () {
    String? image(Object? value) =>
        extractRecipeForImport(_page(_recipe(<String, Object?>{'image': value})), _url)?.imageUrl;

    test('is the link the page gives, as text, a list, or an ImageObject', () {
      expect(image('https://img.example.com/a.jpg'), 'https://img.example.com/a.jpg');
      expect(image(<Object?>['https://img.example.com/a.jpg', 'https://img.example.com/b.jpg']),
          'https://img.example.com/a.jpg');
      expect(image(<String, Object?>{'@type': 'ImageObject', 'url': 'https://img.example.com/a.jpg'}),
          'https://img.example.com/a.jpg');
      expect(
          image(<Object?>[
            <String, Object?>{'@type': 'ImageObject', 'url': 'https://img.example.com/a.jpg'}
          ]),
          'https://img.example.com/a.jpg');
    });

    test('is made https, resolved against the page, and left out when it is not a web address', () {
      expect(image('http://img.example.com/a.jpg'), 'https://img.example.com/a.jpg');
      expect(image('//img.example.com/a.jpg'), 'https://img.example.com/a.jpg');
      expect(image('/media/a.jpg'), 'https://www.example.com/media/a.jpg');
      expect(image('data:image/png;base64,AAAA'), isNull);
      expect(image('javascript:alert(1)'), isNull);
      expect(image('   '), isNull);
      expect(image(null), isNull);
      expect(image('https://img.example.com/${'a' * 2100}.jpg'), isNull);
    });

    test('is found by reference when the recipe only points at an image elsewhere in the page data', () {
      final Map<String, Object?> graph = <String, Object?>{
        '@context': 'https://schema.org',
        '@graph': <Object?>[
          <String, Object?>{'@type': 'ImageObject', '@id': 'https://www.example.com/r/#primaryimage', 'url': '/media/pic.jpg'},
          _recipe(<String, Object?>{
            'image': <Object?>[
              <String, Object?>{'@id': 'https://www.example.com/r/#primaryimage'}
            ],
          }),
        ],
      };

      expect(extractRecipeForImport(_page(graph), _url)!.imageUrl, 'https://www.example.com/media/pic.jpg');
    });

    test('falls back to the page\'s og:image, then twitter:image, when the recipe data has none', () {
      String? withHead(String head, [Object? image]) => extractRecipeForImport(
            _page(_recipe(<String, Object?>{'image': image}), head: head),
            _url,
          )?.imageUrl;

      expect(withHead('<meta property="og:image" content="https://img.example.com/og.jpg">'),
          'https://img.example.com/og.jpg');
      expect(withHead('<meta content="https://img.example.com/og.jpg?a=1&amp;b=2" property="og:image">'),
          'https://img.example.com/og.jpg?a=1&b=2');
      expect(withHead('<meta name="twitter:image" content="/media/tw.jpg">'), 'https://www.example.com/media/tw.jpg');
      expect(withHead('<meta property="og:image" content="data:image/png;base64,AAAA">'), isNull);
      // The recipe's own picture still wins.
      expect(withHead('<meta property="og:image" content="https://img.example.com/og.jpg">', 'https://img.example.com/a.jpg'),
          'https://img.example.com/a.jpg');
    });
  });

  test('the site name comes from the publisher, then og:site_name, then the address', () {
    expect(
      extractRecipeForImport(
              _page(_recipe(<String, Object?>{
                'publisher': <String, Object?>{'@type': 'Organization', 'name': 'Made Up Publisher'},
              })),
              _url)!
          .sourceName,
      'Made Up Publisher',
    );
    expect(
      extractRecipeForImport(_page(_recipe(), head: '<meta property="og:site_name" content="Made Up Kitchen">'), _url)!
          .sourceName,
      'Made Up Kitchen',
    );
    expect(extractRecipeForImport(_page(_recipe()), Uri.parse('https://recipes.example.org/x'))!.sourceName,
        'recipes.example.org');
  });

  test('finds the Recipe inside an @graph, or a top-level list, and with a list type', () {
    expect(
      extractRecipeForImport(
        _page(<String, Object?>{
          '@graph': <Object?>[
            <String, Object?>{'@type': 'WebSite'},
            _recipe(<String, Object?>{
              '@type': <Object?>['Recipe']
            }),
          ],
        }),
        _url,
      ),
      isNotNull,
    );
    expect(extractRecipeForImport(_page(<Object?>[_recipe()]), _url), isNotNull);
  });

  test('a broken block is skipped and a later good one is used', () {
    final String html = '<script type="application/ld+json">{nope</script>'
        '<script type="application/ld+json">${jsonEncode(_recipe())}</script>';
    expect(extractRecipeForImport(html, _url)!.title, 'Lemon & herb chicken');
  });

  test('servings: a range or words take the first number; none or out of range is null', () {
    int? servings(Object? yieldValue) =>
        extractRecipeForImport(_page(_recipe(<String, Object?>{'recipeYield': yieldValue})), _url)!.servings;

    expect(servings('Serves 6-8'), 6);
    expect(servings(<Object?>['4', '4 servings']), 4);
    expect(servings(3), 3);
    expect(servings(null), isNull);
    expect(servings('a few'), isNull);
    expect(servings('0'), isNull);
    expect(servings('500'), isNull, reason: 'the form only allows up to 24');
  });

  test('times: only the total is used when prep and cook are missing; odd values are ignored', () {
    final ImportedRecipe total = extractRecipeForImport(
        _page(_recipe(<String, Object?>{'prepTime': null, 'cookTime': null, 'totalTime': 'PT45M'})), _url)!;
    expect(total.prepMinutes, isNull);
    expect(total.cookMinutes, 45);

    final ImportedRecipe odd =
        extractRecipeForImport(_page(_recipe(<String, Object?>{'prepTime': '15 minutes', 'cookTime': 'P30D'})), _url)!;
    expect(odd.prepMinutes, isNull);
    expect(odd.cookMinutes, isNull);
  });

  test('meal and diet tags are taken only from what the page declares', () {
    final ImportedRecipe declared = extractRecipeForImport(
        _page(_recipe(<String, Object?>{
          'recipeCategory': <Object?>['Dinner', 'Main course'],
          'keywords': 'Easy, Gluten Free, family',
          'suitableForDiet': 'https://schema.org/VeganDiet',
        })),
        _url)!;
    expect(declared.tags, <String>['Vegan', 'Dinner', 'Main', 'Gluten-free', 'Vegetarian', 'Dairy-free']);

    // Plain plant ingredients, but the page does not say so: no diet tag.
    final ImportedRecipe silent = extractRecipeForImport(_page(_recipe()), _url)!;
    expect(silent.tags, isEmpty);
  });

  test('the course comes from the page\'s category or keywords, in the standard spelling', () {
    List<String> courses(Object? category, [Object? keywords]) => extractRecipeForImport(
            _page(_recipe(<String, Object?>{'recipeCategory': category, 'keywords': keywords})), _url)!
        .tags;

    expect(courses('Main course'), <String>['Main']);
    expect(courses(<Object?>['Side dish']), <String>['Sides']);
    expect(courses('Desserts'), <String>['Desserts']);
    expect(courses('Appetizer'), <String>['Starters']);
    expect(courses('Starters, Snack'), <String>['Starters', 'Snacks']);
    expect(courses(null, 'drink, Sauces, easy'), <String>['Drinks', 'Sauces']);
    expect(courses('Pudding'), isEmpty, reason: 'a Yorkshire pudding is not a dessert');
    expect(courses('Weeknight'), isEmpty);
  });

  test('not a recipe page: no Recipe data, no title, or no ingredients', () {
    expect(extractRecipeForImport('<html>hello</html>', _url), isNull);
    expect(extractRecipeForImport(_page(<String, Object?>{'@type': 'Article'}), _url), isNull);
    expect(extractRecipeForImport(_page(_recipe(<String, Object?>{'name': '  '})), _url), isNull);
    expect(extractRecipeForImport(_page(_recipe(<String, Object?>{'recipeIngredient': <Object?>[]})), _url), isNull);
    expect(extractRecipeForImport(_page(_recipe(<String, Object?>{'recipeIngredient': null})), _url), isNull);
  });

  test('a first Recipe block with no ingredients does not hide a later good one', () {
    final String html = '<script type="application/ld+json">${jsonEncode(_recipe(<String, Object?>{
          'recipeIngredient': <Object?>[]
        }))}</script>'
        '<script type="application/ld+json">${jsonEncode(_recipe(<String, Object?>{'name': 'Second'}))}</script>';
    expect(extractRecipeForImport(html, _url)!.title, 'Second');
  });

  test('huge input is bounded', () {
    final List<Object?> many = List<Object?>.generate(1000, (int i) => '1 cup thing $i');
    final ImportedRecipe r = extractRecipeForImport(_page(_recipe(<String, Object?>{'recipeIngredient': many})), _url)!;
    expect(r.ingredients.length, lessThanOrEqualTo(100));

    final String longTitle = 'x' * 5000;
    expect(extractRecipeForImport(_page(_recipe(<String, Object?>{'name': longTitle})), _url)!.title.length,
        lessThanOrEqualTo(120));
  });
}
