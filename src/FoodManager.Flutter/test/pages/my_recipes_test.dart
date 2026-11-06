import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/hold_to_edit.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/pages/recipe_account_gate.dart';
import 'package:food_manager/pages/paywall_page.dart';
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

  Future<void> pump(WidgetTester tester, {bool premium = true, bool browse = true}) async {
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
        source: browse ? source : null,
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
    // A free user sees the paywall, which rotates for ever and so never settles.
    if (premium) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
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

  group('edit and delete (holding opens the drawer)', () {
    Future<void> doubleTap(WidgetTester tester, Finder target) async {
      await holdToEdit(tester, target);
      await tester.pumpAndSettle();
    }

    Future<void> saveEdit(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('recipe-edit-save')));
      await tester.pumpAndSettle();
    }

    Future<void> confirmDelete(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('recipe-edit-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-delete-confirm')));
      await tester.pumpAndSettle();
    }

    Future<void> pumpWithMine(WidgetTester tester) async {
      await myRecipes.saveOwn(mine);
      await pump(tester);
    }

    testWidgets('a single tap still opens the recipe', (tester) async {
      await pumpWithMine(tester);
      await tester.tap(find.byKey(const Key('recipe-row-own-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipe-method')), findsOneWidget);
      expect(find.text('Edit Recipe'), findsNothing);
    });

    testWidgets('holding your own recipe opens an Edit Recipe drawer, pre-filled', (tester) async {
      await pumpWithMine(tester);
      await doubleTap(tester, find.byKey(const Key('recipe-row-own-1')));

      expect(find.text('Edit Recipe'), findsOneWidget);
      expect(find.byKey(const Key('fm-bottom-sheet-handle')), findsOneWidget);
      expect(find.text('Gran stew'), findsWidgets);
      expect(find.byKey(const Key('recipe-form-preview')), findsNothing, reason: 'no preview step when editing');
    });

    testWidgets('a favourite you did not write has no edit drawer', (tester) async {
      await myRecipes.setFavourite(fixtureRecipes.first, true);
      await pump(tester);
      await doubleTap(tester, find.byKey(const Key('recipe-row-fx01')));
      expect(find.text('Edit Recipe'), findsNothing);
    });

    testWidgets('Save Changes updates the list', (tester) async {
      await pumpWithMine(tester);
      await doubleTap(tester, find.byKey(const Key('recipe-row-own-1')));
      await tester.enterText(find.byKey(const Key('recipe-form-title')), 'Gran best stew');
      await saveEdit(tester);

      expect(find.text('Edit Recipe'), findsNothing);
      expect(find.text('Gran best stew'), findsOneWidget);
      expect(myRecipes.own.value.single.title, 'Gran best stew');
      expect(myRecipes.own.value.single.method, mine.method);
    });

    testWidgets('an invalid edit stays open and says what is wrong', (tester) async {
      await pumpWithMine(tester);
      await doubleTap(tester, find.byKey(const Key('recipe-row-own-1')));
      await tester.enterText(find.byKey(const Key('recipe-form-title')), '');
      await saveEdit(tester);

      expect(find.text('Give the recipe a name'), findsOneWidget);
      expect(find.text('Edit Recipe'), findsOneWidget);
      expect(myRecipes.own.value.single.title, 'Gran stew');
    });

    testWidgets('Delete Recipe asks first; Cancel keeps it, Delete removes it', (tester) async {
      await pumpWithMine(tester);
      await doubleTap(tester, find.byKey(const Key('recipe-row-own-1')));
      await tester.tap(find.byKey(const Key('recipe-edit-delete')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipe-delete-dialog')), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(myRecipes.own.value, hasLength(1));

      await tester.tap(find.byKey(const Key('recipe-edit-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-delete-confirm')));
      await tester.pumpAndSettle();
      expect(myRecipes.own.value, isEmpty);
      expect(find.byKey(const Key('recipes-my-empty')), findsOneWidget);
    });

    testWidgets('a failed delete keeps the recipe and says so', (tester) async {
      await pumpWithMine(tester);
      await doubleTap(tester, find.byKey(const Key('recipe-row-own-1')));
      myRecipes.failWrites = true;
      await confirmDelete(tester);

      expect(find.textContaining("Couldn't delete"), findsOneWidget);
      expect(myRecipes.own.value, hasLength(1));
    });

    testWidgets('a delete with no connection says so plainly, keeps the recipe, and works once back online',
        (tester) async {
      await pumpWithMine(tester);
      await doubleTap(tester, find.byKey(const Key('recipe-row-own-1')));
      myRecipes
        ..failWrites = true
        ..failWith = const SocketException('offline');
      await confirmDelete(tester);

      expect(find.textContaining('connection'), findsOneWidget);
      expect(myRecipes.own.value, hasLength(1));
      // The drawer stays open, so the user simply deletes again once they are back online.
      myRecipes.failWrites = false;
      await tester.tap(find.byKey(const Key('recipe-edit-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-delete-confirm')));
      await tester.pumpAndSettle();
      expect(myRecipes.own.value, isEmpty);
    });

    testWidgets('a favourite with no connection says so plainly and offers Retry', (tester) async {
      await pump(tester);
      myRecipes
        ..failWrites = true
        ..failWith = const SocketException('offline');
      await tester.tap(find.byKey(const Key('recipe-favourite-fx01')));
      await tester.pumpAndSettle();

      expect(find.textContaining('connection'), findsOneWidget);
      expect(myRecipes.isFavourite('fx01'), isFalse);
      myRecipes.failWrites = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(myRecipes.isFavourite('fx01'), isTrue);
    });

    testWidgets('on the recipe page, holding the name opens the same drawer', (tester) async {
      await pumpWithMine(tester);
      await tester.tap(find.byKey(const Key('recipe-row-own-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipe-own-menu')), findsNothing, reason: 'no separate Edit/Delete menu');

      await doubleTap(tester, find.byKey(const Key('recipe-title')));
      expect(find.text('Edit Recipe'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('recipe-form-title')), 'Gran best stew');
      await saveEdit(tester);

      expect(find.text('Gran best stew'), findsOneWidget, reason: 'the open page shows the change');
    });

    testWidgets('deleting from the recipe page returns to the list', (tester) async {
      await pumpWithMine(tester);
      await tester.tap(find.byKey(const Key('recipe-row-own-1')));
      await tester.pumpAndSettle();
      await doubleTap(tester, find.byKey(const Key('recipe-title')));
      await confirmDelete(tester);

      expect(myRecipes.own.value, isEmpty);
      expect(find.byKey(const Key('recipes-my-empty')), findsOneWidget);
    });

    testWidgets('a recipe that is not yours has no edit on its page', (tester) async {
      await myRecipes.setFavourite(fixtureRecipes.first, true);
      await pump(tester);
      await tester.tap(find.byKey(const Key('recipe-row-fx01')));
      await tester.pumpAndSettle();
      await doubleTap(tester, find.byKey(const Key('recipe-title')));
      expect(find.text('Edit Recipe'), findsNothing);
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
      expect(find.byType(PaywallPage), findsOneWidget);
      expect(find.byKey(const Key('recipes-add')), findsNothing);
      expect(find.byKey(const Key('recipe-row-own-1')), findsNothing);
      expect(find.byKey(const Key('recipe-form-title')), findsNothing);
    });
  });

  group('without Browse (how the app ships)', () {
    testWidgets('there is no tab bar and no Browse: just the user\'s own recipes', (tester) async {
      await pump(tester, browse: false);

      expect(find.byKey(const Key('recipes-tab-browse')), findsNothing);
      expect(find.byKey(const Key('recipes-tab-my')), findsNothing);
      expect(find.text('Browse'), findsNothing);
      expect(find.text('Your recipes'), findsOneWidget);
      expect(find.byKey(const Key('recipes-my-empty')), findsOneWidget);
      expect(find.textContaining('bring one in from a website'), findsOneWidget);
      expect(find.textContaining('Browse for ideas'), findsNothing);
      expect(source.searchCount, 0, reason: 'nothing is fetched from a recipe server');
    });

    testWidgets('a new user can add a recipe straight away and sees it listed', (tester) async {
      await pump(tester, browse: false);
      await tester.tap(find.byKey(const Key('recipes-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipes-add-new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('recipe-form-title')), 'Quick omelette');
      await tester.enterText(find.byKey(const Key('recipe-form-name-0')), 'eggs');
      await tester.ensureVisible(find.byKey(const Key('recipe-form-preview')));
      await tester.tap(find.byKey(const Key('recipe-form-preview')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();

      expect(find.text('Quick omelette'), findsOneWidget);
      expect(myRecipes.own.value, hasLength(1));
    });

    testWidgets('a user with recipes sees them straight away, own above favourites', (tester) async {
      await myRecipes.saveOwn(mine);
      await pump(tester, browse: false);

      expect(find.byKey(const Key('recipe-row-own-1')), findsOneWidget);
      expect(find.byKey(const Key('recipes-my-empty')), findsNothing);
    });

    testWidgets('a free user still gets the paywall, not the recipes', (tester) async {
      await pump(tester, premium: false, browse: false);

      expect(find.byType(PaywallPage), findsOneWidget);
      expect(find.byKey(const Key('recipes-add')), findsNothing);
    });
  });
}
