import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/meal_plan.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/pages/meal_planner_page.dart';
import 'package:food_manager/pages/paywall_page.dart';
import 'package:food_manager/pages/recipe_account_gate.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/meal_plan_generator.dart';
import 'package:food_manager/services/meal_planner_controller.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/planner_repository.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The Meal Planner (#75): wizard, suggestions, the calendar, weekly menus.

Recipe _r(String id,
        {List<String> tags = const <String>[], String? title, List<String> ingredients = const <String>['rice']}) =>
    Recipe(
      id: id,
      title: title ?? 'Dish $id',
      servings: 2,
      tags: tags,
      ingredients: <RecipeIngredient>[for (final String i in ingredients) RecipeIngredient(name: i)],
    );

final DateTime _today = DateTime(2026, 10, 21);

void main() {
  late InMemoryPlannerRepository repo;
  late InMemoryMyRecipesRepository myRecipes;
  late MealPlannerController controller;
  late List<String> opened;
  late List<List<PlanEntry>> sentToList;
  late bool signedIn;
  late int signInCalls;
  late int ids;

  setUp(() {
    repo = InMemoryPlannerRepository();
    myRecipes = InMemoryMyRecipesRepository();
    opened = <String>[];
    sentToList = <List<PlanEntry>>[];
    signedIn = true;
    signInCalls = 0;
    ids = 0;
    controller = MealPlannerController(
      repository: repo,
      recipes: myRecipes,
      generator: MealPlanGenerator(random: Random(5)),
      now: () => _today,
      newId: () => 'id${++ids}',
    );
  });

  Future<void> addRecipes(int n) async {
    for (int i = 0; i < n; i++) {
      await myRecipes.saveOwn(_r('r$i'));
    }
  }

  Future<void> pump(
    WidgetTester tester, {
    bool premium = true,
    bool withController = true,
    bool withList = false,
    int cookFor = 2,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      if (premium) 'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
    });
    final EntitlementService entitlement =
        EntitlementService(provider: StubPurchaseProvider(), settings: SettingsService());
    await entitlement.hydrate();
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MealPlannerPage(
        entitlement: entitlement,
        controller: withController ? controller : null,
        myRecipes: withController ? myRecipes : null,
        openRecipe: (BuildContext context, Recipe r) => opened.add(r.id),
        loadingDelay: Duration.zero,
        today: _today,
        defaultPeople: () async => cookFor,
        gate: RecipeAccountGate(
          isSignedIn: () => signedIn,
          signIn: (BuildContext context) async {
            signInCalls++;
            signedIn = true;
            repo.failWith = null;
            return true;
          },
        ),
        onAddToList: withList
            ? (BuildContext context, List<PlanEntry> entries) async {
                sentToList.add(entries);
              }
            : null,
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Finishes the wizard with its defaults (dinner, 7 days, 2 people), which also suggests.
  Future<void> finishWizard(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('planner-wizard-save')));
    await tester.tap(find.byKey(const Key('planner-wizard-save')));
    await tester.pumpAndSettle();
  }

  Future<void> configure({PlannerConfig config = const PlannerConfig(days: 3)}) async {
    await controller.load();
    await controller.saveConfig(config);
  }

  group('the gate', () {
    testWidgets('a free user keeps the upsell', (tester) async {
      await pump(tester, premium: false);

      expect(find.text('Go Premium'), findsOneWidget);
      expect(find.byKey(const Key('planner-tab-planner')), findsNothing);
      expect(repo.loads, 0, reason: 'a free user never touches the planner');

      await tester.tap(find.text('Go Premium'));
      // The paywall rotates for ever, so it never settles: let the route finish opening instead.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(PaywallPage), findsOneWidget);
    });

    testWidgets('a premium user sees the Planner and Plans tabs', (tester) async {
      await pump(tester);

      expect(find.byKey(const Key('planner-tab-planner')), findsOneWidget);
      expect(find.byKey(const Key('planner-tab-plans')), findsOneWidget);
      expect(find.text('Go Premium'), findsNothing);
    });
  });

  group('loading', () {
    testWidgets('no connection: a plain message with Retry, which then works', (tester) async {
      repo.failWith = const PlannerUnavailable();
      await pump(tester);

      expect(find.byKey(const Key('planner-unavailable')), findsOneWidget);
      expect(find.textContaining('Your shopping lists are not affected'), findsOneWidget);

      repo.failWith = null;
      await tester.tap(find.byKey(const Key('planner-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('planner-unavailable')), findsNothing);
      expect(find.byKey(const Key('planner-wizard')), findsOneWidget);
    });

    testWidgets('signed out: asks to sign in, and loads once they have', (tester) async {
      signedIn = false;
      repo.failWith = const PlannerSignInRequired();
      await pump(tester);

      expect(find.byKey(const Key('planner-signed-out')), findsOneWidget);

      await tester.tap(find.byKey(const Key('planner-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipes-sign-in-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('recipes-sign-in-confirm')));
      await tester.pumpAndSettle();

      expect(signInCalls, 1);
      expect(find.byKey(const Key('planner-wizard')), findsOneWidget);
    });
  });

  group('the wizard', () {
    testWidgets('a new user lands on Planner with the questions', (tester) async {
      await pump(tester);

      expect(find.byKey(const Key('planner-wizard')), findsOneWidget);
      expect(find.text('Which meals?'), findsOneWidget);
    });

    testWidgets('how many people starts at the usual number the user cooks for', (tester) async {
      await pump(tester, cookFor: 5);

      expect(tester.widget<Text>(find.byKey(const Key('planner-people-value'))).data, '5');
    });

    testWidgets('at least one meal always stays chosen', (tester) async {
      await pump(tester);

      await tester.tap(find.byKey(const Key('planner-meal-dinner'))); // the only one: stays on
      await tester.pump();
      expect(tester.widget<FilterChip>(find.byKey(const Key('planner-meal-dinner'))).selected, isTrue);

      await tester.tap(find.byKey(const Key('planner-meal-lunch')));
      await tester.tap(find.byKey(const Key('planner-meal-dinner')));
      await tester.pump();
      expect(tester.widget<FilterChip>(find.byKey(const Key('planner-meal-dinner'))).selected, isFalse);
      expect(tester.widget<FilterChip>(find.byKey(const Key('planner-meal-lunch'))).selected, isTrue);
    });

    testWidgets('the answers are saved to the account, and suggestions start', (tester) async {
      await addRecipes(8);
      await pump(tester);

      await tester.tap(find.byKey(const Key('planner-meal-lunch')));
      for (final String key in <String>['planner-days-minus', 'planner-days-minus', 'planner-people-plus']) {
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.tap(find.byKey(Key(key))); // days 7 -> 5, people 2 -> 3
        await tester.pump();
      }
      await tester.ensureVisible(find.byKey(const Key('planner-intolerance-vegan')));
      await tester.tap(find.byKey(const Key('planner-intolerance-vegan')));
      await tester.ensureVisible(find.byKey(const Key('planner-style-quick')));
      await tester.tap(find.byKey(const Key('planner-style-quick')));
      await tester.ensureVisible(find.byKey(const Key('planner-excluded-field')));
      await tester.enterText(find.byKey(const Key('planner-excluded-field')), 'Mushrooms');
      await tester.tap(find.byKey(const Key('planner-excluded-add')));
      await tester.pump();
      expect(find.byKey(const Key('planner-excluded-Mushrooms')), findsOneWidget);
      await finishWizard(tester);

      final PlannerConfig saved = controller.config;
      expect(saved.orderedMeals, <MealType>[MealType.lunch, MealType.dinner]);
      expect(saved.days, 5);
      expect(saved.people, 3);
      expect(saved.intolerances, <String>{'vegan'});
      expect(saved.style, 'quick');
      expect(saved.excluded, <String>['Mushrooms']);
      expect(repo.saves, 1);
      // Nothing is tagged vegan and quick, so the suggestions are empty rows that say so.
      expect(find.byKey(const Key('planner-row-0')), findsOneWidget);
      expect(find.textContaining('fits your filters'), findsWidgets);
    });

    testWidgets('a typed excluded food is kept even if + was not tapped before saving', (tester) async {
      await addRecipes(3);
      await pump(tester);

      await tester.enterText(find.byKey(const Key('planner-excluded-field')), 'olives');
      await finishWizard(tester);

      expect(controller.config.excluded, <String>['olives']);
    });

    testWidgets('a failed save keeps the user on the questions and says why', (tester) async {
      await pump(tester);
      repo.failWith = const PlannerUnavailable();

      await finishWizard(tester);

      expect(find.byKey(const Key('planner-wizard')), findsOneWidget);
      expect(find.textContaining("Couldn't save your planner"), findsOneWidget);
      expect(controller.hasConfig, isFalse);
    });

    testWidgets('kinds of meal come from the tags on the user\'s own recipes', (tester) async {
      await myRecipes.saveOwn(_r('a', tags: <String>['High Protein', 'dinner']));
      await myRecipes.saveOwn(_r('b', tags: <String>['high protein', 'comfort']));
      await pump(tester);

      expect(find.byKey(const Key('planner-style-tag-high protein')), findsOneWidget);
      expect(find.byKey(const Key('planner-style-tag-comfort')), findsOneWidget);
      expect(find.byKey(const Key('planner-style-tag-dinner')), findsNothing,
          reason: 'meal tags are used by the planner itself');
    });
  });

  group('suggestions', () {
    testWidgets('with no recipes it explains, and offers no Suggest button', (tester) async {
      await configure();
      await pump(tester);
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('planner-no-recipes')), findsOneWidget);
      expect(find.byKey(const Key('planner-suggest')), findsNothing);
    });

    testWidgets('the filters show as chips, and Suggest meals gives one row per day', (tester) async {
      await addRecipes(8);
      await configure(config: const PlannerConfig(days: 3, people: 4, excluded: <String>['onion']));
      await pump(tester);
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();

      expect(
          find.descendant(of: find.byKey(const Key('planner-filters')), matching: find.text('Dinner')), findsOneWidget);
      expect(find.text('3 days'), findsOneWidget);
      expect(find.text('4 people'), findsOneWidget);
      expect(find.text('No onion'), findsOneWidget);

      await tester.tap(find.byKey(const Key('planner-suggest')));
      await tester.pumpAndSettle();

      for (int i = 0; i < 3; i++) {
        expect(find.byKey(Key('planner-row-$i')), findsOneWidget);
      }
      expect(find.byKey(const Key('planner-row-3')), findsNothing);
      expect(find.text('Thu 22 · Dinner'), findsOneWidget);
      expect(find.byKey(const Key('planner-accept')), findsOneWidget);
    });

    testWidgets('a fun loading screen shows while the meals are picked', (tester) async {
      await addRecipes(8);
      await configure();
      SharedPreferences.setMockInitialValues(<String, Object>{
        'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
      });
      final EntitlementService entitlement =
          EntitlementService(provider: StubPurchaseProvider(), settings: SettingsService());
      await entitlement.hydrate();
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: MealPlannerPage(
          entitlement: entitlement,
          controller: controller,
          myRecipes: myRecipes,
          openRecipe: (BuildContext c, Recipe r) {},
          loadingDelay: const Duration(seconds: 2),
          today: _today,
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('planner-suggest')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('planner-loading')), findsOneWidget);
      Set<String> lines() => <String>{
            for (final Text t in tester.widgetList<Text>(
              find.descendant(of: find.byKey(const Key('planner-loading')), matching: find.byType(Text)),
            ))
              t.data!,
          };
      final Set<String> first = lines();
      expect(first, isNotEmpty);

      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(const Duration(milliseconds: 400));
      expect(lines().difference(first), isNotEmpty, reason: 'the line changes');

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('planner-loading')), findsNothing);
      expect(find.byKey(const Key('planner-row-0')), findsOneWidget);
    });

    testWidgets('a meal nothing fits says so on its row', (tester) async {
      await addRecipes(5);
      await configure(config: const PlannerConfig(days: 2, meals: <MealType>{MealType.breakfast}));
      await pump(tester);
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-suggest')));
      await tester.pumpAndSettle();

      expect(find.text('No breakfast recipe fits your filters'), findsNWidgets(2));
      expect(tester.widget<FilledButton>(find.byKey(const Key('planner-accept'))).onPressed, isNull);
    });

    testWidgets('Try another changes that row and never brings back one already shown for that day', (tester) async {
      await addRecipes(6);
      await configure(config: const PlannerConfig(days: 1));
      await pump(tester);
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-suggest')));
      await tester.pumpAndSettle();

      final Set<String> seen = <String>{controller.suggestions.first.recipe!.id};
      for (int i = 0; i < 5; i++) {
        await tester.tap(find.byKey(const Key('planner-regen-0')));
        await tester.pumpAndSettle();
        expect(seen.add(controller.suggestions.first.recipe!.id), isTrue, reason: 'repeat on try $i');
      }
      await tester.tap(find.byKey(const Key('planner-regen-0')));
      await tester.pumpAndSettle();
      expect(find.textContaining("That's every recipe that fits"), findsOneWidget);
    });

    testWidgets('turning a recipe away three times offers never to show it again', (tester) async {
      await addRecipes(2);
      await configure(config: const PlannerConfig(days: 1));
      await pump(tester);
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-suggest')));
      await tester.pumpAndSettle();

      for (int i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('planner-regen-0')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('planner-never-dialog')), findsNothing, reason: 'not yet, turn $i');
      }
      await tester.tap(find.byKey(const Key('planner-regen-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('planner-never-dialog')), findsOneWidget);
      expect(find.textContaining('turned down'), findsOneWidget);

      await tester.tap(find.byKey(const Key('planner-never-confirm')));
      await tester.pumpAndSettle();

      expect(controller.document.excluded, hasLength(1));
      expect(repo.saves, greaterThanOrEqualTo(2));
    });

    testWidgets('"Keep it" leaves the recipe available', (tester) async {
      await addRecipes(2);
      await configure(config: const PlannerConfig(days: 1));
      await pump(tester);
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-suggest')));
      await tester.pumpAndSettle();
      for (int i = 0; i < 4; i++) {
        await tester.tap(find.byKey(const Key('planner-regen-0')));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Keep it'));
      await tester.pumpAndSettle();

      expect(controller.document.excluded, isEmpty);
    });

    testWidgets('the heart on a row favourites that recipe', (tester) async {
      await addRecipes(4);
      await configure(config: const PlannerConfig(days: 1));
      await pump(tester);
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-suggest')));
      await tester.pumpAndSettle();
      final String id = controller.suggestions.first.recipe!.id;

      await tester.tap(find.byKey(Key('recipe-favourite-$id')));
      await tester.pumpAndSettle();

      expect(myRecipes.isFavourite(id), isTrue);
    });

    testWidgets('tapping a row opens that recipe', (tester) async {
      await addRecipes(4);
      await configure(config: const PlannerConfig(days: 1));
      await pump(tester);
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-suggest')));
      await tester.pumpAndSettle();

      await tester.tap(find.text(controller.suggestions.first.recipe!.title));
      await tester.pumpAndSettle();

      expect(opened, <String>[controller.suggestions.first.recipe!.id]);
    });
  });

  group('excluded recipes', () {
    Future<void> openExcluded(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-menu-excluded')));
      await tester.pumpAndSettle();
    }

    testWidgets('lists them, searches them, and allows one again', (tester) async {
      await addRecipes(2);
      await configure();
      await controller.neverShow(_r('x1', title: 'Liver and onions'));
      await controller.neverShow(_r('x2', title: 'Tripe stew'));
      await pump(tester);
      await openExcluded(tester);

      expect(find.byKey(const Key('planner-excluded-row-x1')), findsOneWidget);
      expect(find.byKey(const Key('planner-excluded-row-x2')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('planner-excluded-search')), 'tripe');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('planner-excluded-row-x1')), findsNothing);
      expect(find.byKey(const Key('planner-excluded-row-x2')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('planner-excluded-search')), 'zzz');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('planner-excluded-note-none')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('planner-excluded-search')), '');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-allow-x1')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('planner-excluded-row-x1')), findsNothing);
      expect(controller.document.excluded.keys, <String>['x2']);
    });

    testWidgets('an empty list says what it is for', (tester) async {
      await addRecipes(2);
      await configure();
      await pump(tester);
      await openExcluded(tester);

      expect(find.byKey(const Key('planner-excluded-note-key')), findsOneWidget);
    });
  });

  group('editing the filters', () {
    testWidgets('the menu opens the questions with the saved answers, and saving updates the chips', (tester) async {
      await addRecipes(4);
      await configure(config: const PlannerConfig(days: 3, people: 5));
      await pump(tester);
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-menu-filters')));
      await tester.pumpAndSettle();

      expect(find.text('Planner filters'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('planner-days-value'))).data, '3');
      expect(tester.widget<Text>(find.byKey(const Key('planner-people-value'))).data, '5');

      await tester.tap(find.byKey(const Key('planner-days-plus')));
      await tester.ensureVisible(find.byKey(const Key('planner-wizard-save')));
      await tester.tap(find.byKey(const Key('planner-wizard-save')));
      await tester.pumpAndSettle();

      expect(find.text('4 days'), findsOneWidget);
      expect(controller.config.days, 4);
    });
  });

  group('accepting a plan', () {
    Future<void> suggest(WidgetTester tester,
        {PlannerConfig config = const PlannerConfig(days: 3), bool withList = false}) async {
      await addRecipes(8);
      await configure(config: config);
      await pump(tester, withList: withList);
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner-suggest')));
      await tester.pumpAndSettle();
    }

    Future<void> confirmDate(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('planner-accept')));
      await tester.pumpAndSettle();
      expect(find.text('Start the plan on'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    testWidgets('asks for a start date (tomorrow), then shows the plan on the calendar', (tester) async {
      await suggest(tester);

      await confirmDate(tester);

      expect(controller.document.entries, hasLength(3));
      expect(controller.document.entries.first.date, '2026-10-22');
      expect(find.byKey(const Key('plans-tab')), findsOneWidget);
      expect(find.text('Thursday, Oct 22'), findsOneWidget);
      expect(find.byKey(Key('plans-entry-${controller.document.entries.first.id}')), findsOneWidget);
      expect(repo.saves, greaterThanOrEqualTo(2), reason: 'the filters, then the plan');
    });

    testWidgets('days that already have that meal are named; Stop adds nothing', (tester) async {
      await suggest(tester);
      await controller.addDish(DateTime(2026, 10, 22), MealType.dinner, _r('old'), 2);
      await controller.addDish(DateTime(2026, 10, 23), MealType.dinner, _r('old2'), 2);
      final int before = controller.document.entries.length;

      await tester.tap(find.byKey(const Key('planner-accept')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('planner-overlap-dialog')), findsOneWidget);
      expect(find.text('Thu 22, Fri 23 already have dinner planned\n\nYour new meals will be added alongside them.'),
          findsOneWidget);

      await tester.tap(find.byKey(const Key('planner-overlap-stop')));
      await tester.pumpAndSettle();
      expect(controller.document.entries, hasLength(before));
      expect(find.byKey(const Key('planner-accept')), findsOneWidget, reason: 'still on the suggestions');
    });

    testWidgets('Okay adds them alongside what is there', (tester) async {
      await suggest(tester);
      await controller.addDish(DateTime(2026, 10, 22), MealType.dinner, _r('old'), 2);

      await confirmDate(tester);
      await tester.tap(find.byKey(const Key('planner-overlap-okay')));
      await tester.pumpAndSettle();

      expect(controller.document.entries, hasLength(4));
      expect(controller.entriesOn(DateTime(2026, 10, 22)), hasLength(2));
    });

    testWidgets('a failed accept says why and keeps the suggestions', (tester) async {
      await suggest(tester);
      repo.failWith = const PlannerUnavailable();

      await confirmDate(tester);

      expect(find.textContaining("Couldn't save your planner"), findsOneWidget);
      expect(find.byKey(const Key('planner-accept')), findsOneWidget);
      expect(controller.document.entries, isEmpty);
    });

    testWidgets('offers to add the ingredients to a list; Yes sends the new meals, No sends nothing', (tester) async {
      await suggest(tester, withList: true);
      await confirmDate(tester);

      expect(find.byKey(const Key('planner-list-offer')), findsOneWidget);
      await tester.tap(find.byKey(const Key('planner-list-no')));
      await tester.pumpAndSettle();
      expect(sentToList, isEmpty);
    });

    testWidgets('Yes sends the meals that were just added', (tester) async {
      await suggest(tester, withList: true);
      await confirmDate(tester);

      await tester.tap(find.byKey(const Key('planner-list-yes')));
      await tester.pumpAndSettle();

      expect(sentToList.single, hasLength(3));
      expect(sentToList.single.map((PlanEntry e) => e.id), controller.document.entries.map((PlanEntry e) => e.id));
    });

    testWidgets('without a list hook there is no offer', (tester) async {
      await suggest(tester);
      await confirmDate(tester);

      expect(find.byKey(const Key('planner-list-offer')), findsNothing);
    });
  });

  group('the calendar', () {
    testWidgets('shows a week from today with an empty-week note, and moves by week', (tester) async {
      await configure();
      await pump(tester);

      expect(find.byKey(const Key('plans-tab')), findsOneWidget,
          reason: 'Plans is the default once the wizard is done');
      expect(find.text('21 Oct – 27 Oct'), findsOneWidget);
      expect(find.text('Wednesday, Oct 21'), findsOneWidget);
      expect(find.byKey(const Key('plans-empty')), findsOneWidget);

      await tester.tap(find.byKey(const Key('plans-next')));
      await tester.pumpAndSettle();
      expect(find.text('28 Oct – 3 Nov'), findsOneWidget);
      expect(find.text('Wednesday, Oct 28'), findsOneWidget);

      await tester.tap(find.byKey(const Key('plans-prev')));
      await tester.tap(find.byKey(const Key('plans-prev')));
      await tester.pumpAndSettle();
      expect(find.text('14 Oct – 20 Oct'), findsOneWidget);
    });

    testWidgets('tapping the range opens a date picker to start the week anywhere', (tester) async {
      await configure();
      await pump(tester);

      await tester.tap(find.byKey(const Key('plans-range')));
      await tester.pumpAndSettle();
      expect(find.text('Show the week starting'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(DatePickerDialog), matching: find.text('25')));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.text('25 Oct – 31 Oct'), findsOneWidget);
    });

    testWidgets('choosing a day shows that day, and planned days are marked', (tester) async {
      await configure();
      await controller.addDish(DateTime(2026, 10, 23), MealType.dinner, _r('a', title: 'Friday stew'), 2);
      await pump(tester);

      await tester.tap(find.byKey(const Key('plans-day-2')));
      await tester.pumpAndSettle();

      expect(find.text('Friday, Oct 23'), findsOneWidget);
      expect(find.text('Friday stew'), findsOneWidget);

      await tester.tap(find.byKey(const Key('plans-day-0')));
      await tester.pumpAndSettle();
      expect(find.text('Friday stew'), findsNothing, reason: 'it is planned for Friday only');
    });

    testWidgets('a planned dish shows its title and servings, and opens its recipe', (tester) async {
      await myRecipes.saveOwn(_r('a', title: 'Friday stew'));
      await configure();
      await controller.addDish(DateTime(2026, 10, 21), MealType.dinner, _r('a', title: 'Friday stew'), 4);
      await pump(tester);

      expect(find.text('Friday stew'), findsOneWidget);
      expect(find.text('Serves 4'), findsOneWidget);
      await tester.tap(find.text('Friday stew'));
      await tester.pumpAndSettle();
      expect(opened, <String>['a']);
    });

    testWidgets('a dish whose recipe has been removed still shows, and says so', (tester) async {
      await configure();
      await controller.addDish(DateTime(2026, 10, 21), MealType.dinner, _r('gone', title: 'Old favourite'), 2);
      await pump(tester);

      expect(find.text('Old favourite'), findsOneWidget);
      expect(find.text('No longer in your recipes'), findsOneWidget);
      await tester.tap(find.text('Old favourite'));
      await tester.pumpAndSettle();
      expect(find.textContaining('no longer in your recipes'), findsOneWidget);
      expect(opened, isEmpty);
    });

    testWidgets('Add dish picks one of the user\'s recipes for that meal, several can share a meal', (tester) async {
      await addRecipes(4);
      await configure();
      await pump(tester);

      for (final String id in <String>['r1', 'r2']) {
        await tester.tap(find.byKey(const Key('plans-add-lunch')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('plans-dish-$id')));
        await tester.pumpAndSettle();
      }

      final List<PlanEntry> day = controller.entriesOn(DateTime(2026, 10, 21));
      expect(day.map((PlanEntry e) => '${e.meal.name}:${e.recipeId}'), <String>['lunch:r1', 'lunch:r2']);
      expect(day.every((PlanEntry e) => e.servings == 2), isTrue);
    });

    testWidgets('the add-dish sheet has a servings stepper and a search', (tester) async {
      await addRecipes(4);
      await myRecipes.saveOwn(_r('soup', title: 'Pea soup'));
      await configure();
      await pump(tester);

      await tester.tap(find.byKey(const Key('plans-add-dinner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('plans-dish-more')));
      await tester.tap(find.byKey(const Key('plans-dish-more')));
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(const Key('plans-dish-servings'))).data, '4');

      await tester.enterText(find.byKey(const Key('plans-dish-search')), 'pea');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('plans-dish-soup')), findsOneWidget);
      expect(find.byKey(const Key('plans-dish-r1')), findsNothing);

      await tester.tap(find.byKey(const Key('plans-dish-soup')));
      await tester.pumpAndSettle();
      expect(controller.entriesOn(DateTime(2026, 10, 21)).single.servings, 4);
    });

    testWidgets('with no recipes the add-dish sheet says so', (tester) async {
      await configure();
      await pump(tester);

      await tester.tap(find.byKey(const Key('plans-add-dinner')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('plans-dish-none')), findsOneWidget);
    });

    testWidgets('a dish can be removed', (tester) async {
      await configure();
      await controller.addDish(DateTime(2026, 10, 21), MealType.dinner, _r('a', title: 'Stew'), 2);
      await pump(tester);

      await tester.tap(find.byKey(const Key('plans-remove-id1')));
      await tester.pumpAndSettle();

      expect(controller.document.entries, isEmpty);
      expect(find.text('Stew'), findsNothing);
    });

    testWidgets('a failed removal keeps the dish and says why', (tester) async {
      await configure();
      await controller.addDish(DateTime(2026, 10, 21), MealType.dinner, _r('a', title: 'Stew'), 2);
      await pump(tester);
      repo.failWith = const PlannerUnavailable();

      await tester.tap(find.byKey(const Key('plans-remove-id1')));
      await tester.pumpAndSettle();

      expect(find.text('Stew'), findsOneWidget);
      expect(find.textContaining("Couldn't save your planner"), findsOneWidget);
    });
  });

  group('weekly menus', () {
    Future<void> planWeek() async {
      await configure();
      await controller.addDish(DateTime(2026, 10, 21), MealType.dinner, _r('a', title: 'Stew'), 2);
      await controller.addDish(DateTime(2026, 10, 23), MealType.lunch, _r('b', title: 'Soup'), 2);
    }

    testWidgets('a planned week can be saved as a menu, and then used again from the Planner tab', (tester) async {
      await addRecipes(3);
      await planWeek();
      await pump(tester);

      await tester.tap(find.byKey(const Key('plans-save-menu')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const Key('plans-menu-name'))).controller!.text, 'Week of 21 Oct');
      await tester.enterText(find.byKey(const Key('plans-menu-name')), 'Usual week');
      await tester.tap(find.byKey(const Key('plans-menu-save')));
      await tester.pumpAndSettle();
      expect(controller.weeklyMenus.single.name, 'Usual week');

      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('planner-use-menu')), findsOneWidget);
      expect(find.text('New plan'), findsOneWidget);

      await tester.tap(find.byKey(const Key('planner-use-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Usual week'));
      await tester.pumpAndSettle();
      expect(find.text('Start the menu on'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      // Tomorrow is Thu 22: the menu's Wed dinner lands on Thu 22, its Fri lunch on Sat 24.
      expect(controller.entriesOn(DateTime(2026, 10, 22)).single.title, 'Stew');
      expect(controller.entriesOn(DateTime(2026, 10, 24)).single.title, 'Soup');
      expect(find.byKey(const Key('plans-tab')), findsOneWidget);
    });

    testWidgets('a menu can be deleted from the chooser', (tester) async {
      await addRecipes(3);
      await planWeek();
      await controller.saveWeeklyMenu('Usual week', DateTime(2026, 10, 21));
      await pump(tester);
      await tester.tap(find.byKey(const Key('planner-tab-planner')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('planner-use-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('planner-menu-delete-${controller.weeklyMenus.single.id}')));
      await tester.pumpAndSettle();

      expect(controller.weeklyMenus, isEmpty);
    });

    testWidgets('an empty week offers no save', (tester) async {
      await configure();
      await pump(tester);

      expect(find.byKey(const Key('plans-save-menu')), findsNothing);
    });
  });

  group('adding a week to a shopping list', () {
    testWidgets('the button hands over the week\'s meals, and only shows when it can', (tester) async {
      await addRecipes(3);
      await configure();
      await controller.addDish(DateTime(2026, 10, 21), MealType.dinner, _r('r1'), 2);
      await controller.addDish(DateTime(2026, 11, 20), MealType.dinner, _r('r2'), 2);
      await pump(tester, withList: true);

      await tester.ensureVisible(find.byKey(const Key('plans-add-to-list')));
      await tester.tap(find.byKey(const Key('plans-add-to-list')));
      await tester.pumpAndSettle();

      expect(sentToList.single.map((PlanEntry e) => e.recipeId), <String>['r1'], reason: 'only the week on screen');
    });

    testWidgets('no hook, no button', (tester) async {
      await configure();
      await controller.addDish(DateTime(2026, 10, 21), MealType.dinner, _r('r1'), 2);
      await pump(tester);

      expect(find.byKey(const Key('plans-add-to-list')), findsNothing);
    });
  });
}
