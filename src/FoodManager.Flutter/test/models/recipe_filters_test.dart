import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/models/recipe_filters.dart';

Recipe _r(String id, List<String> tags) =>
    Recipe(id: id, title: id, servings: 2, ingredients: const <RecipeIngredient>[], tags: tags);

void main() {
  final Recipe chickenVegan = _r('a', <String>['chicken', 'vegan', 'vegetarian']);
  final Recipe beefVegetarianOnly = _r('b', <String>['beef', 'vegetarian']);
  final Recipe fishGlutenFree = _r('c', <String>['fish', 'gluten-free']);
  final Recipe untagged = _r('d', <String>[]);

  test('no filters matches everything and counts zero', () {
    const RecipeFilters f = RecipeFilters();
    expect(f.isEmpty, isTrue);
    expect(f.count, 0);
    expect(<Recipe>[chickenVegan, untagged].every(f.matches), isTrue);
  });

  test('main ingredient: any of the selected matches', () {
    const RecipeFilters f = RecipeFilters(mainIngredients: <String>{'chicken', 'fish'});
    expect(f.matches(chickenVegan), isTrue);
    expect(f.matches(fishGlutenFree), isTrue);
    expect(f.matches(beefVegetarianOnly), isFalse);
    expect(f.matches(untagged), isFalse);
  });

  test('diet: every selected must match', () {
    const RecipeFilters f = RecipeFilters(diets: <String>{'vegetarian', 'vegan'});
    expect(f.matches(chickenVegan), isTrue);
    expect(f.matches(beefVegetarianOnly), isFalse, reason: 'vegetarian but not vegan');
  });

  test('the two groups combine with AND', () {
    const RecipeFilters f = RecipeFilters(mainIngredients: <String>{'chicken', 'beef'}, diets: <String>{'vegan'});
    expect(f.matches(chickenVegan), isTrue);
    expect(f.matches(beefVegetarianOnly), isFalse);
    expect(f.matches(fishGlutenFree), isFalse);
  });

  test('count adds both groups', () {
    const RecipeFilters f = RecipeFilters(mainIngredients: <String>{'chicken'}, diets: <String>{'vegan', 'vegetarian'});
    expect(f.count, 3);
  });

  test('toggle adds and removes a value in the right group', () {
    RecipeFilters f = const RecipeFilters();
    f = f.toggledMain('chicken').toggledDiet('vegan');
    expect(f.mainIngredients, <String>{'chicken'});
    expect(f.diets, <String>{'vegan'});
    f = f.toggledMain('chicken');
    expect(f.mainIngredients, isEmpty);
  });

  test('JSON round trip, and bad JSON gives no filters', () {
    const RecipeFilters f = RecipeFilters(mainIngredients: <String>{'pork'}, diets: <String>{'vegan'});
    expect(RecipeFilters.fromJson(f.toJson()), f);
    expect(RecipeFilters.fromJson(<String, Object?>{'mainIngredients': 5, 'diets': 'x'}).isEmpty, isTrue);
    expect(RecipeFilters.decode('not json'), const RecipeFilters());
    expect(RecipeFilters.decode(null), const RecipeFilters());
    expect(RecipeFilters.decode(f.encode()), f);
  });

  test('describe names every filter, for the empty state', () {
    const RecipeFilters f = RecipeFilters(mainIngredients: <String>{'chicken'}, diets: <String>{'vegan'});
    expect(f.describe(), 'Chicken, Vegan');
  });
}
