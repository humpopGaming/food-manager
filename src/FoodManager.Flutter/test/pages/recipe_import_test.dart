import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/recipe_account_gate.dart';
import 'package:food_manager/pages/recipes_page.dart';
import 'package:food_manager/services/directions_fetcher.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/page_fetcher.dart';
import 'package:food_manager/services/recipe_importer.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Import from website (#76, P4e): paste an address, check what was read, save.

String _page({Object? servings = '4 servings', bool withMethod = true, bool withImage = true}) =>
    '<html><head><meta property="og:site_name" content="Made Up Kitchen"></head><body>'
    '<script type="application/ld+json">${jsonEncode(<String, Object?>{
          '@type': 'Recipe',
          'name': 'Lemon chicken',
          if (servings != null) 'recipeYield': servings,
          'prepTime': 'PT15M',
          'cookTime': 'PT40M',
          if (withImage) 'image': 'https://img.madeup.example.com/lemon-chicken.jpg',
          'recipeIngredient': <Object?>['800 g chicken thighs', '2 lemons', 'salt'],
          if (withMethod)
            'recipeInstructions': <Object?>[
              <String, Object?>{'@type': 'HowToStep', 'text': 'ZZ-METHOD Roast it.'}
            ],
        })}</script></body></html>';

void main() {
  late FakePageFetcher pages;
  late InMemoryMyRecipesRepository myRecipes;
  bool signedIn = true;
  int signInCalls = 0;

  setUp(() {
    pages = FakePageFetcher();
    myRecipes = InMemoryMyRecipesRepository();
    signedIn = true;
    signInCalls = 0;
  });

  Future<void> pump(WidgetTester tester, {bool withImporter = true}) async {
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
        importer: withImporter ? RecipeImporter(pages: pages) : null,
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

  Future<void> openImport(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('recipes-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('recipes-add-import')));
    await tester.pumpAndSettle();
  }

  Future<void> importAddress(WidgetTester tester, String address) async {
    await tester.enterText(find.byKey(const Key('recipe-import-address')), address);
    await tester.tap(find.byKey(const Key('recipe-import-go')));
    await tester.pumpAndSettle();
  }

  String text(WidgetTester tester, String key) => tester.widget<TextField>(find.byKey(Key(key))).controller!.text;

  group('the + menu', () {
    testWidgets('Import from website is on when the app can import', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('recipes-add')));
      await tester.pumpAndSettle();

      expect(tester.widget<ListTile>(find.byKey(const Key('recipes-add-import'))).enabled, isTrue);
      expect(find.text('Coming soon'), findsNothing);
    });

    testWidgets('without an importer it stays switched off', (tester) async {
      await pump(tester, withImporter: false);
      await tester.tap(find.byKey(const Key('recipes-add')));
      await tester.pumpAndSettle();

      expect(tester.widget<ListTile>(find.byKey(const Key('recipes-add-import'))).enabled, isFalse);
      expect(find.text('Coming soon'), findsOneWidget);
    });
  });

  group('a recipe page', () {
    testWidgets('fills the form for checking: name, serves, times, ingredients and the link', (tester) async {
      pages.result = PageResult.ok(_page());
      await pump(tester);
      await openImport(tester);
      await importAddress(tester, 'madeup.example.com/lemon-chicken');

      expect(pages.calls.single.toString(), 'https://madeup.example.com/lemon-chicken');
      expect(text(tester, 'recipe-form-title'), 'Lemon chicken');
      expect(text(tester, 'recipe-form-servings'), '4');
      expect(text(tester, 'recipe-form-prep'), '15');
      expect(text(tester, 'recipe-form-cook'), '40');
      expect(text(tester, 'recipe-form-name-0'), 'chicken thighs');
      expect(text(tester, 'recipe-form-name-1'), 'lemons');
      expect(find.byKey(const Key('recipe-form-notice')), findsOneWidget);
      expect(find.textContaining('Imported from Made Up Kitchen'), findsOneWidget);
      expect(find.textContaining("couldn't find how many"), findsNothing);
    });

    testWidgets('fills the method and says it was imported with the picture link', (tester) async {
      pages.result = PageResult.ok(_page());
      await pump(tester);
      await openImport(tester);
      await importAddress(tester, 'madeup.example.com/lemon-chicken');

      expect(text(tester, 'recipe-form-method'), '1. ZZ-METHOD Roast it.');
      expect(find.textContaining('method and picture'), findsOneWidget);
      expect(find.textContaining('stays on their site'), findsNothing);
    });

    testWidgets('saving keeps the facts, the link, the method and the picture link', (tester) async {
      pages.result = PageResult.ok(_page());
      await pump(tester);
      await openImport(tester);
      await importAddress(tester, 'madeup.example.com/lemon-chicken');
      await tester.ensureVisible(find.byKey(const Key('recipe-form-preview')));
      await tester.tap(find.byKey(const Key('recipe-form-preview')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();

      expect(find.text('Lemon chicken'), findsOneWidget);
      final saved = myRecipes.own.value.single;
      expect(saved.title, 'Lemon chicken');
      expect(saved.sourceUrl, 'https://madeup.example.com/lemon-chicken');
      expect(saved.sourceName, 'madeup.example.com');
      expect(saved.method, '1. ZZ-METHOD Roast it.');
      expect(saved.imageUrl, 'https://img.madeup.example.com/lemon-chicken.jpg');
      expect(saved.ingredients.length, 3);
    });

    testWidgets('a page with no method or picture still imports, with neither', (tester) async {
      pages.result = PageResult.ok(_page(withMethod: false, withImage: false));
      await pump(tester);
      await openImport(tester);
      await importAddress(tester, 'madeup.example.com/lemon-chicken');
      await tester.ensureVisible(find.byKey(const Key('recipe-form-preview')));
      await tester.tap(find.byKey(const Key('recipe-form-preview')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();

      final saved = myRecipes.own.value.single;
      expect(saved.method, isNull);
      expect(saved.imageUrl, isNull);
    });

    testWidgets('a page with no servings starts at the usual count and asks the user to check', (tester) async {
      pages.result = PageResult.ok(_page(servings: null));
      await pump(tester);
      await openImport(tester);
      await importAddress(tester, 'madeup.example.com/x');

      expect(text(tester, 'recipe-form-servings'), '2');
      expect(find.textContaining("couldn't find how many it serves"), findsOneWidget);
    });

    testWidgets('signed out, importing works and saving then asks to sign in', (tester) async {
      signedIn = false;
      pages.result = PageResult.ok(_page());
      await pump(tester);
      await openImport(tester);
      await importAddress(tester, 'madeup.example.com/lemon-chicken');
      expect(find.byKey(const Key('recipes-sign-in-dialog')), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('recipe-form-preview')));
      await tester.tap(find.byKey(const Key('recipe-form-preview')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-form-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipes-sign-in-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('recipes-sign-in-confirm')));
      await tester.pumpAndSettle();

      expect(signInCalls, 1);
      expect(myRecipes.own.value.single.title, 'Lemon chicken');
    });
  });

  group('when it cannot be imported', () {
    testWidgets('a bad address says so and never reaches the network', (tester) async {
      await pump(tester);
      await openImport(tester);
      await importAddress(tester, 'not an address');

      expect(find.textContaining("doesn't look like a web address"), findsOneWidget);
      expect(pages.calls, isEmpty);
    });

    testWidgets('no connection: a plain message and Try again, which then works', (tester) async {
      pages.result = const PageResult.failed(PageFailure.unavailable);
      await pump(tester);
      await openImport(tester);
      await importAddress(tester, 'madeup.example.com/x');

      expect(find.textContaining("Couldn't reach that page"), findsOneWidget);
      expect(find.byKey(const Key('recipe-import-retry')), findsOneWidget);
      expect(find.byKey(const Key('recipe-form-title')), findsNothing);

      pages.result = PageResult.ok(_page());
      await tester.tap(find.byKey(const Key('recipe-import-retry')));
      await tester.pumpAndSettle();
      expect(text(tester, 'recipe-form-title'), 'Lemon chicken');
    });

    testWidgets('a site that does not allow it: says so and offers to write it in yourself, link filled in',
        (tester) async {
      pages.result = const PageResult.failed(PageFailure.blocked);
      await pump(tester);
      await openImport(tester);
      await importAddress(tester, 'blocked.example.com/soup');

      expect(find.textContaining("doesn't let apps read its pages"), findsOneWidget);
      await tester.tap(find.byKey(const Key('recipe-import-manual')));
      await tester.pumpAndSettle();

      expect(text(tester, 'recipe-form-title'), '');
      expect(text(tester, 'recipe-form-source'), 'https://blocked.example.com/soup');
    });

    testWidgets('a page that is not a recipe says so', (tester) async {
      pages.result = const PageResult.ok('<html><body>About us</body></html>');
      await pump(tester);
      await openImport(tester);
      await importAddress(tester, 'madeup.example.com/about');

      expect(find.textContaining("couldn't find a recipe on that page"), findsOneWidget);
      expect(find.byKey(const Key('recipe-import-manual')), findsOneWidget);
    });

    testWidgets('typing again clears the old message', (tester) async {
      await pump(tester);
      await openImport(tester);
      await importAddress(tester, 'not an address');
      expect(find.byKey(const Key('recipe-import-message')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('recipe-import-address')), 'example.com/r');
      await tester.pump();
      expect(find.byKey(const Key('recipe-import-message')), findsNothing);
    });

    testWidgets('while reading, it shows progress and does not start a second import', (tester) async {
      pages.result = PageResult.ok(_page());
      pages.delay = const Duration(seconds: 1);
      await pump(tester);
      await openImport(tester);
      await tester.enterText(find.byKey(const Key('recipe-import-address')), 'madeup.example.com/x');
      await tester.tap(find.byKey(const Key('recipe-import-go')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('recipe-import-busy')), findsOneWidget);
      expect(find.text('Reading the page…'), findsOneWidget);
      await tester.tap(find.byKey(const Key('recipe-import-go')), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(pages.calls, hasLength(1));
    });
  });

  testWidgets('the paste button fills the address from the clipboard', (tester) async {
    await pump(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (MethodCall call) async {
      if (call.method == 'Clipboard.getData') return <String, Object?>{'text': '  https://madeup.example.com/soup  '};
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await openImport(tester);

    await tester.tap(find.byKey(const Key('recipe-import-paste')));
    await tester.pumpAndSettle();

    expect(text(tester, 'recipe-import-address'), 'https://madeup.example.com/soup');
  });
}
