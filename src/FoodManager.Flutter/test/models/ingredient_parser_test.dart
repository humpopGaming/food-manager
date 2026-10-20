import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/ingredient_parser.dart';
import 'package:food_manager/models/recipe.dart';

// Pasted ingredient lines become quantity / unit / name rows (#76, P4b).

void main() {
  RecipeIngredient p(String line) => parseIngredientLine(line)!;

  group('parseIngredientLine', () {
    test('quantity, unit and name', () {
      final RecipeIngredient i = p('2 cups flour');
      expect((i.quantity, i.unit, i.name), (2.0, 'cups', 'flour'));
    });

    test('a quantity with no unit', () {
      final RecipeIngredient i = p('3 eggs');
      expect((i.quantity, i.unit, i.name), (3.0, null, 'eggs'));
    });

    test('a bare name', () {
      final RecipeIngredient i = p('salt');
      expect((i.quantity, i.unit, i.name), (null, null, 'salt'));
    });

    test('unit stuck to the number', () {
      final RecipeIngredient i = p('500g chicken thighs');
      expect((i.quantity, i.unit, i.name), (500.0, 'g', 'chicken thighs'));
    });

    test('fractions, mixed numbers and unicode fractions', () {
      expect(p('1/2 tsp salt').quantity, 0.5);
      expect(p('1 1/2 tbsp oil').quantity, 1.5);
      expect(p('½ cup milk').quantity, 0.5);
      expect(p('1½ cups sugar').quantity, 1.5);
      expect(p('2.5 kg potatoes').quantity, 2.5);
    });

    test('a range takes the first number', () {
      expect(p('2-3 cloves garlic').quantity, 2.0);
    });

    test('a unit word with no number keeps the unit', () {
      final RecipeIngredient i = p('pinch of salt');
      expect((i.quantity, i.unit, i.name), (null, 'pinch', 'salt'));
    });

    test('"of" after a unit is dropped', () {
      expect(p('1 tin of tomatoes').name, 'tomatoes');
    });

    test('bullets and numbering are stripped', () {
      expect(p('- 2 eggs').name, 'eggs');
      expect(p('• 2 eggs').name, 'eggs');
      expect(p('1. 2 eggs').name, 'eggs');
    });

    test('a blank line is nothing', () {
      expect(parseIngredientLine('   '), isNull);
      expect(parseIngredientLine('-'), isNull);
    });
  });

  group('splitPastedIngredients', () {
    test('one row per non-blank line', () {
      final List<RecipeIngredient> rows = splitPastedIngredients('2 cups flour\n\n  \n1 tsp salt\r\n3 eggs');
      expect(rows.map((RecipeIngredient r) => r.name), <String>['flour', 'salt', 'eggs']);
    });

    test('empty text gives no rows', () {
      expect(splitPastedIngredients(''), isEmpty);
    });
  });
}
