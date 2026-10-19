import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/recipe_directions_parser.dart';

String _page(Object? jsonLd, {String extra = ''}) =>
    '<html><head><script type="application/ld+json">${jsonEncode(jsonLd)}</script>$extra</head><body></body></html>';

List<String> _texts(List<DirectionStep>? steps) => steps!.map((DirectionStep s) => s.text).toList();

void main() {
  test('a list of HowToStep objects', () {
    final List<DirectionStep>? steps = extractDirections(_page(<String, Object?>{
      '@type': 'Recipe',
      'recipeInstructions': <Object?>[
        <String, Object?>{'@type': 'HowToStep', 'text': 'Heat oven to 230C.'},
        <String, Object?>{'@type': 'HowToStep', 'text': 'Mix the batter.'},
      ],
    }));
    expect(_texts(steps), <String>['Heat oven to 230C.', 'Mix the batter.']);
    expect(steps!.every((DirectionStep s) => !s.heading), isTrue);
  });

  test('a list of plain strings', () {
    expect(
      _texts(extractDirections(_page(<String, Object?>{
        '@type': 'Recipe',
        'recipeInstructions': <Object?>['Boil.', 'Drain.'],
      }))),
      <String>['Boil.', 'Drain.'],
    );
  });

  test('one string with line breaks becomes one step per line', () {
    expect(
      _texts(extractDirections(_page(<String, Object?>{
        '@type': 'Recipe',
        'recipeInstructions': 'Chop the onion.\r\nFry it.\n\n  Serve.  ',
      }))),
      <String>['Chop the onion.', 'Fry it.', 'Serve.'],
    );
  });

  test('HowToSection groups give a heading followed by its steps', () {
    final List<DirectionStep>? steps = extractDirections(_page(<String, Object?>{
      '@type': 'Recipe',
      'recipeInstructions': <Object?>[
        <String, Object?>{
          '@type': 'HowToSection',
          'name': 'For the sauce',
          'itemListElement': <Object?>[
            <String, Object?>{'@type': 'HowToStep', 'text': 'Simmer.'},
          ],
        },
        <String, Object?>{
          '@type': 'HowToSection',
          'name': 'To serve',
          'itemListElement': <Object?>[
            <String, Object?>{'@type': 'HowToStep', 'text': 'Plate up.'},
          ],
        },
      ],
    }));
    expect(_texts(steps), <String>['For the sauce', 'Simmer.', 'To serve', 'Plate up.']);
    expect(steps!.map((DirectionStep s) => s.heading).toList(), <bool>[true, false, true, false]);
  });

  test('finds the Recipe inside an @graph, among other nodes', () {
    expect(
      _texts(extractDirections(_page(<String, Object?>{
        '@context': 'https://schema.org',
        '@graph': <Object?>[
          <String, Object?>{'@type': 'WebSite', 'name': 'x'},
          <String, Object?>{
            '@type': 'Recipe',
            'recipeInstructions': <Object?>['Bake.'],
          },
        ],
      }))),
      <String>['Bake.'],
    );
  });

  test('@type may be a list, and the Recipe may sit in a top-level array', () {
    expect(
      _texts(extractDirections(_page(<Object?>[
        <String, Object?>{'@type': 'BreadcrumbList'},
        <String, Object?>{
          '@type': <Object?>['Recipe', 'NewsArticle'],
          'recipeInstructions': <Object?>['Stir.'],
        },
      ]))),
      <String>['Stir.'],
    );
  });

  test('tags and entities are removed from the text', () {
    expect(
      _texts(extractDirections(_page(<String, Object?>{
        '@type': 'Recipe',
        'recipeInstructions': <Object?>[
          <String, Object?>{
            '@type': 'HowToStep',
            'text': '<p>Mix <b>flour</b> &amp; eggs&nbsp;until smooth &#8211; no lumps.</p>'
          },
        ],
      }))),
      <String>['Mix flour & eggs until smooth – no lumps.'],
    );
  });

  test('a HowToStep with no text falls back to its name', () {
    expect(
      _texts(extractDirections(_page(<String, Object?>{
        '@type': 'Recipe',
        'recipeInstructions': <Object?>[
          <String, Object?>{'@type': 'HowToStep', 'name': 'Rest the batter.'},
        ],
      }))),
      <String>['Rest the batter.'],
    );
  });

  test('several JSON-LD blocks: the one with the Recipe is used, a malformed one is skipped', () {
    final String html = '<script type="application/ld+json">{ not json</script>'
        '<script type="application/ld+json">${jsonEncode(<String, Object?>{'@type': 'Organization'})}</script>'
        '<script TYPE=\'application/ld+json\' id="x">${jsonEncode(<String, Object?>{
          '@type': 'Recipe',
          'recipeInstructions': <Object?>['Serve warm.'],
        })}</script>';
    expect(_texts(extractDirections(html)), <String>['Serve warm.']);
  });

  test('no recipe, or a recipe with no instructions, gives null', () {
    expect(extractDirections('<html><body>Hello</body></html>'), isNull);
    expect(extractDirections(_page(<String, Object?>{'@type': 'Article'})), isNull);
    expect(extractDirections(_page(<String, Object?>{'@type': 'Recipe', 'name': 'x'})), isNull);
    expect(extractDirections(_page(<String, Object?>{'@type': 'Recipe', 'recipeInstructions': <Object?>[]})), isNull);
    expect(extractDirections(_page(<String, Object?>{'@type': 'Recipe', 'recipeInstructions': '   '})), isNull);
  });

  test('absurdly large input is bounded', () {
    final List<Object?> many = List<Object?>.generate(500, (int i) => 'Step $i');
    final List<DirectionStep> steps =
        extractDirections(_page(<String, Object?>{'@type': 'Recipe', 'recipeInstructions': many}))!;
    expect(steps.length, lessThanOrEqualTo(60));

    final String long = 'x' * 20000;
    final List<DirectionStep> one = extractDirections(_page(<String, Object?>{
      '@type': 'Recipe',
      'recipeInstructions': <Object?>[long]
    }))!;
    expect(one.single.text.length, lessThanOrEqualTo(2000));
  });
}
