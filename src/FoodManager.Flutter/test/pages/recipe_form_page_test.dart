import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:food_manager/design/core/chip.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/pages/recipe_account_gate.dart';
import 'package:food_manager/pages/recipe_form_page.dart';
import 'package:food_manager/services/my_recipes_repository.dart';

// The New recipe / Edit recipe form (#76, P4b).

void main() {
  late InMemoryMyRecipesRepository repo;
  late List<(Object, String)> reported;
  Recipe? popped;
  int signInCalls = 0;
  bool signedIn = true;
  bool signInSucceeds = true;

  setUp(() {
    repo = InMemoryMyRecipesRepository();
    reported = <(Object, String)>[];
    popped = null;
    signInCalls = 0;
    signedIn = true;
    signInSucceeds = true;
  });

  RecipeAccountGate gate() => RecipeAccountGate(
        isSignedIn: () => signedIn,
        signIn: (BuildContext context) async {
          signInCalls++;
          if (signInSucceeds) signedIn = true;
          return signInSucceeds;
        },
      );

  Future<void> pumpForm(
    WidgetTester tester, {
    Recipe? existing,
    List<String>? names,
  }) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                popped = await Navigator.of(context).push<Recipe>(
                  MaterialPageRoute<Recipe>(
                    builder: (_) => RecipeFormPage(
                      myRecipes: repo,
                      existing: existing,
                      gate: gate(),
                      ingredientNames: names == null ? null : () async => names,
                      onError: (Object e, StackTrace? s, String c) => reported.add((e, c)),
                    ),
                  ),
                );
              },
              child: const Text('open form'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open form'));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String key, String text) async {
    await tester.enterText(find.byKey(Key(key)), text);
  }

  Future<void> fillMinimum(WidgetTester tester) async {
    await type(tester, 'recipe-form-title', 'Lentil dal');
    await type(tester, 'recipe-form-qty-0', '1 1/2');
    await type(tester, 'recipe-form-unit-0', 'cups');
    await type(tester, 'recipe-form-name-0', 'red lentils');
  }

  Future<void> preview(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('recipe-form-preview')));
    await tester.tap(find.byKey(const Key('recipe-form-preview')));
    await tester.pumpAndSettle();
  }

  group('validation', () {
    testWidgets('an empty form shows what is missing and does not preview', (tester) async {
      await pumpForm(tester);
      await type(tester, 'recipe-form-servings', '');
      await preview(tester);

      expect(find.text('Give the recipe a name'), findsOneWidget);
      expect(find.text('How many does it serve?'), findsOneWidget);
      expect(find.text('Add at least one ingredient'), findsOneWidget);
      expect(find.byKey(const Key('recipe-form-save')), findsNothing);
    });

    testWidgets('a bad amount is flagged on its row', (tester) async {
      await pumpForm(tester);
      await fillMinimum(tester);
      await type(tester, 'recipe-form-qty-0', 'lots');
      await preview(tester);
      expect(find.textContaining('should be a number'), findsOneWidget);
    });

    testWidgets('a source link that is not a web address is flagged', (tester) async {
      await pumpForm(tester);
      await fillMinimum(tester);
      await type(tester, 'recipe-form-source', 'ftp://x.com/y');
      await preview(tester);
      expect(find.textContaining('web address'), findsOneWidget);
    });
  });

  group('preview then confirm', () {
    testWidgets('Preview shows the recipe as it will be kept, and nothing is saved yet', (tester) async {
      await pumpForm(tester);
      await fillMinimum(tester);
      await type(tester, 'recipe-form-method', 'Simmer for 20 minutes.');
      await preview(tester);

      expect(find.text('Lentil dal'), findsOneWidget);
      expect(find.textContaining('red lentils'), findsOneWidget);
      expect(find.text('Simmer for 20 minutes.'), findsOneWidget);
      expect(repo.own.value, isEmpty);
    });

    testWidgets('Edit goes back to the form with everything still typed', (tester) async {
      await pumpForm(tester);
      await fillMinimum(tester);
      await preview(tester);
      await tester.tap(find.byKey(const Key('recipe-form-edit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('recipe-form-preview')), findsOneWidget);
      expect(find.text('Lentil dal'), findsOneWidget);
    });

    testWidgets('Save stores the recipe on the device and returns it', (tester) async {
      await pumpForm(tester);
      await fillMinimum(tester);
      await type(tester, 'recipe-form-tags', 'quick, vegetarian');
      await preview(tester);
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();

      expect(repo.own.value.single.title, 'Lentil dal');
      expect(repo.own.value.single.ingredients.single.quantity, 1.5);
      expect(repo.own.value.single.tags, <String>['quick', 'vegetarian']);
      expect(popped?.id, repo.own.value.single.id);
      expect(find.text('open form'), findsOneWidget, reason: 'back on the previous page');
    });

    testWidgets('one-tap tags add and remove meal and diet tags in the tags box, alongside typed ones', (tester) async {
      await pumpForm(tester);
      await fillMinimum(tester);
      await type(tester, 'recipe-form-tags', 'comfort');

      for (final String tag in <String>['dinner', 'vegan']) {
        await tester.ensureVisible(find.byKey(Key('recipe-form-tag-$tag')));
        await tester.tap(find.byKey(Key('recipe-form-tag-$tag')));
        await tester.pump();
      }
      expect(tester.widget<TextField>(find.byKey(const Key('recipe-form-tags'))).controller!.text,
          'comfort, Dinner, Vegan');
      expect(tester.widget<FmChip>(find.byKey(const Key('recipe-form-tag-dinner'))).selected, isTrue);
      expect(tester.widget<FmChip>(find.byKey(const Key('recipe-form-tag-lunch'))).selected, isFalse);

      await tester.tap(find.byKey(const Key('recipe-form-tag-dinner')));
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const Key('recipe-form-tags'))).controller!.text, 'comfort, Vegan');

      await preview(tester);
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();
      expect(repo.own.value.single.tags, <String>['comfort', 'Vegan']);
    });

    testWidgets('Categories and Meal and diet sit near the top, one scrollable row each, with the plus first',
        (tester) async {
      await pumpForm(tester);

      final double nameTop = tester.getTopLeft(find.byKey(const Key('recipe-form-title'))).dy;
      final double categoriesTitle = tester.getTopLeft(find.text('Categories')).dy;
      final double dietTitle = tester.getTopLeft(find.text('Meal and diet')).dy;
      final double servesTop = tester.getTopLeft(find.byKey(const Key('recipe-form-servings'))).dy;
      expect(categoriesTitle, greaterThan(nameTop));
      expect(dietTitle, greaterThan(categoriesTitle));
      expect(servesTop, greaterThan(dietTitle), reason: 'both rows come before the amounts and ingredients');

      for (final String row in <String>['recipe-form-categories-row', 'recipe-form-diet-row']) {
        expect(tester.widget<SingleChildScrollView>(find.byKey(Key(row))).scrollDirection, Axis.horizontal,
            reason: row);
      }

      // One row each: every chip in a row sits at the same height.
      final List<Finder> categoryChips = <Finder>[
        find.byKey(const Key('recipe-form-category-new')),
        for (final String c in <String>['main', 'sides', 'desserts', 'starters', 'snacks', 'drinks', 'sauces'])
          find.byKey(Key('recipe-form-category-$c')),
      ];
      final Set<double> categoryTops = <double>{for (final Finder f in categoryChips) tester.getTopLeft(f).dy};
      expect(categoryTops, hasLength(1), reason: 'categories stay on one row');
      final Set<double> dietTops = <double>{
        for (final String t in <String>['breakfast', 'lunch', 'dinner', 'vegan'])
          tester.getTopLeft(find.byKey(Key('recipe-form-tag-$t'))).dy,
      };
      expect(dietTops, hasLength(1), reason: 'meal and diet stay on one row');

      // The plus is the first item of the categories row.
      final double plusLeft = tester.getTopLeft(categoryChips.first).dx;
      for (final Finder f in categoryChips.skip(1)) {
        expect(tester.getTopLeft(f).dx, greaterThan(plusLeft));
      }
    });

    testWidgets('the form offers the categories as one-tap choices, and a recipe can take several', (tester) async {
      await pumpForm(tester);
      await fillMinimum(tester);

      for (final String c in <String>['main', 'sides', 'desserts', 'starters', 'snacks', 'drinks', 'sauces']) {
        expect(find.byKey(Key('recipe-form-category-$c')), findsOneWidget, reason: c);
      }
      for (final String c in <String>['sides', 'main']) {
        await tester.ensureVisible(find.byKey(Key('recipe-form-category-$c')));
        await tester.tap(find.byKey(Key('recipe-form-category-$c')));
        await tester.pump();
      }
      expect(tester.widget<TextField>(find.byKey(const Key('recipe-form-tags'))).controller!.text, 'Sides, Main');

      await preview(tester);
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();
      expect(repo.own.value.single.tags, <String>['Sides', 'Main']);
    });

    testWidgets('a new category made in the form is added to the list and ticked for this recipe', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await pumpForm(tester);
      await fillMinimum(tester);

      await tester.ensureVisible(find.byKey(const Key('recipe-form-category-new')));
      await tester.tap(find.byKey(const Key('recipe-form-category-new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('recipe-form-category-name')), 'Slow cooker');
      await tester.tap(find.byKey(const Key('recipe-form-category-add')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('recipe-form-category-slow cooker')), findsOneWidget);
      expect(tester.widget<FmChip>(find.byKey(const Key('recipe-form-category-slow cooker'))).selected, isTrue);
      expect(tester.widget<TextField>(find.byKey(const Key('recipe-form-tags'))).controller!.text, 'Slow Cooker');
    });

    testWidgets('naming a new category the same as one that exists just ticks that one', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await pumpForm(tester);
      await fillMinimum(tester);

      await tester.ensureVisible(find.byKey(const Key('recipe-form-category-new')));
      await tester.tap(find.byKey(const Key('recipe-form-category-new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('recipe-form-category-name')), 'desserts');
      await tester.tap(find.byKey(const Key('recipe-form-category-add')));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(find.byKey(const Key('recipe-form-tags'))).controller!.text, 'Desserts');
    });

    testWidgets('a tag typed in lower case shows its chip as chosen, and tapping it removes it', (tester) async {
      await pumpForm(tester);
      await type(tester, 'recipe-form-tags', 'breakfast, quick');
      await tester.pump();

      expect(tester.widget<FmChip>(find.byKey(const Key('recipe-form-tag-breakfast'))).selected, isTrue);
      await tester.ensureVisible(find.byKey(const Key('recipe-form-tag-breakfast')));
      await tester.tap(find.byKey(const Key('recipe-form-tag-breakfast')));
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const Key('recipe-form-tags'))).controller!.text, 'quick');
    });

    testWidgets('a save with no connection says so, offers Retry, and is not reported as a bug', (tester) async {
      await pumpForm(tester);
      await fillMinimum(tester);
      await preview(tester);
      repo
        ..failWrites = true
        ..failWith = const SocketException('offline');
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();

      expect(find.textContaining('connection'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.byKey(const Key('recipe-form-save')), findsOneWidget);
      expect(reported, isEmpty);
    });

    testWidgets('a failed save keeps the user on the preview with a message, and reports it', (tester) async {
      await pumpForm(tester);
      await fillMinimum(tester);
      await preview(tester);
      repo.failWrites = true;
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();

      expect(find.textContaining("Couldn't save your recipe"), findsOneWidget);
      expect(find.byKey(const Key('recipe-form-save')), findsOneWidget);
      expect(repo.own.value, isEmpty);
      expect(reported.single.$2, 'recipes.saveOwn');

      repo.failWrites = false;
      await tester.pump(const Duration(seconds: 5)); // the message goes away
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();
      expect(repo.own.value, hasLength(1));
    });
  });

  group('ingredients', () {
    testWidgets('Paste a list splits the lines into rows', (tester) async {
      await pumpForm(tester);
      await tester.tap(find.byKey(const Key('recipe-form-paste')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('recipe-form-paste-field')), '2 cups flour\n1 tsp salt\n\n3 eggs');
      await tester.tap(find.byKey(const Key('recipe-form-paste-confirm')));
      await tester.pumpAndSettle();

      expect(find.text('flour'), findsOneWidget);
      expect(find.text('salt'), findsOneWidget);
      expect(find.text('eggs'), findsOneWidget);
      expect(find.text('cups'), findsOneWidget);
      // The three empty starter rows made room for the pasted ones rather than staying as blanks.
      expect(find.byKey(const Key('recipe-form-name-3')), findsNothing);
    });

    testWidgets('rows can be added and removed', (tester) async {
      await pumpForm(tester);
      await tester.ensureVisible(find.byKey(const Key('recipe-form-add-ingredient')));
      await tester.tap(find.byKey(const Key('recipe-form-add-ingredient')));
      await tester.pump();
      expect(find.byKey(const Key('recipe-form-name-3')), findsOneWidget);

      await tester.tap(find.byKey(const Key('recipe-form-remove-3')));
      await tester.pump();
      expect(find.byKey(const Key('recipe-form-name-3')), findsNothing);
    });

    testWidgets('typing a name offers matching item names', (tester) async {
      await pumpForm(tester, names: <String>['Red lentils', 'Red onion', 'Rice']);
      await tester.enterText(find.byKey(const Key('recipe-form-name-0')), 'red');
      await tester.pumpAndSettle();
      expect(find.text('Red lentils'), findsOneWidget);
      expect(find.text('Rice'), findsNothing);

      await tester.tap(find.text('Red lentils'));
      await tester.pumpAndSettle();
      expect(find.text('Red lentils'), findsOneWidget);
    });
  });

  group('signed-out gating', () {
    testWidgets('saving explains and offers sign-in; "Not now" saves nothing', (tester) async {
      signedIn = false;
      await pumpForm(tester);
      await fillMinimum(tester);
      await preview(tester);
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('recipes-sign-in-dialog')), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      expect(signInCalls, 0);
      expect(repo.own.value, isEmpty);
      expect(find.byKey(const Key('recipe-form-save')), findsOneWidget, reason: 'the draft is kept');
    });

    testWidgets('agreeing routes to sign-in and then saves', (tester) async {
      signedIn = false;
      await pumpForm(tester);
      await fillMinimum(tester);
      await preview(tester);
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipes-sign-in-confirm')));
      await tester.pumpAndSettle();

      expect(signInCalls, 1);
      expect(repo.own.value, hasLength(1));
    });

    testWidgets('abandoning sign-in saves nothing', (tester) async {
      signedIn = false;
      signInSucceeds = false;
      await pumpForm(tester);
      await fillMinimum(tester);
      await preview(tester);
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipes-sign-in-confirm')));
      await tester.pumpAndSettle();

      expect(signInCalls, 1);
      expect(repo.own.value, isEmpty);
    });
  });

  group('editing', () {
    const Recipe existing = Recipe(
      id: 'own-1',
      title: 'Old name',
      servings: 6,
      prepMinutes: 10,
      ingredients: <RecipeIngredient>[RecipeIngredient(quantity: 2.5, unit: 'kg', name: 'potatoes')],
      method: 'Roast.',
      tags: <String>['sunday'],
    );

    testWidgets('opens with the saved values, and saving keeps the id', (tester) async {
      await repo.saveOwn(existing);
      await pumpForm(tester, existing: existing);

      expect(find.text('Old name'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
      expect(find.text('2.5'), findsOneWidget);
      expect(find.text('sunday'), findsOneWidget);

      await type(tester, 'recipe-form-title', 'New name');
      await preview(tester);
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();

      expect(repo.own.value.single.id, 'own-1');
      expect(repo.own.value.single.title, 'New name');
      expect(repo.own.value.single.method, 'Roast.');
    });
  });
}
