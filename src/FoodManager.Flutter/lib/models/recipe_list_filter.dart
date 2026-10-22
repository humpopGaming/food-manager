import 'recipe.dart';

/// What kind of dish a recipe is. Tags, like any other, so they are kept in the recipe's own tag list
/// with no change to storage or the server; these are the ones the app offers one tap for and filters by.
const List<String> recipeCourseTags = <String>['Starter', 'Main', 'Side', 'Dessert', 'Snack', 'Drink', 'Sauce'];

/// When a dish suits (the Meal Planner reads these).
const List<String> recipeMealTags = <String>['Breakfast', 'Lunch', 'Dinner'];

/// Diets a recipe is suitable for (only what the user says, never a guess).
const List<String> recipeDietTags = <String>['Vegetarian', 'Vegan', 'Gluten-free', 'Dairy-free'];

/// Every tag the recipe form offers one tap for, in the order shown.
const List<String> recipeQuickTags = <String>[...recipeCourseTags, ...recipeMealTags, ...recipeDietTags];

/// The tags the recipes actually use that the filter chips know, in the standard spelling and the
/// standard order (courses, meals, diets). A tag nothing has is not offered; a tag of the user's own
/// invention is not a chip.
List<String> availableFilterTags(Iterable<Recipe> recipes) {
  final Set<String> used = <String>{
    for (final Recipe r in recipes)
      for (final String t in r.tags) t.trim().toLowerCase(),
  };
  return <String>[
    for (final String tag in recipeQuickTags)
      if (used.contains(tag.toLowerCase())) tag,
  ];
}

/// The filter chips above My recipes: Favourites, and any of the chosen tags. Chosen together,
/// Favourites and a tag must both hold; two tags mean either.
class RecipeListFilter {
  const RecipeListFilter({this.favouritesOnly = false, this.tags = const <String>{}});

  final bool favouritesOnly;
  final Set<String> tags;

  bool get isActive => favouritesOnly || tags.isNotEmpty;

  /// How many chips are on.
  int get count => (favouritesOnly ? 1 : 0) + tags.length;

  bool matches(Recipe recipe, {required bool isFavourite}) {
    if (favouritesOnly && !isFavourite) return false;
    if (tags.isEmpty) return true;
    final Set<String> wanted = <String>{for (final String t in tags) t.toLowerCase()};
    return recipe.tags.any((String t) => wanted.contains(t.trim().toLowerCase()));
  }

  RecipeListFilter toggleFavourites() => RecipeListFilter(favouritesOnly: !favouritesOnly, tags: tags);

  RecipeListFilter toggleTag(String tag) {
    final String lower = tag.toLowerCase();
    final bool on = tags.any((String t) => t.toLowerCase() == lower);
    return RecipeListFilter(
      favouritesOnly: favouritesOnly,
      tags: on
          ? <String>{
              for (final String t in tags)
                if (t.toLowerCase() != lower) t
            }
          : <String>{...tags, tag},
    );
  }

  /// This filter without any tag that is no longer on offer (its last recipe was deleted or edited),
  /// so a filter can never leave the user looking at nothing they can undo.
  RecipeListFilter pruned(List<String> available) {
    final Set<String> keep = <String>{for (final String t in available) t.toLowerCase()};
    return RecipeListFilter(
      favouritesOnly: favouritesOnly,
      tags: <String>{
        for (final String t in tags)
          if (keep.contains(t.toLowerCase())) t
      },
    );
  }
}
