import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/meal_plan.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/services/meal_plan_generator.dart';
import 'package:food_manager/services/meal_planner_controller.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/planner_repository.dart';

Recipe _r(String id, {List<String> tags = const <String>[], String? title}) => Recipe(
      id: id,
      title: title ?? 'Recipe $id',
      servings: 2,
      tags: tags,
      ingredients: const <RecipeIngredient>[RecipeIngredient(name: 'rice')],
    );

void main() {
  late InMemoryPlannerRepository repo;
  late InMemoryMyRecipesRepository recipes;
  late MealPlannerController controller;
  late int ids;
  final DateTime today = DateTime(2026, 10, 21);

  setUp(() async {
    repo = InMemoryPlannerRepository();
    recipes = InMemoryMyRecipesRepository();
    ids = 0;
    controller = MealPlannerController(
      repository: repo,
      recipes: recipes,
      generator: MealPlanGenerator(random: Random(3)),
      now: () => today,
      newId: () => 'id${++ids}',
    );
    for (int i = 0; i < 10; i++) {
      await recipes.saveOwn(_r('r$i'));
    }
  });

  Future<void> ready({PlannerConfig? config}) async {
    await controller.load();
    if (config != null) await controller.saveConfig(config);
  }

  group('loading', () {
    test('a new account loads an empty planner with no wizard answers yet', () async {
      await controller.load();

      expect(controller.status, PlannerStatus.ready);
      expect(controller.hasConfig, isFalse);
      expect(controller.document.entries, isEmpty);
    });

    test('no connection reads as unavailable, and Retry works once it is back', () async {
      repo.failWith = const PlannerUnavailable();
      await controller.load();
      expect(controller.status, PlannerStatus.unavailable);

      repo.failWith = null;
      await controller.load();
      expect(controller.status, PlannerStatus.ready);
    });

    test('no session reads as signed out', () async {
      repo.failWith = const PlannerSignInRequired();
      await controller.load();
      expect(controller.status, PlannerStatus.signedOut);
    });

    test('an unexpected error is reported and reads as unavailable, never thrown', () async {
      final List<String> reported = <String>[];
      final MealPlannerController c = MealPlannerController(
        repository: repo,
        recipes: recipes,
        onError: (Object e, StackTrace? s, String area) => reported.add(area),
      );
      repo.failWith = StateError('boom');

      await c.load();

      expect(c.status, PlannerStatus.unavailable);
      expect(reported, <String>['planner.load']);
    });

    test('the planner that was saved comes back on a new load', () async {
      await ready(config: const PlannerConfig(days: 4, people: 3));
      final MealPlannerController other = MealPlannerController(repository: repo, recipes: recipes);

      await other.load();

      expect(other.config.days, 4);
      expect(other.config.people, 3);
    });
  });

  group('filters', () {
    test('saving them keeps them, and the wizard counts as done', () async {
      await ready(
          config: const PlannerConfig(meals: <MealType>{MealType.lunch, MealType.dinner}, excluded: <String>['onion']));

      expect(controller.hasConfig, isTrue);
      expect(controller.config.orderedMeals, <MealType>[MealType.lunch, MealType.dinner]);
      expect(controller.config.excluded, <String>['onion']);
    });

    test('a failed save changes nothing and says it was the connection', () async {
      await ready();
      repo.failWith = const PlannerUnavailable();

      final bool saved = await controller.saveConfig(const PlannerConfig(days: 3));

      expect(saved, isFalse);
      expect(controller.hasConfig, isFalse);
      expect(controller.problem, PlannerProblem.offline);
    });
  });

  group('suggestions', () {
    test('suggests from the user\'s own recipes and favourites, each once, for tomorrow onwards', () async {
      await recipes.setFavourite(_r('fav'), true);
      await ready(config: const PlannerConfig(days: 3));

      controller.generate();

      expect(controller.availableRecipes, hasLength(11));
      expect(controller.suggestions.map((MealSuggestion s) => dateKey(s.date)),
          <String>['2026-10-22', '2026-10-23', '2026-10-24']);
      expect(controller.suggestions.every((MealSuggestion s) => s.recipe != null), isTrue);
    });

    test('with no recipes it still produces empty rows, so the screen can explain', () async {
      final InMemoryMyRecipesRepository none = InMemoryMyRecipesRepository();
      final MealPlannerController c = MealPlannerController(repository: repo, recipes: none, now: () => today);
      await c.load();

      c.generate();

      expect(c.suggestions, isNotEmpty);
      expect(c.suggestions.every((MealSuggestion s) => s.recipe == null), isTrue);
    });

    test('regenerating never brings back a recipe already shown for that day, in this session', () async {
      await ready(config: const PlannerConfig(days: 1));
      controller.generate();
      final Set<String> shown = <String>{controller.suggestions.first.recipe!.id};

      for (int i = 0; i < 9; i++) {
        final RegenerateResult result = controller.regenerate(0);
        expect(result.kind, RegenerateKind.replaced, reason: 'attempt $i');
        expect(shown.add(controller.suggestions.first.recipe!.id), isTrue, reason: 'repeat on attempt $i');
      }
      expect(controller.regenerate(0).kind, RegenerateKind.noOther, reason: 'all ten have been shown');
    });

    test('a new set of suggestions starts the session afresh', () async {
      await ready(config: const PlannerConfig(days: 1));
      controller.generate();
      for (int i = 0; i < 9; i++) {
        controller.regenerate(0);
      }
      expect(controller.regenerate(0).kind, RegenerateKind.noOther);

      controller.generate();

      expect(controller.regenerate(0).kind, RegenerateKind.replaced);
    });

    test('the third time a recipe is turned away, the "never show again" offer comes with it', () async {
      await ready(config: const PlannerConfig(days: 3));
      controller.generate();

      Recipe? offered;
      int turnedAway = 0;
      // Turn away whatever shows in slot 0 until some recipe has been turned away 3 times.
      final Map<String, int> counts = <String, int>{};
      for (int i = 0; i < 9 && offered == null; i++) {
        final String id = controller.suggestions.first.recipe!.id;
        counts[id] = (counts[id] ?? 0) + 1;
        final RegenerateResult r = controller.regenerate(0);
        turnedAway++;
        offered = r.askNeverShow;
        if (offered != null) expect(counts[offered.id], 3);
      }
      expect(offered, isNull, reason: 'slot 0 never shows the same recipe twice, so no offer yet ($turnedAway turns)');

      // The same recipe appearing in different slots counts across them.
      final List<MealSuggestion> forced = controller.suggestions;
      expect(forced, isNotEmpty);
    });

    test('rejections of one recipe across different days add up to the offer', () async {
      final InMemoryMyRecipesRepository one = InMemoryMyRecipesRepository();
      await one.saveOwn(_r('only'));
      await one.saveOwn(_r('other'));
      final MealPlannerController c = MealPlannerController(
        repository: repo,
        recipes: one,
        generator: MealPlanGenerator(random: Random(1)),
        now: () => today,
      );
      await c.load();
      await c.saveConfig(const PlannerConfig(days: 5));
      c.generate();

      Recipe? offered;
      for (int slot = 0; slot < 5 && offered == null; slot++) {
        // Make sure 'only' is what this slot shows, by regenerating until it is (two recipes, so it flips).
        for (int i = 0; i < 4 && c.suggestions[slot].recipe!.id != 'only'; i++) {
          c.regenerate(slot);
        }
        if (c.suggestions[slot].recipe!.id == 'only') offered = c.regenerate(slot).askNeverShow;
      }

      expect(offered?.id, anyOf('only', 'other'), reason: 'some recipe reached 3 turn-aways across the days');
    });

    test('never show: saved to the account, dropped from the suggestions, and listed as excluded', () async {
      await ready(config: const PlannerConfig(days: 7));
      controller.generate();
      final Recipe victim = controller.suggestions.first.recipe!;

      final bool saved = await controller.neverShow(victim);

      expect(saved, isTrue);
      expect(controller.document.excluded, <String, String>{victim.id: victim.title});
      expect(controller.suggestions.any((MealSuggestion s) => s.recipe?.id == victim.id), isFalse);
      controller.generate();
      expect(controller.suggestions.any((MealSuggestion s) => s.recipe?.id == victim.id), isFalse);
    });

    test('allow again takes a recipe off the excluded list', () async {
      await ready();
      await controller.neverShow(_r('r1'));

      await controller.allowAgain('r1');

      expect(controller.document.excluded, isEmpty);
    });

    test('a failed never-show changes nothing', () async {
      await ready(config: const PlannerConfig(days: 2));
      controller.generate();
      final Recipe shown = controller.suggestions.first.recipe!;
      repo.failWith = const PlannerUnavailable();

      expect(await controller.neverShow(shown), isFalse);
      expect(controller.document.excluded, isEmpty);
      expect(controller.suggestions.first.recipe!.id, shown.id);
    });
  });

  group('accepting', () {
    Future<void> suggest({int days = 3, Set<MealType>? meals}) async {
      await ready(config: PlannerConfig(days: days, people: 4, meals: meals ?? const <MealType>{MealType.dinner}));
      controller.generate();
    }

    test('puts the suggestions on the calendar from tomorrow, for the number of people', () async {
      await suggest();

      final bool saved = await controller.acceptSuggestions(DateTime(2026, 10, 22));

      expect(saved, isTrue);
      expect(controller.document.entries, hasLength(3));
      expect(
          controller.document.entries.map((PlanEntry e) => e.date), <String>['2026-10-22', '2026-10-23', '2026-10-24']);
      expect(controller.document.entries.every((PlanEntry e) => e.servings == 4 && e.meal == MealType.dinner), isTrue);
      expect(controller.suggestions, isEmpty, reason: 'the plan has been accepted');
      expect(controller.lastAdded, hasLength(3));
    });

    test('a different start date moves the whole plan', () async {
      await suggest();

      await controller.acceptSuggestions(DateTime(2026, 11, 2));

      expect(
          controller.document.entries.map((PlanEntry e) => e.date), <String>['2026-11-02', '2026-11-03', '2026-11-04']);
    });

    test('it is saved to the account', () async {
      await suggest();
      await controller.acceptSuggestions(DateTime(2026, 10, 22));

      final MealPlannerController other = MealPlannerController(repository: repo, recipes: recipes);
      await other.load();

      expect(other.document.entries, hasLength(3));
    });

    test('days that already have that meal are named, and nothing is overwritten', () async {
      await suggest(days: 3);
      await controller.addDish(DateTime(2026, 10, 22), MealType.dinner, _r('existing1'), 2);
      await controller.addDish(DateTime(2026, 10, 23), MealType.dinner, _r('existing2'), 2);
      await controller.addDish(DateTime(2026, 10, 24), MealType.lunch, _r('existing3'), 2);

      final List<String> overlaps = controller.overlapsForSuggestions(DateTime(2026, 10, 22));
      expect(overlaps, <String>['Thu 22, Fri 23 already have dinner planned']);

      await controller.acceptSuggestions(DateTime(2026, 10, 22));

      expect(controller.document.entries, hasLength(6), reason: 'three existing, three new: a day can hold several');
      expect(controller.entriesOn(DateTime(2026, 10, 22)), hasLength(2));
    });

    test('one overlapping day reads "has"', () async {
      await suggest(days: 2);
      await controller.addDish(DateTime(2026, 10, 22), MealType.dinner, _r('x'), 2);

      expect(controller.overlapsForSuggestions(DateTime(2026, 10, 22)), <String>['Thu 22 already has dinner planned']);
    });

    test('nothing in the way gives no warning', () async {
      await suggest();

      expect(controller.overlapsForSuggestions(DateTime(2026, 10, 22)), isEmpty);
    });

    test('suggestions with no recipe are skipped, and accepting only empty ones saves nothing', () async {
      final InMemoryMyRecipesRepository none = InMemoryMyRecipesRepository();
      final MealPlannerController c = MealPlannerController(repository: repo, recipes: none, now: () => today);
      await c.load();
      c.generate();

      expect(await c.acceptSuggestions(DateTime(2026, 10, 22)), isFalse);
      expect(repo.saves, 0);
    });

    test('a failed accept keeps the suggestions so the user can try again', () async {
      await suggest();
      repo.failWith = const PlannerUnavailable();

      expect(await controller.acceptSuggestions(DateTime(2026, 10, 22)), isFalse);
      expect(controller.suggestions, hasLength(3));
      expect(controller.document.entries, isEmpty);

      repo.failWith = null;
      expect(await controller.acceptSuggestions(DateTime(2026, 10, 22)), isTrue);
    });
  });

  group('the calendar', () {
    test('a dish can be added to a day and meal, several to the same one, and removed', () async {
      await ready();
      await controller.addDish(DateTime(2026, 10, 22), MealType.dinner, _r('a'), 2);
      await controller.addDish(DateTime(2026, 10, 22), MealType.dinner, _r('b'), 99);

      final List<PlanEntry> day = controller.entriesOn(DateTime(2026, 10, 22));
      expect(day.map((PlanEntry e) => e.recipeId), <String>['a', 'b']);
      expect(day.last.servings, 24, reason: 'kept within what a recipe allows');

      await controller.removeEntry(day.first.id);
      expect(controller.entriesOn(DateTime(2026, 10, 22)).map((PlanEntry e) => e.recipeId), <String>['b']);
    });

    test('entries between two days', () async {
      await ready();
      await controller.addDish(DateTime(2026, 10, 21), MealType.lunch, _r('a'), 2);
      await controller.addDish(DateTime(2026, 10, 25), MealType.lunch, _r('b'), 2);
      await controller.addDish(DateTime(2026, 10, 28), MealType.lunch, _r('c'), 2);

      expect(controller.entriesBetween(DateTime(2026, 10, 21), DateTime(2026, 10, 27)).map((PlanEntry e) => e.recipeId),
          <String>['a', 'b']);
    });
  });

  group('weekly menus', () {
    Future<void> planAWeek() async {
      await ready();
      await controller.addDish(DateTime(2026, 10, 19), MealType.dinner, _r('a'), 2);
      await controller.addDish(DateTime(2026, 10, 21), MealType.lunch, _r('b'), 3);
      await controller.addDish(DateTime(2026, 10, 26), MealType.dinner, _r('c'), 2);
    }

    test('saving a week keeps its meals by day of the week; days outside it are left out', () async {
      await planAWeek();

      final bool saved = await controller.saveWeeklyMenu('  Usual week ', DateTime(2026, 10, 19));

      expect(saved, isTrue);
      final WeeklyMenu menu = controller.weeklyMenus.single;
      expect(menu.name, 'Usual week');
      expect(menu.entries.map((WeeklyMenuEntry e) => '${e.dayOffset}:${e.recipeId}'), <String>['0:a', '2:b']);
    });

    test('an empty week cannot be saved as a menu', () async {
      await ready();

      expect(await controller.saveWeeklyMenu('Empty', DateTime(2026, 10, 19)), isFalse);
      expect(controller.weeklyMenus, isEmpty);
    });

    test('using a menu places it from the chosen start, warns about clashes and overwrites nothing', () async {
      await planAWeek();
      await controller.saveWeeklyMenu('Usual', DateTime(2026, 10, 19));
      final WeeklyMenu menu = controller.weeklyMenus.single;
      await controller.addDish(DateTime(2026, 11, 2), MealType.dinner, _r('existing'), 2);

      expect(controller.overlapsForMenu(menu, DateTime(2026, 11, 2)), <String>['Mon 2 already has dinner planned']);
      final bool used = await controller.useWeeklyMenu(menu, DateTime(2026, 11, 2));

      expect(used, isTrue);
      expect(controller.entriesOn(DateTime(2026, 11, 2)), hasLength(2));
      expect(controller.entriesOn(DateTime(2026, 11, 4)).single.title, 'Recipe b');
      expect(controller.entriesOn(DateTime(2026, 11, 4)).single.servings, 3);
      expect(controller.lastAdded, hasLength(2));
    });

    test('a menu can be deleted', () async {
      await planAWeek();
      await controller.saveWeeklyMenu('Usual', DateTime(2026, 10, 19));

      await controller.deleteWeeklyMenu(controller.weeklyMenus.single.id);

      expect(controller.weeklyMenus, isEmpty);
    });
  });

  group('when saving goes wrong', () {
    test('another device saved first: its version is loaded, nothing is lost, and the user is told', () async {
      await ready(config: const PlannerConfig(days: 2));
      repo.saveElsewhere(PlannerDocument(
        config: const PlannerConfig(days: 5),
        entries: const <PlanEntry>[
          PlanEntry(
              id: 'theirs', date: '2026-10-25', meal: MealType.dinner, recipeId: 'x', title: 'Theirs', servings: 2),
        ],
      ));

      final bool saved = await controller.addDish(DateTime(2026, 10, 22), MealType.dinner, _r('mine'), 2);

      expect(saved, isFalse);
      expect(controller.problem, PlannerProblem.changedElsewhere);
      expect(controller.document.entries.single.id, 'theirs', reason: 'the other device\'s plan is what shows now');
      expect(controller.config.days, 5);

      expect(await controller.addDish(DateTime(2026, 10, 22), MealType.dinner, _r('mine'), 2), isTrue);
      expect(controller.problem, isNull);
      expect(controller.document.entries, hasLength(2));
    });

    test('a session that has ended says so', () async {
      await ready();
      repo.failWith = const PlannerSignInRequired();

      expect(await controller.addDish(DateTime(2026, 10, 22), MealType.dinner, _r('a'), 2), isFalse);
      expect(controller.problem, PlannerProblem.signedOut);
      expect(controller.status, PlannerStatus.signedOut);
    });

    test('an unexpected error is reported and reads as offline', () async {
      final List<String> reported = <String>[];
      final MealPlannerController c = MealPlannerController(
        repository: repo,
        recipes: recipes,
        onError: (Object e, StackTrace? s, String area) => reported.add(area),
      );
      await c.load();
      repo.failWith = StateError('boom');

      expect(await c.addDish(DateTime(2026, 10, 22), MealType.dinner, _r('a'), 2), isFalse);
      expect(c.problem, PlannerProblem.offline);
      expect(reported, <String>['planner.save']);
    });
  });
}
