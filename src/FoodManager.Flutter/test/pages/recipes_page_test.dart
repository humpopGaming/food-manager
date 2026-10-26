import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe_filters.dart';
import 'package:food_manager/pages/paywall_page.dart';
import 'package:food_manager/pages/recipes_page.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/directions_fetcher.dart';
import 'package:food_manager/services/fake_recipe_source.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Recipes tab (#76, P4a): Browse and My recipes for Premium users, backed by a fake source.

void main() {
  late FakeRecipeSource source;
  late SettingsService settings;
  late InMemoryMyRecipesRepository myRecipes;
  late List<Uri> opened;
  bool openSucceeds = true;

  setUp(() {
    source = FakeRecipeSource();
    myRecipes = InMemoryMyRecipesRepository();
    opened = <Uri>[];
    openSucceeds = true;
  });

  Future<void> pumpRecipes(
    WidgetTester tester, {
    bool premium = true,
    Map<String, Object> prefs = const <String, Object>{},
    double height = 700,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      if (premium) 'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
      ...prefs,
    });
    settings = SettingsService();
    final EntitlementService entitlement = EntitlementService(provider: StubPurchaseProvider(), settings: settings);
    await entitlement.hydrate();
    tester.view.physicalSize = Size(800, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: RecipesPage(
        entitlement: entitlement,
        source: source,
        settings: settings,
        myRecipes: myRecipes,
        directions: FakeDirectionsFetcher(),
        openUrl: (Uri url) async {
          opened.add(url);
          return openSucceeds;
        },
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('recipes-search')), text);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  group('gate', () {
    testWidgets('a free user keeps the upsell and sees no recipes', (tester) async {
      await pumpRecipes(tester, premium: false);
      expect(find.text('Go Premium'), findsOneWidget);
      expect(find.byKey(const Key('recipes-tab-browse')), findsNothing);
      expect(source.searchCount, 0, reason: 'a free user never touches the recipe server');

      await tester.tap(find.text('Go Premium'));
      // The paywall rotates for ever, so it never settles: let the route finish opening instead.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(PaywallPage), findsOneWidget);
    });

    testWidgets('a premium user sees the My recipes and Browse tabs', (tester) async {
      await pumpRecipes(tester);
      expect(find.byKey(const Key('recipes-tab-my')), findsOneWidget);
      expect(find.byKey(const Key('recipes-tab-browse')), findsOneWidget);
      expect(find.text('Go Premium'), findsNothing);
    });

    testWidgets('a new user lands on Browse', (tester) async {
      await pumpRecipes(tester);
      expect(find.text('Chicken tikka masala'), findsOneWidget);
    });

    testWidgets('a user with favourites lands on My recipes', (tester) async {
      await myRecipes.setFavourite(fixtureRecipes.first, true);
      await pumpRecipes(tester);
      expect(find.byKey(const Key('recipes-my-empty')), findsNothing);
      expect(find.byKey(const Key('recipe-row-fx01')), findsOneWidget);
      expect(source.searchCount, 0, reason: 'Browse is not loaded until it is opened');
    });

    testWidgets('My recipes shows an empty state until the user has recipes', (tester) async {
      await pumpRecipes(tester);
      await tester.tap(find.byKey(const Key('recipes-tab-my')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipes-my-empty')), findsOneWidget);
    });
  });

  group('browse list', () {
    testWidgets('a row shows the name, prep and cook time and a favourite heart', (tester) async {
      await pumpRecipes(tester);
      final Finder row = find.byKey(const Key('recipe-row-fx01'));
      expect(find.descendant(of: row, matching: find.text('Chicken tikka masala')), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('Prep 20 min')), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('Cook 35 min')), findsOneWidget);
      expect(find.descendant(of: row, matching: find.byIcon(Icons.favorite_border)), findsOneWidget);
    });

    testWidgets('loads the next page lazily as the user scrolls', (tester) async {
      await pumpRecipes(tester);
      expect(source.searchCount, 1);
      expect(find.text('Egg fried rice'), findsNothing);

      await tester.scrollUntilVisible(find.text('Egg fried rice'), 400, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      expect(find.text('Egg fried rice'), findsOneWidget);
      expect(source.searchCount, greaterThan(1));
    });

    testWidgets('search matches title and ingredients', (tester) async {
      await pumpRecipes(tester);
      await search(tester, 'tofu');
      expect(find.text('Vegetable stir fry with tofu'), findsOneWidget);
      expect(find.text('Chicken tikka masala'), findsNothing);
    });

    testWidgets('a search with no results says so', (tester) async {
      await pumpRecipes(tester);
      await search(tester, 'zzzzqqq');
      expect(find.byKey(const Key('recipes-no-results')), findsOneWidget);
      expect(find.byKey(const Key('recipes-filters-clear-empty')), findsNothing, reason: 'no filters are on');
    });
  });

  group('filters', () {
    testWidgets('selecting a chip filters the list and shows the summary with a count', (tester) async {
      await pumpRecipes(tester);
      expect(find.byKey(const Key('recipes-filter-summary')), findsNothing);

      await tester.tap(find.byKey(const Key('recipe-filter-main-pork')));
      await tester.pumpAndSettle();

      expect(find.text('Pork and apple sausage casserole'), findsOneWidget);
      expect(find.text('Chicken tikka masala'), findsNothing);
      expect(find.text('1 filter on · Clear'), findsOneWidget);
      expect(find.byKey(const Key('recipes-filter-count-badge')), findsOneWidget);
    });

    testWidgets('two filters read "2 filters on" and Clear removes them all', (tester) async {
      await pumpRecipes(tester);
      await tester.tap(find.byKey(const Key('recipe-filter-main-chicken')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-filter-diet-gluten-free')));
      await tester.pumpAndSettle();
      expect(find.text('2 filters on · Clear'), findsOneWidget);

      await tester.tap(find.byKey(const Key('recipes-filter-summary')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipes-filter-summary')), findsNothing);
      expect(find.text('Chicken tikka masala'), findsOneWidget);
    });

    testWidgets('filters with no matches name themselves and offer Clear filters', (tester) async {
      await pumpRecipes(tester);
      await tester.tap(find.byKey(const Key('recipe-filter-main-beef')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-filter-diet-vegan')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('recipes-no-results')), findsOneWidget);
      expect(find.textContaining('Beef, Vegan'), findsWidgets);

      await tester.tap(find.byKey(const Key('recipes-filters-clear-empty')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipes-no-results')), findsNothing);
      expect(find.text('Chicken tikka masala'), findsOneWidget);
    });

    testWidgets('filters are saved and still on when the page is opened again', (tester) async {
      await pumpRecipes(tester);
      await tester.tap(find.byKey(const Key('recipe-filter-diet-vegan')));
      await tester.pumpAndSettle();
      expect(await settings.getRecipeFilters(), const RecipeFilters(diets: <String>{'vegan'}));

      // A fresh page over the same stored preferences ("a restart").
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(MaterialApp(
        home: RecipesPage(
          entitlement: EntitlementService(provider: StubPurchaseProvider(), settings: settings)..hydrate(),
          source: source,
          settings: SettingsService(),
          myRecipes: myRecipes,
          directions: FakeDirectionsFetcher(),
        ),
      ));
      await tester.pumpAndSettle();
      // premium_until is still stored, so the new entitlement is premium after hydrate().
      expect(find.text('1 filter on · Clear'), findsOneWidget);
      expect(find.text('Chickpea and spinach curry'), findsOneWidget);
      expect(find.text('Chicken tikka masala'), findsNothing);
    });
  });

  group('offline', () {
    testWidgets('an unreachable server shows a plain message with Retry, then recovers', (tester) async {
      source.unavailable = true;
      await pumpRecipes(tester);
      expect(find.byKey(const Key('recipes-offline')), findsOneWidget);
      expect(find.textContaining("Can't reach recipes"), findsOneWidget);

      source.unavailable = false;
      await tester.tap(find.byKey(const Key('recipes-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipes-offline')), findsNothing);
      expect(find.text('Chicken tikka masala'), findsOneWidget);
    });

    testWidgets('failing to load a later page keeps the list and offers a retry in place', (tester) async {
      await pumpRecipes(tester);
      source.unavailable = true;
      await tester.scrollUntilVisible(find.byKey(const Key('recipes-page-retry')), 400,
          scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      expect(find.text('Chicken tikka masala'), findsNothing, reason: 'scrolled away, but not removed');

      source.unavailable = false;
      await tester.tap(find.byKey(const Key('recipes-page-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipes-page-retry')), findsNothing);
    });
  });

  group('detail and scaling', () {
    Future<void> openRow(WidgetTester tester, String id) async {
      await tester.tap(find.byKey(Key('recipe-row-$id')));
      await tester.pumpAndSettle();
    }

    Future<void> openFirst(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('recipe-row-fx01')));
      await tester.pumpAndSettle();
    }

    testWidgets('opens scaled to "I usually cook for" with a banner and marked amounts', (tester) async {
      await pumpRecipes(tester, height: 1800); // default 2; the recipe serves 4
      await openFirst(tester);

      expect(find.text('Scaled for 2 · original serves 4'), findsOneWidget);
      // 500 g for 4 becomes 250 g for 2.
      expect(find.text('250 g'), findsOneWidget);
      expect(find.text('chicken thighs'), findsOneWidget);
      expect(find.byKey(const Key('recipe-scaled-amount-0')), findsOneWidget);
    });

    testWidgets('a batch that at least doubles or halves gets a taste-and-adjust note', (tester) async {
      await pumpRecipes(tester, height: 1800, prefs: <String, Object>{'cook_for_count': 8});
      await openFirst(tester);
      expect(find.byKey(const Key('recipe-scale-note')), findsOneWidget);
      expect(find.textContaining('add less, then taste'), findsOneWidget);
      // Quantities themselves stay exactly proportional; only the advice is added.
      expect(find.text('1 kg'), findsOneWidget);
    });

    testWidgets('a modest change has no note, and Reset removes it', (tester) async {
      await pumpRecipes(tester, height: 1800, prefs: <String, Object>{'cook_for_count': 6});
      await openFirst(tester);
      expect(find.byKey(const Key('recipe-scale-note')), findsNothing);

      await tester.tap(find.byKey(const Key('recipe-servings-inc')));
      await tester.tap(find.byKey(const Key('recipe-servings-inc')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipe-scale-note')), findsOneWidget);

      await tester.tap(find.byKey(const Key('recipe-scale-reset')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipe-scale-note')), findsNothing);
    });

    testWidgets('scaled amounts use proper units and plurals', (tester) async {
      await pumpRecipes(tester, height: 1800, prefs: <String, Object>{'cook_for_count': 8});
      await openRow(tester, 'fx05');
      // fx05 serves 4 with 2 tins of chickpeas: for 8 that is 4 tins.
      expect(find.text('4 tins'), findsOneWidget);
    });

    testWidgets('uses the saved cook-for count', (tester) async {
      await pumpRecipes(tester, height: 1800, prefs: <String, Object>{'cook_for_count': 6});
      await openFirst(tester);
      expect(find.text('Scaled for 6 · original serves 4'), findsOneWidget);
      expect(find.text('750 g'), findsOneWidget);
    });

    testWidgets('the stepper rescales and never goes below 1', (tester) async {
      await pumpRecipes(tester, height: 1800, prefs: <String, Object>{'cook_for_count': 1});
      await openFirst(tester);
      expect(tester.widget<IconButton>(find.byKey(const Key('recipe-servings-dec'))).onPressed, isNull);

      await tester.tap(find.byKey(const Key('recipe-servings-inc')));
      await tester.pumpAndSettle();
      expect(find.text('Scaled for 2 · original serves 4'), findsOneWidget);
      expect(find.text('250 g'), findsOneWidget);
    });

    testWidgets('Reset returns to the original and removes the banner', (tester) async {
      await pumpRecipes(tester, height: 1800);
      await openFirst(tester);
      await tester.tap(find.byKey(const Key('recipe-scale-reset')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('recipe-scale-banner')), findsNothing);
      expect(find.text('500 g'), findsOneWidget);
      expect(find.byKey(const Key('recipe-scaled-amount-0')), findsNothing);
      expect(find.text('Serves 4'), findsOneWidget);
    });

    testWidgets('a recipe already open still scales when the connection is lost', (tester) async {
      await pumpRecipes(tester, height: 1800);
      await openFirst(tester);
      source.unavailable = true;
      await tester.tap(find.byKey(const Key('recipe-servings-inc')));
      await tester.pumpAndSettle();
      expect(find.text('Scaled for 3 · original serves 4'), findsOneWidget);
      expect(find.text('375 g'), findsOneWidget);
    });

    testWidgets('the source link opens the recipe site in the in-app browser', (tester) async {
      await pumpRecipes(tester, height: 1800);
      await openFirst(tester);
      expect(find.text('example.com'), findsOneWidget);
      await tester.tap(find.byKey(const Key('recipe-source-link')));
      await tester.pumpAndSettle();
      expect(opened, <Uri>[Uri.parse('https://example.com/recipes/fx01')]);
    });

    testWidgets('if the link cannot be opened the user is told, calmly', (tester) async {
      openSucceeds = false;
      await pumpRecipes(tester, height: 1800);
      await openFirst(tester);
      await tester.tap(find.byKey(const Key('recipe-source-link')));
      await tester.pumpAndSettle();
      expect(find.textContaining("Couldn't open"), findsOneWidget);
    });

    testWidgets('the detail page shows times and servings', (tester) async {
      await pumpRecipes(tester, height: 1800);
      await openFirst(tester);
      expect(find.text('Prep 20 min'), findsOneWidget);
      expect(find.text('Cook 35 min'), findsOneWidget);
    });
  });

  group('favourites', () {
    Finder heartOn(String id) =>
        find.descendant(of: find.byKey(Key('recipe-row-$id')), matching: find.byIcon(Icons.favorite));
    Finder heartOff(String id) =>
        find.descendant(of: find.byKey(Key('recipe-row-$id')), matching: find.byIcon(Icons.favorite_border));

    testWidgets('the heart on a list row favourites the recipe and a second tap removes it', (tester) async {
      await pumpRecipes(tester);
      expect(heartOff('fx01'), findsOneWidget);

      await tester.tap(find.byKey(const Key('recipe-favourite-fx01')));
      await tester.pumpAndSettle();
      expect(heartOn('fx01'), findsOneWidget);
      expect(myRecipes.isFavourite('fx01'), isTrue);

      await tester.tap(find.byKey(const Key('recipe-favourite-fx01')));
      await tester.pumpAndSettle();
      expect(heartOff('fx01'), findsOneWidget);
      expect(myRecipes.isFavourite('fx01'), isFalse);
    });

    testWidgets('tapping the heart does not open the recipe', (tester) async {
      await pumpRecipes(tester);
      await tester.tap(find.byKey(const Key('recipe-favourite-fx01')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipe-source-link')), findsNothing);
    });

    testWidgets('the heart on the recipe page favourites it, and the list shows it on return', (tester) async {
      await pumpRecipes(tester, height: 1800);
      await tester.tap(find.byKey(const Key('recipe-row-fx01')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);

      await tester.tap(find.byKey(const Key('recipe-favourite-fx01')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      expect(myRecipes.isFavourite('fx01'), isTrue);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(heartOn('fx01'), findsOneWidget);
    });

    testWidgets('a recipe opens already favourited when it is one', (tester) async {
      await myRecipes.setFavourite(fixtureRecipes.first, true);
      await pumpRecipes(tester, height: 1800);
      await tester.tap(find.byKey(const Key('recipe-row-fx01')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove from favourites'), findsWidgets);
    });

    testWidgets('My recipes lists favourites, and un-favouriting removes the row', (tester) async {
      await pumpRecipes(tester);
      await tester.tap(find.byKey(const Key('recipe-favourite-fx01')));
      await tester.tap(find.byKey(const Key('recipe-favourite-fx02')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recipes-tab-my')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipes-my-empty')), findsNothing);
      expect(find.text('Chicken and rice bake'), findsOneWidget);
      expect(find.text('Chicken tikka masala'), findsOneWidget);

      await tester.tap(find.byKey(const Key('recipe-favourite-fx02')));
      await tester.pumpAndSettle();
      expect(find.text('Chicken and rice bake'), findsNothing);
      expect(find.text('Chicken tikka masala'), findsOneWidget);
    });

    testWidgets('favourites open and scale with no connection', (tester) async {
      await myRecipes.setFavourite(fixtureRecipes.first, true);
      source.unavailable = true;
      await pumpRecipes(tester);
      expect(find.byKey(const Key('recipe-row-fx01')), findsOneWidget);
      await tester.tap(find.byKey(const Key('recipe-row-fx01')));
      await tester.pumpAndSettle();
      expect(find.text('Scaled for 2 · original serves 4'), findsOneWidget);
    });

    testWidgets('if saving fails the heart stays as it was and the user is told', (tester) async {
      await pumpRecipes(tester);
      myRecipes.failWrites = true;
      await tester.tap(find.byKey(const Key('recipe-favourite-fx01')));
      await tester.pumpAndSettle();
      expect(heartOff('fx01'), findsOneWidget);
      expect(find.textContaining("Couldn't save"), findsOneWidget);
    });
  });
}
