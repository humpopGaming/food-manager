import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';

void main() {
  const Recipe full = Recipe(
    id: 'r1',
    title: 'Chicken curry',
    imageUrl: 'https://example.com/curry.jpg',
    prepMinutes: 10,
    cookMinutes: 30,
    servings: 4,
    ingredients: <RecipeIngredient>[
      RecipeIngredient(quantity: 500, unit: 'g', name: 'chicken thighs'),
      RecipeIngredient(quantity: 1.5, unit: 'cups', name: 'rice'),
      RecipeIngredient(name: 'salt'),
    ],
    tags: <String>['chicken', 'dairy-free'],
    sourceName: 'Example Kitchen',
    sourceUrl: 'https://example.com/curry',
    method: 'Stir it.',
    notes: 'Family favourite',
  );

  test('a recipe survives a JSON round trip, including optional fields', () {
    final Recipe back = Recipe.fromJson(full.toJson());
    expect(back.toJson(), full.toJson());
    expect(back.ingredients[2].quantity, isNull);
    expect(back.ingredients[2].unit, isNull);
    expect(back.sourceName, 'Example Kitchen');
  });

  test('a recipe with only the required fields round-trips and omits the rest', () {
    const Recipe minimal = Recipe(id: 'r2', title: 'Toast', servings: 1, ingredients: <RecipeIngredient>[]);
    final Map<String, Object?> json = minimal.toJson();
    expect(json.containsKey('imageUrl'), isFalse);
    expect(json.containsKey('method'), isFalse);
    expect(Recipe.fromJson(json).title, 'Toast');
    expect(Recipe.fromJson(json).tags, isEmpty);
  });

  test('fromJson tolerates a missing or non-positive servings by treating it as 1', () {
    final Recipe r = Recipe.fromJson(<String, Object?>{'id': 'x', 'title': 'T', 'servings': 0});
    expect(r.servings, 1);
  });

  test('totalMinutes adds whichever times are known', () {
    expect(full.totalMinutes, 40);
    const Recipe none = Recipe(id: 'a', title: 'A', servings: 1, ingredients: <RecipeIngredient>[]);
    expect(none.totalMinutes, isNull);
  });
}
