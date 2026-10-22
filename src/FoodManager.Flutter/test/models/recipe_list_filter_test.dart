import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/models/recipe_list_filter.dart';

// The filter chips on My recipes (P4h): Favourites, the course of a recipe, when it suits and its diets.

Recipe recipe(String id, [List<String> tags = const <String>[]]) => Recipe(
      id: id,
      title: id,
      servings: 2,
      ingredients: const <RecipeIngredient>[RecipeIngredient(name: 'rice')],
      tags: tags,
    );

void main() {
  group('matches', () {
    test('with nothing chosen everything matches', () {
      const RecipeListFilter filter = RecipeListFilter();
      expect(filter.isActive, isFalse);
      expect(filter.matches(recipe('a'), isFavourite: false), isTrue);
    });

    test('Favourites keeps only favourites', () {
      const RecipeListFilter filter = RecipeListFilter(favouritesOnly: true);
      expect(filter.isActive, isTrue);
      expect(filter.matches(recipe('a'), isFavourite: true), isTrue);
      expect(filter.matches(recipe('a'), isFavourite: false), isFalse);
    });

    test('chosen tags match a recipe that has any of them, ignoring case', () {
      const RecipeListFilter filter = RecipeListFilter(tags: <String>{'Main', 'Dessert'});
      expect(filter.matches(recipe('a', <String>['main']), isFavourite: false), isTrue);
      expect(filter.matches(recipe('b', <String>['DESSERT', 'Vegan']), isFavourite: false), isTrue);
      expect(filter.matches(recipe('c', <String>['Side']), isFavourite: false), isFalse);
      expect(filter.matches(recipe('d'), isFavourite: false), isFalse);
    });

    test('Favourites and a tag must both hold', () {
      const RecipeListFilter filter = RecipeListFilter(favouritesOnly: true, tags: <String>{'Dessert'});
      expect(filter.matches(recipe('a', <String>['Dessert']), isFavourite: true), isTrue);
      expect(filter.matches(recipe('a', <String>['Dessert']), isFavourite: false), isFalse);
      expect(filter.matches(recipe('a', <String>['Main']), isFavourite: true), isFalse);
    });
  });

  group('changing it', () {
    test('toggling a tag adds it and then removes it, whatever the case', () {
      RecipeListFilter filter = const RecipeListFilter();
      filter = filter.toggleTag('Main');
      expect(filter.tags, <String>{'Main'});
      filter = filter.toggleTag('main');
      expect(filter.tags, isEmpty);
      expect(filter.isActive, isFalse);
    });

    test('toggling Favourites flips it and keeps the tags', () {
      final RecipeListFilter filter = const RecipeListFilter(tags: <String>{'Side'}).toggleFavourites();
      expect(filter.favouritesOnly, isTrue);
      expect(filter.tags, <String>{'Side'});
      expect(filter.toggleFavourites().favouritesOnly, isFalse);
    });

    test('count is the number of things switched on', () {
      expect(const RecipeListFilter().count, 0);
      expect(const RecipeListFilter(favouritesOnly: true, tags: <String>{'Main', 'Side'}).count, 3);
    });
  });

  group('availableTags', () {
    test('lists only tags in use, courses first, then meals, then diets, in the standard spelling', () {
      final List<String> tags = availableFilterTags(<Recipe>[
        recipe('a', <String>['vegan', 'dessert']),
        recipe('b', <String>['DINNER', 'Main', 'my own tag']),
        recipe('c', <String>['Main']),
      ]);
      expect(tags, <String>['Main', 'Dessert', 'Dinner', 'Vegan']);
    });

    test('is empty when no recipe has a known tag', () {
      expect(
          availableFilterTags(<Recipe>[
            recipe('a'),
            recipe('b', <String>['weeknight'])
          ]),
          isEmpty);
    });
  });

  test('the courses are Starter, Main, Side, Dessert, Snack, Drink and Sauce', () {
    expect(recipeCourseTags, <String>['Starter', 'Main', 'Side', 'Dessert', 'Snack', 'Drink', 'Sauce']);
  });
}
