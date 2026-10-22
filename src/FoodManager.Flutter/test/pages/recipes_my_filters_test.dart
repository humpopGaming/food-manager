import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/pages/recipes_page.dart';
import 'package:food_manager/services/directions_fetcher.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// My recipes filter chips (P4h): Favourites, and the course, meal and diet tags the recipes use.

Recipe recipe(String id, String title, [List<String> tags = const <String>[]]) => Recipe(
      id: id,
      title: title,
      servings: 2,
      ingredients: const <RecipeIngredient>[RecipeIngredient(name: 'rice')],
      tags: tags,
    );

void main() {
  late InMemoryMyRecipesRepository myRecipes;

  setUp(() => myRecipes = InMemoryMyRecipesRepository());

  Future<void> pump(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
    });
    final SettingsService settings = SettingsService();
    final EntitlementService entitlement = EntitlementService(provider: StubPurchaseProvider(), settings: settings);
    await entitlement.hydrate();
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: RecipesPage(
        entitlement: entitlement,
        settings: settings,
        myRecipes: myRecipes,
        directions: FakeDirectionsFetcher(),
        openUrl: (Uri url) async => true,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> seed() async {
    await myRecipes.saveOwn(recipe('stew', 'Gran stew', <String>['Main', 'Dinner']));
    await myRecipes.saveOwn(recipe('mash', 'Mash', <String>['Side', 'Vegetarian']));
    await myRecipes.saveOwn(recipe('crumble', 'Apple crumble', <String>['Dessert']));
    await myRecipes.saveOwn(recipe('plain', 'Plain rice'));
    await myRecipes.setFavourite(recipe('crumble', 'Apple crumble', <String>['Dessert']), true);
  }

  Finder row(String id) => find.byKey(Key('recipe-row-$id'));
  Finder chip(String name) => find.byKey(Key('recipes-filter-$name'));

  testWidgets('no chips while there are no recipes', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('recipes-filters')), findsNothing);
    expect(find.byKey(const Key('recipes-my-empty')), findsOneWidget);
  });

  testWidgets('the chips are Favourites and only the tags the recipes use', (tester) async {
    await seed();
    await pump(tester);

    expect(find.byKey(const Key('recipes-filters')), findsOneWidget);
    expect(chip('favourites'), findsOneWidget);
    for (final String tag in <String>['main', 'side', 'dessert', 'dinner', 'vegetarian']) {
      expect(chip('tag-$tag'), findsOneWidget, reason: tag);
    }
    for (final String tag in <String>['starter', 'snack', 'drink', 'sauce', 'vegan', 'breakfast']) {
      expect(chip('tag-$tag'), findsNothing, reason: tag);
    }
  });

  testWidgets('Favourites shows only favourites, and tapping again shows everything', (tester) async {
    await seed();
    await pump(tester);

    await tester.tap(chip('favourites'));
    await tester.pumpAndSettle();
    expect(row('crumble'), findsOneWidget);
    expect(row('stew'), findsNothing);
    expect(row('mash'), findsNothing);

    await tester.tap(chip('favourites'));
    await tester.pumpAndSettle();
    expect(row('stew'), findsOneWidget);
    expect(row('crumble'), findsOneWidget);
  });

  testWidgets('a course chip shows that course; two chips show either', (tester) async {
    await seed();
    await pump(tester);

    await tester.tap(chip('tag-main'));
    await tester.pumpAndSettle();
    expect(row('stew'), findsOneWidget);
    expect(row('mash'), findsNothing);
    expect(row('plain'), findsNothing);

    await tester.tap(chip('tag-side'));
    await tester.pumpAndSettle();
    expect(row('stew'), findsOneWidget);
    expect(row('mash'), findsOneWidget);
    expect(row('crumble'), findsNothing);
  });

  testWidgets('Favourites and a course must both hold', (tester) async {
    await seed();
    await pump(tester);

    await tester.tap(chip('favourites'));
    await tester.tap(chip('tag-main'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('recipes-filter-none')), findsOneWidget);
    expect(row('crumble'), findsNothing);
  });

  testWidgets('nothing matching says so and Clear filters brings everything back', (tester) async {
    await seed();
    await pump(tester);

    await tester.tap(chip('tag-main'));
    await tester.tap(chip('tag-side'));
    await tester.tap(chip('favourites'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recipes-filter-none')), findsOneWidget);
    expect(find.textContaining('No recipes match'), findsOneWidget);

    await tester.tap(find.byKey(const Key('recipes-filters-clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recipes-filter-none')), findsNothing);
    expect(row('stew'), findsOneWidget);
    expect(row('plain'), findsOneWidget);
  });

  testWidgets('a recipe with no tags is shown when nothing is chosen and hidden by any tag chip', (tester) async {
    await seed();
    await pump(tester);
    expect(row('plain'), findsOneWidget);

    await tester.tap(chip('tag-dessert'));
    await tester.pumpAndSettle();
    expect(row('plain'), findsNothing);
  });

  testWidgets('a chip for a tag disappears when its last recipe is deleted, and the filter does not strand the user',
      (tester) async {
    await seed();
    await pump(tester);

    await tester.tap(chip('tag-dessert'));
    await tester.pumpAndSettle();
    await myRecipes.deleteOwn('crumble');
    await tester.pumpAndSettle();

    expect(chip('tag-dessert'), findsNothing);
    expect(row('stew'), findsOneWidget, reason: 'a filter on a tag nothing has any more is dropped');
  });
}
