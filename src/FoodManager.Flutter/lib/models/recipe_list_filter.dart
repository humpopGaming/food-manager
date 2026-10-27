import 'recipe.dart';

/// When a dish suits (the Meal Planner reads these).
const List<String> recipeMealTags = <String>['Breakfast', 'Lunch', 'Dinner'];

/// Diets a recipe is suitable for (only what the user says, never a guess).
const List<String> recipeDietTags = <String>['Vegetarian', 'Vegan', 'Gluten-free', 'Dairy-free'];

/// The tags the recipe form offers one tap each, for the Meal Planner. Categories ("Main", "Desserts"
/// and the user's own) are separate: see `RecipeCategoryService`.
const List<String> recipeQuickTags = <String>[...recipeMealTags, ...recipeDietTags];

/// Which recipes My recipes shows, the same way the Shopping List's filter row works: everything, only
/// favourites, or one category. One at a time.
class RecipeListFilter {
  const RecipeListFilter.all()
      : _favourites = false,
        category = null;
  const RecipeListFilter.favourites()
      : _favourites = true,
        category = null;
  const RecipeListFilter.category(String this.category) : _favourites = false;

  final bool _favourites;

  /// The category chosen, or null.
  final String? category;

  bool get isAll => !_favourites && category == null;
  bool get isFavourites => _favourites;

  bool isCategory(String name) => category != null && category!.toLowerCase() == name.toLowerCase();

  bool matches(Recipe recipe, {required bool isFavourite}) {
    if (_favourites) return isFavourite;
    final String? wanted = category?.toLowerCase();
    if (wanted == null) return true;
    return recipe.tags.any((String t) => t.trim().toLowerCase() == wanted);
  }
}
