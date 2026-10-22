import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart' show FmChip;
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/pages/recipes_page.dart';
import 'package:food_manager/services/directions_fetcher.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/recipe_category_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// My recipes filter row (P4h), laid out like the Shopping List's: All (N), Favourites (N), then every
// category with its count, one at a time.

Recipe recipe(String id, String title, [List<String> tags = const <String>[]]) => Recipe(
      id: id,
      title: title,
      servings: 2,
      ingredients: const <RecipeIngredient>[RecipeIngredient(name: 'rice')],
      tags: tags,
    );

void main() {
  late InMemoryMyRecipesRepository myRecipes;
  late RecipeCategoryService categories;

  setUp(() {
    myRecipes = InMemoryMyRecipesRepository();
    categories = RecipeCategoryService();
  });

  Future<void> pump(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
    });
    final SettingsService settings = SettingsService();
    final EntitlementService entitlement = EntitlementService(provider: StubPurchaseProvider(), settings: settings);
    await entitlement.hydrate();
    tester.view.physicalSize = const Size(3200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: RecipesPage(
        entitlement: entitlement,
        settings: settings,
        myRecipes: myRecipes,
        directions: FakeDirectionsFetcher(),
        openUrl: (Uri url) async => true,
        categories: categories,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> seed() async {
    await myRecipes.saveOwn(recipe('stew', 'Gran stew', <String>['Main', 'Slow cooker', 'Dinner']));
    await myRecipes.saveOwn(recipe('mash', 'Mash', <String>['Sides', 'Vegetarian']));
    await myRecipes.saveOwn(recipe('crumble', 'Apple crumble', <String>['Desserts']));
    await myRecipes.saveOwn(recipe('plain', 'Plain rice'));
    await myRecipes.setFavourite(recipe('crumble', 'Apple crumble', <String>['Desserts']), true);
  }

  Finder row(String id) => find.byKey(Key('recipe-row-$id'));
  Finder chip(String name) => find.byKey(Key('recipes-filter-$name'));
  String label(WidgetTester tester, String name) {
    final Finder text = find.descendant(of: chip(name), matching: find.byType(Text));
    return tester.widget<Text>(text.first).data ?? '';
  }

  testWidgets('no chips while there are no recipes', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('recipes-filters')), findsNothing);
    expect(find.byKey(const Key('recipes-my-empty')), findsOneWidget);
  });

  testWidgets('the row is All, Favourites, then every category, even an empty one, each with its count',
      (tester) async {
    await seed();
    await pump(tester);

    expect(label(tester, 'all'), 'All (4)');
    expect(label(tester, 'favourites'), '❤️ Favourites (1)');
    expect(label(tester, 'category-main'), '🍽️ Main (1)');
    expect(label(tester, 'category-sides'), '🥗 Sides (1)');
    expect(label(tester, 'category-desserts'), '🍰 Desserts (1)');
    expect(label(tester, 'category-starters'), '🥣 Starters (0)');
    expect(label(tester, 'category-sauces'), '🫙 Sauces (0)');
    expect(find.byKey(const Key('recipes-filter-category-dinner')), findsNothing,
        reason: 'meal and diet are not categories');
  });

  testWidgets('All is chosen at first and shows everything', (tester) async {
    await seed();
    await pump(tester);
    expect(tester.widget<FmChip>(chip('all')).selected, isTrue);
    expect(tester.widget<FmChip>(chip('favourites')).selected, isFalse);
    for (final String id in <String>['stew', 'mash', 'crumble', 'plain']) {
      expect(row(id), findsOneWidget, reason: id);
    }
  });

  testWidgets('a category shows only its recipes, and choosing another replaces it', (tester) async {
    await seed();
    await pump(tester);

    await tester.tap(chip('category-main'));
    await tester.pumpAndSettle();
    expect(row('stew'), findsOneWidget);
    expect(row('mash'), findsNothing);
    expect(row('plain'), findsNothing);

    await tester.tap(chip('category-sides'));
    await tester.pumpAndSettle();
    expect(row('mash'), findsOneWidget);
    expect(row('stew'), findsNothing, reason: 'one at a time, like the Shopping List');
  });

  testWidgets('a recipe in several categories shows under each', (tester) async {
    await seed();
    await myRecipes.saveOwn(recipe('stew', 'Gran stew', <String>['Main', 'Slow cooker', 'Dinner']));
    await categories.add('Slow cooker', '🍲');
    await pump(tester);

    await tester.tap(chip('category-slow cooker'));
    await tester.pumpAndSettle();
    expect(row('stew'), findsOneWidget);
    await tester.tap(chip('category-main'));
    await tester.pumpAndSettle();
    expect(row('stew'), findsOneWidget);
    expect(label(tester, 'all'), 'All (4)', reason: 'All counts a recipe once');
  });

  testWidgets('Favourites shows only favourites, and All brings everything back', (tester) async {
    await seed();
    await pump(tester);

    await tester.tap(chip('favourites'));
    await tester.pumpAndSettle();
    expect(row('crumble'), findsOneWidget);
    expect(row('stew'), findsNothing);

    await tester.tap(chip('all'));
    await tester.pumpAndSettle();
    expect(row('stew'), findsOneWidget);
    expect(row('crumble'), findsOneWidget);
  });

  testWidgets('an empty category says so and how to fill it, and Show all recipes goes back', (tester) async {
    await seed();
    await pump(tester);

    await tester.tap(chip('category-starters'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recipes-filter-none')), findsOneWidget);
    expect(find.text('No recipes in Starters yet'), findsOneWidget);
    expect(find.textContaining('tick Starters'), findsOneWidget);

    await tester.tap(find.byKey(const Key('recipes-filters-clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recipes-filter-none')), findsNothing);
    expect(row('stew'), findsOneWidget);
  });

  testWidgets('no favourites yet says so', (tester) async {
    await myRecipes.saveOwn(recipe('stew', 'Gran stew', <String>['Main']));
    await pump(tester);
    await tester.tap(chip('favourites'));
    await tester.pumpAndSettle();
    expect(find.text('No favourites yet'), findsOneWidget);
  });

  testWidgets('a category the user adds appears as a chip with its count, and removing it drops the filter',
      (tester) async {
    await seed();
    await pump(tester);
    expect(chip('category-weeknight'), findsNothing);

    await categories.add('Weeknight', '🌙');
    await tester.pumpAndSettle();
    expect(label(tester, 'category-weeknight'), '🌙 Weeknight (0)');

    await tester.tap(chip('category-weeknight'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recipes-filter-none')), findsOneWidget);

    await categories.remove('Weeknight');
    await tester.pumpAndSettle();
    expect(chip('category-weeknight'), findsNothing);
    expect(row('stew'), findsOneWidget, reason: 'a removed category no longer filters');
  });

  testWidgets('a recipe with no category is in All only', (tester) async {
    await seed();
    await pump(tester);
    await tester.tap(chip('category-desserts'));
    await tester.pumpAndSettle();
    expect(row('plain'), findsNothing);
  });

  testWidgets('the manage button opens the categories page', (tester) async {
    await seed();
    await pump(tester);
    await tester.tap(find.byKey(const Key('recipes-manage-categories')));
    await tester.pumpAndSettle();
    expect(find.text('Recipe categories'), findsOneWidget);
    expect(find.byKey(const Key('recipe-category-main')), findsOneWidget);
  });
}
