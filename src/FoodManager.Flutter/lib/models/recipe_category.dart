import 'recipe.dart';

/// A way to group recipes, such as "Main" or "Desserts": a name and an emoji. A recipe is in a
/// category when it carries that name as a tag, so a recipe can be in several and nothing about
/// recipe storage or the server changes.
class RecipeCategory {
  const RecipeCategory({required this.name, required this.icon});

  factory RecipeCategory.fromJson(Map<String, dynamic> json) =>
      RecipeCategory(name: json['name'] as String, icon: json['icon'] as String);

  final String name;
  final String icon;

  Map<String, dynamic> toJson() => <String, dynamic>{'name': name, 'icon': icon};

  /// Whether [recipe] carries this category's name as a tag (case does not matter).
  bool contains(Recipe recipe) {
    final String wanted = name.toLowerCase();
    return recipe.tags.any((String t) => t.trim().toLowerCase() == wanted);
  }
}

/// The icon a category the user makes starts with; they can change it.
const String defaultRecipeCategoryIcon = '🍴';

/// What a new account starts with. The user can add their own, change an icon, or remove any of these.
const List<RecipeCategory> defaultRecipeCategories = <RecipeCategory>[
  RecipeCategory(name: 'Main', icon: '🍽️'),
  RecipeCategory(name: 'Sides', icon: '🥗'),
  RecipeCategory(name: 'Desserts', icon: '🍰'),
  RecipeCategory(name: 'Starters', icon: '🥣'),
  RecipeCategory(name: 'Snacks', icon: '🍿'),
  RecipeCategory(name: 'Drinks', icon: '🥤'),
  RecipeCategory(name: 'Sauces', icon: '🫙'),
];
