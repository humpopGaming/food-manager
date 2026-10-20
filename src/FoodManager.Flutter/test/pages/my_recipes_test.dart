import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/pages/recipe_account_gate.dart';
import 'package:food_manager/pages/recipes_page.dart';
import 'package:food_manager/services/directions_fetcher.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/fake_recipe_source.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// My recipes (#76, P4b): the + menu, own recipes next to favourites, edit and delete, and the
// signed-out gating of saving and favouriting.

void main() {
  late FakeRecipeSource source;
  late InMemoryMyRecipesRepository myRecipes;
  bool signedIn = true;
  int signInCalls = 0;

  const Recipe mine = Recipe(
    id: 'own-1',
    title: 'Gran stew',
    servings: 4,
    prepMinutes: 15,
    ingredients: <RecipeIngredient>[RecipeIngredient(quantity: 2, unit: 'kg', name: 'beef')],
    method: 'Brown the beef. Simmer for two hours.',
    notes: 'Better the next day',
  );

  setUp(() {
    source = FakeRecipeSource();
    myRecipes = InMemoryMyRecipesRepository();
    signedIn = true;
    signInCalls = 0;
  });

  Future<void> pump(WidgetTester tester, {bool premium = true}) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      if (premium) 'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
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
        source: source,
        settings: settings,
        myRecipes: myRecipes,
        directions: FakeDirectionsFetcher(),
        openUrl: (Uri url) async => true,
        gate: RecipeAccountGate(
          isSignedIn: () => signedIn,
          signIn: (BuildContext context) async {
            signInCalls++;
            signedIn = true;
            return true;
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openNewRecipe(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('recipes-tab-my')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('recipes-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('recipes-add-new')));
    await tester.pumpAndSettle();
  }

  group('the + menu', () {
    testWidgets('offers New recipe, and Import from website shown but disabled', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('recipes-tab-my')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipes-add')));
      await tester.pumpAndSettle();

      expect(find.text('New recipe'), findsOneWidget);
      expect(find.text('Import from website'), findsOneWidget);
      expect(find.text('Coming soon'), findsOneWidget);
      final ListTile import = tester.widget<ListTile>(find.byKey(const Key('recipes-add-import')));
      expect(import.enabled, isFalse);
    });

    testWidgets('New recipe opens the form, and a saved recipe appears under My recipes', (tester) async {
      await pump(tester);
      await openNewRecipe(tester);
      await tester.enterText(find.byKey(const Key('recipe-form-title')), 'Quick omelette');
      await tester.enterText(find.byKey(const Key('recipe-form-name-0')), 'eggs');
      await tester.ensureVisible(find.byKey(const Key('recipe-form-preview')));
      await tester.tap(find.byKey(const Key('recipe-form-preview')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();

      expect(find.text('MY RECIPES'), findsOneWidget);
      expect(find.text('Quick omelette'), findsOneWidget);
      expect(myRecipes.own.value, hasLength(1));
    });

    testWidgets('a new recipe starts at the "I usually cook for" count', (tester) async {
      await pump(tester);
      await openNewRecipe(tester);
      expect(find.text('2'), findsOneWidget, reason: 'servings box shows the default of 2');
    });
  });

  group('My recipes list', () {
    testWidgets('a user with own recipes lands on My recipes, with them above favourites', (tester) async {
      await myRecipes.saveOwn(mine);
      await myRecipes.setFavourite(fixtureRecipes.first, true);
      await pump(tester);

      expect(find.text('MY RECIPES'), findsOneWidget);
      expect(find.text('FAVOURITES'), findsOneWidget);
      expect(find.byKey(const Key('recipe-row-own-1')), findsOneWidget);
      expect(find.byKey(const Key('recipe-row-fx01')), findsOneWidget);
      expect(source.searchCount, 0, reason: 'Browse is not loaded until it is opened');
    });

    testWidgets('an own recipe that is also a favourite is listed once', (tester) async {
      await myRecipes.saveOwn(mine);
      await myRecipes.setFavourite(mine, true);
      await pump(tester);
      expect(find.byKey(const Key('recipe-row-own-1')), findsOneWidget);
      expect(find.text('FAVOURITES'), findsNothing);
    });

    testWidgets('own recipes open with no connection and show the method and notes', (tester) async {
      await myRecipes.saveOwn(mine);
      source.unavailable = true;
      await pump(tester);
      await tester.tap(find.byKey(const Key('recipe-row-own-1')));
      await tester.pumpAndSettle();

      expect(find.text('Gran stew'), findsOneWidget);
      expect(find.byKey(const Key('recipe-method')), findsOneWidget);
      expect(find.text('Brown the beef. Simmer for two hours.'), findsOneWidget);
      expect(find.text('Better the next day'), findsOneWidget);
    });
  });

  group('edit and delete', () {
    Future<void> openMine(WidgetTester tester) async {
      await myRecipes.saveOwn(mine);
      await pump(tester);
      await tester.tap(find.byKey(const Key('recipe-row-own-1')));
      await tester.pumpAndSettle();
    }

    testWidgets('only your own recipes have the Edit/Delete menu', (tester) async {
      await myRecipes.setFavourite(fixtureRecipes.first, true);
      await pump(tester);
      await tester.tap(find.byKey(const Key('recipe-row-fx01')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipe-own-menu')), findsNothing);
    });

    testWidgets('Edit changes the recipe and the page shows the change', (tester) async {
      await openMine(tester);
      await tester.tap(find.byKey(const Key('recipe-own-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-own-edit')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('recipe-form-title')), 'Gran best stew');
      await tester.ensureVisible(find.byKey(const Key('recipe-form-preview')));
      await tester.tap(find.byKey(const Key('recipe-form-preview')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();

      expect(find.text('Gran best stew'), findsOneWidget);
      expect(myRecipes.own.value.single.title, 'Gran best stew');
    });

    testWidgets('Delete asks first, then removes the recipe and returns to the list', (tester) async {
      await openMine(tester);
      await tester.tap(find.byKey(const Key('recipe-own-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-own-delete')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipe-delete-dialog')), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(myRecipes.own.value, hasLength(1));

      await tester.tap(find.byKey(const Key('recipe-own-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-own-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-delete-confirm')));
      await tester.pumpAndSettle();

      expect(myRecipes.own.value, isEmpty);
      expect(find.byKey(const Key('recipes-my-empty')), findsOneWidget);
    });

    testWidgets('a failed delete keeps the recipe and says so', (tester) async {
      await openMine(tester);
      myRecipes.failWrites = true;
      await tester.tap(find.byKey(const Key('recipe-own-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-own-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-delete-confirm')));
      await tester.pumpAndSettle();

      expect(find.textContaining("Couldn't delete"), findsOneWidget);
      expect(myRecipes.own.value, hasLength(1));
    });
  });

  group('signed-out gating', () {
    testWidgets('browsing works signed out', (tester) async {
      signedIn = false;
      await pump(tester);
      expect(find.text('Chicken tikka masala'), findsOneWidget);
      expect(find.byKey(const Key('recipes-sign-in-dialog')), findsNothing);
    });

    testWidgets('favouriting signed out explains first, and "Not now" leaves it unfavourited', (tester) async {
      signedIn = false;
      await pump(tester);
      await tester.tap(find.byKey(const Key('recipe-favourite-fx01')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipes-sign-in-dialog')), findsOneWidget);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(myRecipes.isFavourite('fx01'), isFalse);
      expect(signInCalls, 0);
    });

    testWidgets('agreeing signs in and then keeps the favourite', (tester) async {
      signedIn = false;
      await pump(tester);
      await tester.tap(find.byKey(const Key('recipe-favourite-fx01')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipes-sign-in-confirm')));
      await tester.pumpAndSettle();

      expect(signInCalls, 1);
      expect(myRecipes.isFavourite('fx01'), isTrue);
    });

    testWidgets('removing a favourite never asks for sign-in', (tester) async {
      await myRecipes.setFavourite(fixtureRecipes.first, true);
      signedIn = false;
      await pump(tester);
      await tester.tap(find.byKey(const Key('recipe-favourite-fx01')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipes-sign-in-dialog')), findsNothing);
      expect(myRecipes.isFavourite('fx01'), isFalse);
    });

    testWidgets('saving a new recipe signed out explains and routes to sign-in', (tester) async {
      signedIn = false;
      await pump(tester);
      await openNewRecipe(tester);
      await tester.enterText(find.byKey(const Key('recipe-form-title')), 'Toast');
      await tester.enterText(find.byKey(const Key('recipe-form-name-0')), 'bread');
      await tester.ensureVisible(find.byKey(const Key('recipe-form-preview')));
      await tester.tap(find.byKey(const Key('recipe-form-preview')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipes-sign-in-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('recipes-sign-in-confirm')));
      await tester.pumpAndSettle();

      expect(signInCalls, 1);
      expect(myRecipes.own.value.single.title, 'Toast');
    });
  });

  group('free users', () {
    testWidgets('cannot reach My recipes, the + menu or the form', (tester) async {
      await myRecipes.saveOwn(mine);
      await pump(tester, premium: false);
      expect(find.text('Go Premium'), findsOneWidget);
      expect(find.byKey(const Key('recipes-add')), findsNothing);
      expect(find.byKey(const Key('recipe-row-own-1')), findsNothing);
      expect(find.byKey(const Key('recipe-form-title')), findsNothing);
    });
  });
}
