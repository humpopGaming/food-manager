import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/meal_plan.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/services/meal_plan_generator.dart';

Recipe _r(
  String id,
  String title, {
  List<String> tags = const <String>[],
  List<String> ingredients = const <String>['rice'],
  int? prep,
  int? cook,
}) =>
    Recipe(
      id: id,
      title: title,
      servings: 2,
      prepMinutes: prep,
      cookMinutes: cook,
      tags: tags,
      ingredients: <RecipeIngredient>[for (final String i in ingredients) RecipeIngredient(name: i)],
    );

final DateTime _start = DateTime(2026, 10, 22);
const Set<String> _none = <String>{};

void main() {
  late MealPlanGenerator generator;

  setUp(() => generator = MealPlanGenerator(random: Random(7)));

  List<MealSuggestion> plan(List<Recipe> recipes, PlannerConfig config,
          {Set<String> favourites = _none, Set<String> never = _none}) =>
      generator.generate(recipes: recipes, config: config, start: _start, favouriteIds: favourites, neverShow: never);

  group('which recipes fit', () {
    const PlannerConfig dinner = PlannerConfig();

    bool fits(Recipe r, MealType meal,
            [PlannerConfig config = dinner, Set<String> fav = _none, Set<String> never = _none]) =>
        MealPlanGenerator.eligible(r, meal, config, favouriteIds: fav, neverShow: never);

    test('a recipe with a meal tag fits only that meal', () {
      final Recipe r = _r('a', 'Porridge', tags: <String>['Breakfast']);

      expect(fits(r, MealType.breakfast), isTrue);
      expect(fits(r, MealType.lunch), isFalse);
      expect(fits(r, MealType.dinner), isFalse);
    });

    test('a recipe with no meal tag fits lunch and dinner but never breakfast', () {
      final Recipe r = _r('a', 'Lasagne');

      expect(fits(r, MealType.breakfast), isFalse);
      expect(fits(r, MealType.lunch), isTrue);
      expect(fits(r, MealType.dinner), isTrue);
    });

    test('a never-show recipe is never suggested', () {
      expect(fits(_r('a', 'X'), MealType.dinner, dinner, _none, <String>{'a'}), isFalse);
    });

    test('an intolerance only matches a recipe the user tagged, never a guess from the ingredients', () {
      const PlannerConfig vegan = PlannerConfig(intolerances: <String>{'vegan'});
      final Recipe tagged = _r('a', 'Dal', tags: <String>['Vegan']);
      final Recipe lookalike = _r('b', 'Rice and beans', ingredients: <String>['rice', 'beans']);

      expect(fits(tagged, MealType.dinner, vegan), isTrue);
      expect(fits(lookalike, MealType.dinner, vegan), isFalse);
    });

    test('every selected intolerance must be on the recipe', () {
      const PlannerConfig both = PlannerConfig(intolerances: <String>{'vegan', 'gluten-free'});

      expect(fits(_r('a', 'A', tags: <String>['vegan']), MealType.dinner, both), isFalse);
      expect(fits(_r('b', 'B', tags: <String>['vegan', 'gluten-free']), MealType.dinner, both), isTrue);
    });

    test('excluded foods match a whole word in the name or ingredients, with simple plurals', () {
      const PlannerConfig noOnions = PlannerConfig(excluded: <String>['onion', ' Mushroom ']);

      expect(fits(_r('a', 'Stew', ingredients: <String>['red onions']), MealType.dinner, noOnions), isFalse);
      expect(fits(_r('b', 'Mushroom risotto'), MealType.dinner, noOnions), isFalse);
      expect(fits(_r('c', 'Curry', ingredients: <String>['spring onion tops']), MealType.dinner, noOnions), isFalse);
      expect(fits(_r('d', 'Scones', ingredients: <String>['onionless flour']), MealType.dinner, noOnions), isTrue,
          reason: 'a different word is not a match');
      expect(fits(_r('e', 'Soup', ingredients: <String>['carrots']), MealType.dinner, noOnions), isTrue);
    });

    test('a multi-word exclusion matches the phrase', () {
      const PlannerConfig c = PlannerConfig(excluded: <String>['goat cheese']);

      expect(fits(_r('a', 'Salad', ingredients: <String>['goat cheese']), MealType.dinner, c), isFalse);
      expect(fits(_r('b', 'Salad', ingredients: <String>['cheddar cheese', 'goat meat']), MealType.dinner, c), isTrue);
    });

    test('the styles: favourites, quick (30 minutes or less, and known), and a tag', () {
      final Recipe quick = _r('q', 'Quick', prep: 10, cook: 15);
      final Recipe slow = _r('s', 'Slow', prep: 20, cook: 60);
      final Recipe unknown = _r('u', 'Unknown');

      const PlannerConfig quickCfg = PlannerConfig(style: 'quick');
      expect(fits(quick, MealType.dinner, quickCfg), isTrue);
      expect(fits(slow, MealType.dinner, quickCfg), isFalse);
      expect(fits(unknown, MealType.dinner, quickCfg), isFalse);

      const PlannerConfig fav = PlannerConfig(style: 'favourites');
      expect(fits(quick, MealType.dinner, fav, <String>{'q'}), isTrue);
      expect(fits(slow, MealType.dinner, fav, <String>{'q'}), isFalse);

      const PlannerConfig tag = PlannerConfig(style: 'High Protein');
      expect(fits(_r('t', 'T', tags: <String>['high protein']), MealType.dinner, tag), isTrue);
      expect(fits(slow, MealType.dinner, tag), isFalse);
    });
  });

  group('generate', () {
    final List<Recipe> many = <Recipe>[for (int i = 0; i < 10; i++) _r('r$i', 'Recipe $i')];

    test('one suggestion per meal per day, on the right dates, in day order', () {
      final List<MealSuggestion> p = plan(
        many,
        const PlannerConfig(days: 3, meals: <MealType>{MealType.dinner, MealType.lunch}),
      );

      expect(p, hasLength(6));
      expect(p.map((MealSuggestion s) => '${dateKey(s.date)} ${s.meal.name}'), <String>[
        '2026-10-22 lunch',
        '2026-10-22 dinner',
        '2026-10-23 lunch',
        '2026-10-23 dinner',
        '2026-10-24 lunch',
        '2026-10-24 dinner',
      ]);
      expect(p.every((MealSuggestion s) => s.recipe != null), isTrue);
    });

    test('dates roll over the end of a month', () {
      final List<MealSuggestion> p = generator.generate(
        recipes: many,
        config: const PlannerConfig(days: 3),
        start: DateTime(2026, 10, 30),
        favouriteIds: _none,
        neverShow: _none,
      );

      expect(p.map((MealSuggestion s) => dateKey(s.date)), <String>['2026-10-30', '2026-10-31', '2026-11-01']);
    });

    test('recipes are not repeated while there are enough that fit', () {
      final List<MealSuggestion> p = plan(many, const PlannerConfig(days: 7));

      final Set<String> ids = p.map((MealSuggestion s) => s.recipe!.id).toSet();
      expect(ids, hasLength(7));
    });

    test('with too few recipes it repeats, but never the same meal two days running if it can help it', () {
      final List<Recipe> three = <Recipe>[for (int i = 0; i < 3; i++) _r('r$i', 'Recipe $i')];

      for (int seed = 0; seed < 25; seed++) {
        final List<MealSuggestion> p = MealPlanGenerator(random: Random(seed)).generate(
          recipes: three,
          config: const PlannerConfig(days: 10),
          start: _start,
          favouriteIds: _none,
          neverShow: _none,
        );
        expect(p, hasLength(10));
        for (int i = 1; i < p.length; i++) {
          expect(p[i].recipe!.id, isNot(p[i - 1].recipe!.id), reason: 'seed $seed day $i');
        }
      }
    });

    test('a meal nothing fits gets an empty suggestion rather than being skipped', () {
      final List<MealSuggestion> p = plan(many, const PlannerConfig(days: 2, meals: <MealType>{MealType.breakfast}));

      expect(p, hasLength(2));
      expect(p.every((MealSuggestion s) => s.recipe == null), isTrue);
    });

    test('no recipes at all gives empty suggestions, and never throws', () {
      final List<MealSuggestion> p = plan(const <Recipe>[], const PlannerConfig(days: 3));

      expect(p, hasLength(3));
      expect(p.every((MealSuggestion s) => s.recipe == null), isTrue);
    });

    test('respects excluded foods, intolerances, never-show and the style', () {
      final List<Recipe> recipes = <Recipe>[
        _r('ok', 'Dal', tags: <String>['vegan', 'quick'], prep: 5, cook: 10),
        _r('onion', 'Onion soup', tags: <String>['vegan'], prep: 5, cook: 10),
        _r('meat', 'Steak', prep: 5, cook: 10),
        _r('hidden', 'Hidden', tags: <String>['vegan'], prep: 5, cook: 10),
      ];

      final List<MealSuggestion> p = plan(
        recipes,
        const PlannerConfig(days: 4, intolerances: <String>{'vegan'}, excluded: <String>['onion'], style: 'quick'),
        never: <String>{'hidden'},
      );

      expect(p.map((MealSuggestion s) => s.recipe!.id).toSet(), <String>{'ok'});
    });
  });

  group('replacement', () {
    final List<Recipe> five = <Recipe>[for (int i = 0; i < 5; i++) _r('r$i', 'Recipe $i')];

    test('never one already shown for that slot, and prefers one not planned elsewhere', () {
      const PlannerConfig config = PlannerConfig(days: 2);
      final List<MealSuggestion> p = plan(five, config);
      final MealSuggestion slot = p.first;
      final Set<String> shown = <String>{slot.recipe!.id};

      for (int i = 0; i < 40; i++) {
        final Recipe? next = MealPlanGenerator(random: Random(i)).replacement(
          recipes: five,
          config: config,
          slot: slot,
          alreadyShownForSlot: shown,
          plan: p,
          favouriteIds: _none,
          neverShow: _none,
        );
        expect(next, isNotNull);
        expect(shown, isNot(contains(next!.id)));
        expect(p.where((MealSuggestion s) => s.recipe?.id == next.id), isEmpty, reason: 'three unplanned remain');
      }
    });

    test('keeps going until every fitting recipe has been shown, then returns null', () {
      const PlannerConfig config = PlannerConfig(days: 1);
      final List<MealSuggestion> p = plan(five, config);
      final MealSuggestion slot = p.single;
      final Set<String> shown = <String>{slot.recipe!.id};

      for (int i = 0; i < 4; i++) {
        final Recipe? next = generator.replacement(
          recipes: five,
          config: config,
          slot: slot,
          alreadyShownForSlot: shown,
          plan: p,
          favouriteIds: _none,
          neverShow: _none,
        );
        expect(next, isNotNull, reason: 'try $i');
        expect(shown.add(next!.id), isTrue, reason: 'never a repeat for the slot');
      }
      expect(
        generator.replacement(
          recipes: five,
          config: config,
          slot: slot,
          alreadyShownForSlot: shown,
          plan: p,
          favouriteIds: _none,
          neverShow: _none,
        ),
        isNull,
      );
    });

    test('a never-show recipe is not offered as a replacement', () {
      const PlannerConfig config = PlannerConfig(days: 1);
      final List<MealSuggestion> p = plan(five, config);

      for (int i = 0; i < 30; i++) {
        final Recipe? next = MealPlanGenerator(random: Random(i)).replacement(
          recipes: five,
          config: config,
          slot: p.single,
          alreadyShownForSlot: <String>{p.single.recipe!.id},
          plan: p,
          favouriteIds: _none,
          neverShow: <String>{'r0', 'r1'},
        );
        expect(next == null || (next.id != 'r0' && next.id != 'r1'), isTrue);
      }
    });
  });
}
