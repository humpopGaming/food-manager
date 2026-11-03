import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/models/recipe_category.dart';
import 'package:food_manager/models/recipe_list_filter.dart';

// The filter row on My recipes (P4h): All, Favourites, or one category, one at a time, like the Shopping List.

Recipe recipe(String id, [List<String> tags = const <String>[]]) => Recipe(
      id: id,
      title: id,
      servings: 2,
      ingredients: const <RecipeIngredient>[RecipeIngredient(name: 'rice')],
      tags: tags,
    );

void main() {
  group('RecipeListFilter', () {
    test('All matches everything', () {
      const RecipeListFilter filter = RecipeListFilter.all();
      expect(filter.isAll, isTrue);
      expect(filter.matches(recipe('a'), isFavourite: false), isTrue);
      expect(filter.matches(recipe('a', <String>['Main']), isFavourite: true), isTrue);
    });

    test('Favourites keeps only favourites', () {
      const RecipeListFilter filter = RecipeListFilter.favourites();
      expect(filter.isAll, isFalse);
      expect(filter.isFavourites, isTrue);
      expect(filter.matches(recipe('a'), isFavourite: true), isTrue);
      expect(filter.matches(recipe('a'), isFavourite: false), isFalse);
    });

    test('a category keeps recipes tagged with its name, whatever the case', () {
      const RecipeListFilter filter = RecipeListFilter.category('Desserts');
      expect(filter.isAll, isFalse);
      expect(filter.isCategory('desserts'), isTrue);
      expect(filter.isCategory('Main'), isFalse);
      expect(filter.matches(recipe('a', <String>['desserts']), isFavourite: false), isTrue);
      expect(filter.matches(recipe('b', <String>['Main', ' DESSERTS ']), isFavourite: false), isTrue);
      expect(filter.matches(recipe('c', <String>['Main']), isFavourite: false), isFalse);
      expect(filter.matches(recipe('d'), isFavourite: true), isFalse);
    });
  });

  group('RecipeCategory', () {
    test('contains a recipe that carries its name as a tag, and a recipe can be in several', () {
      const RecipeCategory main = RecipeCategory(name: 'Main', icon: '🍽️');
      const RecipeCategory slow = RecipeCategory(name: 'Slow cooker', icon: '🍲');
      final Recipe stew = recipe('stew', <String>['main', 'Slow cooker', 'Dinner']);
      expect(main.contains(stew), isTrue);
      expect(slow.contains(stew), isTrue);
      expect(main.contains(recipe('x', <String>['Mainly'])), isFalse);
    });

    test('round-trips through JSON', () {
      const RecipeCategory c = RecipeCategory(name: 'Weeknight', icon: '🌙');
      final RecipeCategory back = RecipeCategory.fromJson(c.toJson());
      expect(back.name, 'Weeknight');
      expect(back.icon, '🌙');
    });

    test('the defaults are Main, Sides, Desserts, Starters, Snacks, Drinks and Sauces', () {
      expect(defaultRecipeCategories.map((RecipeCategory c) => c.name),
          <String>['Main', 'Sides', 'Desserts', 'Starters', 'Snacks', 'Drinks', 'Sauces']);
    });
  });

  test('the one-tap form tags are the meal and diet ones only', () {
    expect(
        recipeQuickTags, <String>['Breakfast', 'Lunch', 'Dinner', 'Vegetarian', 'Vegan', 'Gluten-free', 'Dairy-free']);
  });
}
