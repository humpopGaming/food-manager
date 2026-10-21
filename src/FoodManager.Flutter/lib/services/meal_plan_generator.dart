import 'dart:math';

import '../models/meal_plan.dart';
import '../models/recipe.dart';

/// A meal in the suggested plan. [recipe] is null when none of the user's recipes fits that meal, so the
/// row can say so instead of staying silent.
class MealSuggestion {
  const MealSuggestion({required this.date, required this.meal, required this.recipe});

  final DateTime date;
  final MealType meal;
  final Recipe? recipe;

  MealSuggestion withRecipe(Recipe? next) => MealSuggestion(date: date, meal: meal, recipe: next);

  /// The slot this suggestion fills, "2026-10-22|dinner".
  String get slot => '${dateKey(date)}|${meal.name}';
}

/// Picks meals from the user's own recipes for the planner (#75). Pure apart from the random choice
/// (inject a seeded [Random] to test), so it runs on the phone with no connection.
///
/// A recipe fits a meal when its tags say so ("breakfast", "lunch", "dinner"); a recipe with no meal tag
/// can be used for lunch and dinner but never breakfast. Intolerances only ever match a recipe the
/// user tagged ("gluten-free", "dairy-free", "vegetarian", "vegan"): they are never guessed from the
/// ingredients, because a wrong guess matters to someone with an allergy.
class MealPlanGenerator {
  MealPlanGenerator({Random? random}) : _random = random ?? Random();

  final Random _random;

  static const Set<String> _mealTags = <String>{'breakfast', 'lunch', 'dinner'};
  static const int quickMinutes = 30;

  /// Whether [recipe] may be suggested for [meal] under [config].
  static bool eligible(
    Recipe recipe,
    MealType meal,
    PlannerConfig config, {
    required Set<String> favouriteIds,
    required Set<String> neverShow,
  }) {
    if (neverShow.contains(recipe.id)) return false;
    final Set<String> tags = recipe.tags.map((String t) => t.trim().toLowerCase()).toSet();

    final Set<String> mealTags = tags.intersection(_mealTags);
    final bool fitsMeal = mealTags.isEmpty ? meal != MealType.breakfast : mealTags.contains(meal.name);
    if (!fitsMeal) return false;

    if (!config.intolerances.every(tags.contains)) return false;
    if (_containsExcluded(recipe, config.excluded)) return false;

    final String? style = config.style;
    if (style == null) return true;
    if (style == 'favourites') return favouriteIds.contains(recipe.id);
    if (style == 'quick') {
      final int? total = recipe.totalMinutes;
      return total != null && total <= quickMinutes;
    }
    return tags.contains(style.toLowerCase());
  }

  static bool _containsExcluded(Recipe recipe, List<String> excluded) {
    if (excluded.isEmpty) return false;
    final String text =
        <String>[recipe.title, ...recipe.ingredients.map((RecipeIngredient i) => i.name)].join(' ').toLowerCase();
    final Set<String> words = text.split(RegExp(r'[^a-z0-9]+')).where((String w) => w.isNotEmpty).toSet();
    for (final String raw in excluded) {
      final String term = raw.trim().toLowerCase();
      if (term.isEmpty) continue;
      if (term.contains(' ')) {
        if (text.contains(term)) return true;
      } else if (words.contains(term) || words.contains('${term}s') || words.contains('${term}es')) {
        return true;
      }
    }
    return false;
  }

  /// One suggestion for each meal on each of [PlannerConfig.days] days from [start]: a different recipe
  /// each time while there are enough that fit, and repeats (never the same meal two days running if
  /// there is a choice) once they run out.
  List<MealSuggestion> generate({
    required List<Recipe> recipes,
    required PlannerConfig config,
    required DateTime start,
    required Set<String> favouriteIds,
    required Set<String> neverShow,
  }) {
    final Set<String> used = <String>{};
    final Map<MealType, String> previous = <MealType, String>{};
    final List<MealSuggestion> plan = <MealSuggestion>[];
    for (int d = 0; d < config.days; d++) {
      final DateTime day = DateTime(start.year, start.month, start.day + d);
      for (final MealType meal in config.orderedMeals) {
        final List<Recipe> fits = <Recipe>[
          for (final Recipe r in recipes)
            if (eligible(r, meal, config, favouriteIds: favouriteIds, neverShow: neverShow)) r,
        ];
        Recipe? pick;
        if (fits.isNotEmpty) {
          List<Recipe> pool = fits.where((Recipe r) => !used.contains(r.id)).toList();
          if (pool.isEmpty) pool = fits.where((Recipe r) => r.id != previous[meal]).toList();
          if (pool.isEmpty) pool = fits;
          pick = pool[_random.nextInt(pool.length)];
          used.add(pick.id);
          previous[meal] = pick.id;
        }
        plan.add(MealSuggestion(date: day, meal: meal, recipe: pick));
      }
    }
    return plan;
  }

  /// Another recipe for [slot], or null when there is no other that fits. Never one in
  /// [alreadyShownForSlot] (so a regenerated suggestion does not come back for that day), and
  /// preferably one not already planned elsewhere.
  Recipe? replacement({
    required List<Recipe> recipes,
    required PlannerConfig config,
    required MealSuggestion slot,
    required Set<String> alreadyShownForSlot,
    required List<MealSuggestion> plan,
    required Set<String> favouriteIds,
    required Set<String> neverShow,
  }) {
    final List<Recipe> fits = <Recipe>[
      for (final Recipe r in recipes)
        if (!alreadyShownForSlot.contains(r.id) &&
            eligible(r, slot.meal, config, favouriteIds: favouriteIds, neverShow: neverShow))
          r,
    ];
    if (fits.isEmpty) return null;
    final Set<String> planned = <String>{
      for (final MealSuggestion s in plan)
        if (s.recipe != null) s.recipe!.id,
    };
    final List<Recipe> fresh = fits.where((Recipe r) => !planned.contains(r.id)).toList();
    final List<Recipe> pool = fresh.isNotEmpty ? fresh : fits;
    return pool[_random.nextInt(pool.length)];
  }
}
