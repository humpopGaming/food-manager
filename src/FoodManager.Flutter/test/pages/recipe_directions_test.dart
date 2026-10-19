import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/pages/recipe_detail_page.dart';
import 'package:food_manager/services/directions_fetcher.dart';
import 'package:food_manager/services/fake_recipe_source.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/recipe_directions_parser.dart';

// Directions on demand (#76): a recipe's method is fetched from the source page when the user
// taps for it, shown with the site's name and a link, and never stored.

void main() {
  late FakeDirectionsFetcher fetcher;
  late List<Uri> opened;
  final Recipe recipe = fixtureRecipes.first; // serves 4, from "Example Kitchen"

  setUp(() {
    fetcher = FakeDirectionsFetcher();
    opened = <Uri>[];
  });

  Future<void> pumpDetail(WidgetTester tester, {Recipe? r, int servings = 4}) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: RecipeDetailPage(
        recipe: r ?? recipe,
        initialServings: servings,
        openUrl: (Uri url) async {
          opened.add(url);
          return true;
        },
        myRecipes: InMemoryMyRecipesRepository(),
        directions: fetcher,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> showDirections(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('recipe-directions-show')));
    await tester.pumpAndSettle();
  }

  testWidgets('nothing is fetched until the user asks', (tester) async {
    await pumpDetail(tester);
    expect(find.byKey(const Key('recipe-directions-show')), findsOneWidget);
    expect(find.text('Show directions'), findsOneWidget);
    expect(fetcher.calls, isEmpty);
    expect(find.byKey(const Key('recipe-directions')), findsNothing);
  });

  testWidgets('tapping shows a loading state, then the numbered steps with the site credited', (tester) async {
    fetcher.delay = const Duration(milliseconds: 100);
    await pumpDetail(tester);

    await tester.tap(find.byKey(const Key('recipe-directions-show')));
    await tester.pump();
    expect(find.byKey(const Key('recipe-directions-loading')), findsOneWidget);
    expect(find.textContaining('Getting the directions from Example Kitchen'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recipe-directions-loading')), findsNothing);
    expect(find.byKey(const Key('recipe-directions')), findsOneWidget);
    expect(find.text('Heat the oven.'), findsOneWidget);
    expect(find.text('Bake until golden.'), findsOneWidget);
    expect(find.byKey(const Key('recipe-directions-step-1')), findsOneWidget);
    expect(find.byKey(const Key('recipe-directions-step-3')), findsOneWidget);
    expect(find.byKey(const Key('recipe-directions-credit')), findsOneWidget);
    expect(find.textContaining('Example Kitchen'), findsWidgets);
    expect(fetcher.calls, <Uri>[Uri.parse('https://example.com/recipes/fx01')]);
    expect(find.byKey(const Key('recipe-directions-show')), findsNothing);
  });

  testWidgets('headings group the steps and are not numbered', (tester) async {
    fetcher.result = const DirectionsResult.found(<DirectionStep>[
      DirectionStep('For the batter', heading: true),
      DirectionStep('Whisk.'),
      DirectionStep('To serve', heading: true),
      DirectionStep('Plate up.'),
    ]);
    await pumpDetail(tester);
    await showDirections(tester);

    expect(find.text('For the batter'), findsOneWidget);
    expect(find.text('To serve'), findsOneWidget);
    expect(find.byKey(const Key('recipe-directions-step-1')), findsOneWidget);
    expect(find.byKey(const Key('recipe-directions-step-2')), findsOneWidget);
    expect(find.byKey(const Key('recipe-directions-step-3')), findsNothing);
  });

  testWidgets('when the recipe is scaled, the directions say their amounts are for the original', (tester) async {
    await pumpDetail(tester, servings: 2);
    await showDirections(tester);
    expect(find.byKey(const Key('recipe-directions-amounts-note')), findsOneWidget);
    expect(find.textContaining('original recipe (serves 4)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('recipe-scale-reset')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recipe-directions-amounts-note')), findsNothing);
  });

  testWidgets('a lost connection gives a plain message and Retry, which works once back online', (tester) async {
    fetcher.result = const DirectionsResult.failed(DirectionsFailure.unavailable);
    await pumpDetail(tester);
    await showDirections(tester);

    expect(find.byKey(const Key('recipe-directions-error')), findsOneWidget);
    expect(find.textContaining("Couldn't load the directions"), findsOneWidget);

    fetcher.result = null;
    await tester.tap(find.byKey(const Key('recipe-directions-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recipe-directions-error')), findsNothing);
    expect(find.text('Heat the oven.'), findsOneWidget);
    expect(fetcher.calls.length, 2);
  });

  testWidgets('a site that does not allow it is said plainly, with no Retry', (tester) async {
    fetcher.result = const DirectionsResult.failed(DirectionsFailure.blocked);
    await pumpDetail(tester);
    await showDirections(tester);

    expect(find.textContaining("doesn't allow us to show its directions"), findsOneWidget);
    expect(find.byKey(const Key('recipe-directions-retry')), findsNothing);
  });

  testWidgets('a page with no directions says so, with no Retry', (tester) async {
    fetcher.result = const DirectionsResult.failed(DirectionsFailure.notFound);
    await pumpDetail(tester);
    await showDirections(tester);

    expect(find.textContaining("couldn't find the directions"), findsOneWidget);
    expect(find.byKey(const Key('recipe-directions-retry')), findsNothing);
  });

  testWidgets('the source is a link showing the site address, and opens the source page', (tester) async {
    await pumpDetail(tester);
    expect(find.text('example.com'), findsOneWidget);
    await tester.tap(find.byKey(const Key('recipe-source-link')));
    await tester.pumpAndSettle();
    expect(opened, <Uri>[Uri.parse('https://example.com/recipes/fx01')]);
  });

  testWidgets('the source link sits under the name and times, and there is no button at the bottom', (tester) async {
    await pumpDetail(tester);
    final double title = tester.getTopLeft(find.text('Chicken tikka masala')).dy;
    final double times = tester.getTopLeft(find.text('Prep 20 min')).dy;
    final double link = tester.getTopLeft(find.byKey(const Key('recipe-source-link'))).dy;
    expect(title, lessThan(times));
    expect(times, lessThan(link));
    expect(link, lessThan(tester.getTopLeft(find.text('Ingredients')).dy));
    expect(find.textContaining('Open the full recipe'), findsNothing);
    expect(find.byKey(const Key('recipe-view-method')), findsNothing);
  });

  testWidgets('a leading www. is left off the displayed address', (tester) async {
    const Recipe bbc = Recipe(
      id: 'b',
      title: 'Best Yorkshire puddings',
      servings: 8,
      ingredients: <RecipeIngredient>[],
      sourceName: 'BBC Good Food',
      sourceUrl: 'https://www.bbcgoodfood.com/recipes/best-yorkshire-puddings',
    );
    await pumpDetail(tester, r: bbc, servings: 8);
    expect(find.text('bbcgoodfood.com'), findsOneWidget);
    expect(find.text('www.bbcgoodfood.com'), findsNothing);
  });

  testWidgets('the source link stays when the directions cannot be shown', (tester) async {
    fetcher.result = const DirectionsResult.failed(DirectionsFailure.blocked);
    await pumpDetail(tester);
    await showDirections(tester);
    expect(find.byKey(const Key('recipe-source-link')), findsOneWidget);
  });

  testWidgets('a recipe with no usable source link offers no directions', (tester) async {
    const Recipe own = Recipe(id: 'own', title: 'Mine', servings: 2, ingredients: <RecipeIngredient>[]);
    await pumpDetail(tester, r: own, servings: 2);
    expect(find.byKey(const Key('recipe-directions-show')), findsNothing);
    expect(find.byKey(const Key('recipe-source-link')), findsNothing);

    const Recipe odd = Recipe(
        id: 'odd', title: 'Odd', servings: 2, ingredients: <RecipeIngredient>[], sourceUrl: 'javascript:alert(1)');
    await pumpDetail(tester, r: odd, servings: 2);
    expect(find.byKey(const Key('recipe-directions-show')), findsNothing);
  });
}
