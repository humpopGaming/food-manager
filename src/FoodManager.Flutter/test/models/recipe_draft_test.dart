import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/ingredient_parser.dart';
import 'package:food_manager/models/recipe_draft.dart';

// What the New recipe form accepts (#76, P4b).

RecipeDraftResult validate({
  String title = 'Dal',
  String servings = '4',
  String prep = '',
  String cook = '',
  String method = '',
  String notes = '',
  String tags = '',
  String sourceUrl = '',
  String imageUrl = '',
  List<IngredientInput> ingredients = const <IngredientInput>[
    IngredientInput(quantity: '1', unit: 'cup', name: 'lentils'),
  ],
}) =>
    validateRecipeDraft(
      id: 'r1',
      title: title,
      servings: servings,
      prep: prep,
      cook: cook,
      method: method,
      notes: notes,
      tags: tags,
      sourceUrl: sourceUrl,
      imageUrl: imageUrl,
      ingredients: ingredients,
    );

void main() {
  test('a picture link is kept when it is a web address, and left out when it is not', () {
    expect(validate(imageUrl: 'https://img.example.com/a.jpg').recipe!.imageUrl, 'https://img.example.com/a.jpg');
    expect(validate(imageUrl: '').recipe!.imageUrl, isNull);
    expect(validate(imageUrl: 'javascript:alert(1)').recipe!.imageUrl, isNull);
    expect(validate(imageUrl: 'not a link').recipe!.imageUrl, isNull);
  });

  test('a minimal valid draft builds a recipe with the id and trimmed fields', () {
    final RecipeDraftResult r = validate(title: '  Dal  ');
    expect(r.ok, isTrue);
    expect(r.recipe!.id, 'r1');
    expect(r.recipe!.title, 'Dal');
    expect(r.recipe!.servings, 4);
    expect(r.recipe!.ingredients.single.quantity, 1.0);
    expect(r.recipe!.method, isNull);
    expect(r.recipe!.tags, isEmpty);
  });

  test('title, servings and ingredients are required', () {
    final RecipeDraftResult r = validate(title: ' ', servings: '', ingredients: const <IngredientInput>[]);
    expect(r.ok, isFalse);
    expect(r.errors.keys, containsAll(<String>['title', 'servings', 'ingredients']));
  });

  test('blank ingredient rows are ignored', () {
    final RecipeDraftResult r = validate(ingredients: const <IngredientInput>[
      IngredientInput(),
      IngredientInput(name: 'salt'),
      IngredientInput(quantity: ' ', unit: ' ', name: ' '),
    ]);
    expect(r.ok, isTrue);
    expect(r.recipe!.ingredients.map((i) => i.name), <String>['salt']);
  });

  test('only blank rows is the same as no ingredients', () {
    expect(validate(ingredients: const <IngredientInput>[IngredientInput()]).errors, contains('ingredients'));
  });

  test('servings must be a whole number from 1 to 24', () {
    for (final String bad in <String>['0', '25', '-1', '2.5', 'abc']) {
      expect(validate(servings: bad).errors, contains('servings'), reason: bad);
    }
    expect(validate(servings: '24').ok, isTrue);
  });

  test('times are optional whole minutes', () {
    final RecipeDraftResult ok = validate(prep: '15', cook: '90');
    expect((ok.recipe!.prepMinutes, ok.recipe!.cookMinutes), (15, 90));
    expect(validate(prep: 'soon').errors, contains('prep'));
    expect(validate(cook: '-5').errors, contains('cook'));
  });

  test('an ingredient row needs a name, and an amount must be a number', () {
    final RecipeDraftResult noName =
        validate(ingredients: const <IngredientInput>[IngredientInput(quantity: '2', unit: 'g')]);
    expect(noName.errors, contains('ingredient-0'));
    final RecipeDraftResult badQty =
        validate(ingredients: const <IngredientInput>[IngredientInput(quantity: 'lots', name: 'salt')]);
    expect(badQty.errors, contains('ingredient-0'));
  });

  test('amounts accept fractions', () {
    expect(parseQuantityText('1 1/2'), 1.5);
    expect(parseQuantityText('½'), 0.5);
    expect(parseQuantityText('abc'), isNull);
    expect(parseQuantityText('2 eggs'), isNull);
  });

  test('tags split on commas, trimmed, no blanks or repeats', () {
    expect(validate(tags: ' quick, Vegetarian ,, quick').recipe!.tags, <String>['quick', 'Vegetarian']);
  });

  test('method and notes are kept when given', () {
    final RecipeDraftResult r = validate(method: ' Boil. ', notes: 'Nice');
    expect(r.recipe!.method, 'Boil.');
    expect(r.recipe!.notes, 'Nice');
  });

  test('a source link must be a web address; the site name comes from it', () {
    final RecipeDraftResult r = validate(sourceUrl: 'https://www.example.com/dal');
    expect(r.recipe!.sourceUrl, 'https://www.example.com/dal');
    expect(r.recipe!.sourceName, 'example.com');
    expect(validate(sourceUrl: 'example.com/dal').recipe!.sourceUrl, 'https://example.com/dal');
    expect(validate(sourceUrl: 'ftp://example.com/x').errors, contains('sourceUrl'));
    expect(validate(sourceUrl: 'not a link').errors, contains('sourceUrl'));
  });
}
