import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/models/recipe_scaling.dart';

void main() {
  group('formatQuantity never shows an ugly decimal', () {
    final Map<double, String> cases = <double, String>{
      1: '1',
      2.5: '2½',
      0.5: '½',
      0.25: '¼',
      0.75: '¾',
      1 / 3: '⅓',
      0.333: '⅓',
      2 / 3: '⅔',
      0.67: '⅔',
      1.5: '1½',
      4 + 1 / 3: '4⅓',
      0.125: '⅛',
      0.02: '⅛', // a tiny amount never rounds down to nothing
      9.96: '10', // the fraction rounds up into the next whole number
      12.4: '12',
      12.6: '13',
      101: '100',
      337.5: '340',
      1000: '1000',
    };
    for (final MapEntry<double, String> c in cases.entries) {
      test('${c.key} -> ${c.value}', () => expect(formatQuantity(c.key), c.value));
    }
  });

  group('RecipeIngredient.text', () {
    const RecipeIngredient flour = RecipeIngredient(quantity: 1.5, unit: 'cups', name: 'flour');

    test('unscaled shows the original amount', () {
      expect(flour.text(fromServings: 2, toServings: 2), '1½ cups flour');
    });

    test('doubling', () {
      expect(flour.text(fromServings: 2, toServings: 4), '3 cups flour');
    });

    test('scaling to a third never gives 0.333', () {
      const RecipeIngredient oil = RecipeIngredient(quantity: 1, unit: 'cup', name: 'oil');
      expect(oil.text(fromServings: 3, toServings: 1), '⅓ cup oil');
    });

    test('no unit and no quantity', () {
      const RecipeIngredient egg = RecipeIngredient(quantity: 2, name: 'eggs');
      expect(egg.text(fromServings: 2, toServings: 6), '6 eggs');
      const RecipeIngredient salt = RecipeIngredient(name: 'salt');
      expect(salt.text(fromServings: 2, toServings: 6), 'salt');
    });

    test('amountText is the amount and unit alone, empty when there is no amount', () {
      expect(flour.amountText(fromServings: 2, toServings: 4), '3 cups');
      const RecipeIngredient egg = RecipeIngredient(quantity: 2, name: 'eggs');
      expect(egg.amountText(fromServings: 2, toServings: 2), '2');
      const RecipeIngredient salt = RecipeIngredient(unit: 'pinch', name: 'salt');
      expect(salt.amountText(fromServings: 2, toServings: 4), 'pinch');
      expect(const RecipeIngredient(name: 'water').amountText(fromServings: 1, toServings: 1), '');
    });

    test('isScaled is true only when the servings differ and there is an amount to scale', () {
      expect(flour.isScaled(fromServings: 2, toServings: 2), isFalse);
      expect(flour.isScaled(fromServings: 2, toServings: 3), isTrue);
      const RecipeIngredient salt = RecipeIngredient(name: 'salt');
      expect(salt.isScaled(fromServings: 2, toServings: 3), isFalse);
    });
  });
}
