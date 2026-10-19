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

  group('units read correctly after scaling', () {
    String t(double q, String? unit, String name, int from, int to) =>
        RecipeIngredient(quantity: q, unit: unit, name: name).text(fromServings: from, toServings: to);

    test('word units pluralise once the amount is more than one, and only then', () {
      expect(t(1, 'cup', 'oil', 1, 2), '2 cups oil');
      expect(t(1.5, 'cups', 'flour', 3, 1), '½ cup flour');
      expect(t(1, 'cups', 'rice', 1, 1), '1 cup rice');
      expect(t(1, 'bunch', 'thyme', 1, 3), '3 bunches thyme');
      expect(t(1, 'tin', 'tomatoes', 2, 4), '2 tins tomatoes');
      expect(t(1, 'litre', 'stock', 4, 8), '2 litres stock');
    });

    test('abbreviations are never pluralised', () {
      expect(t(1, 'tbsp', 'honey', 1, 3), '3 tbsp honey');
      expect(t(1, 'tsp', 'cumin', 1, 2), '2 tsp cumin');
    });

    test('metric amounts never become fractions, and switch between g/kg and ml/l', () {
      expect(t(1000, 'g', 'flour', 4, 3), '750 g flour');
      expect(t(1500, 'g', 'potatoes', 1, 1), '1.5 kg potatoes');
      expect(t(0.75, 'kg', 'beef', 1, 1), '750 g beef');
      expect(t(0.25, 'kg', 'flour', 4, 1), '63 g flour');
      expect(t(1.5, 'kg', 'chicken', 4, 2), '750 g chicken');
      expect(t(250, 'ml', 'milk', 1, 1), '250 ml milk');
      expect(t(500, 'ml', 'stock', 1, 3), '1.5 l stock');
      expect(t(0.25, 'litre', 'water', 1, 1), '250 ml water');
    });

    test('a count with no unit stays a plain number', () {
      expect(t(2, null, 'eggs', 4, 8), '4 eggs');
    });
  });

  group('kitchen fractions stay close to the true amount', () {
    test('thirds and eighths on both sides of a half', () {
      expect(formatQuantity(0.4), '⅜');
      expect(formatQuantity(0.6), '⅝');
    });

    test('never more than 15% off for amounts of a quarter and up (the limit of kitchen fractions)', () {
      const Map<String, double> frac = <String, double>{
        '⅛': .125,
        '¼': .25,
        '⅜': .375,
        '⅓': 1 / 3,
        '½': .5,
        '⅝': .625,
        '⅔': 2 / 3,
        '¾': .75,
        '⅞': .875
      };
      double read(String s) {
        double total = 0;
        final Match? m = RegExp(r'^\d+').firstMatch(s);
        if (m != null) total += double.parse(m.group(0)!);
        frac.forEach((String k, double v) {
          if (s.contains(k)) total += v;
        });
        return total;
      }

      for (double q = 0.25; q < 10; q += 0.01) {
        final double off = (read(formatQuantity(q)) - q).abs() / q;
        expect(off, lessThan(0.15), reason: 'q=$q shown as ${formatQuantity(q)}');
      }
    });
  });

  group('scaleNeedsTasteNote', () {
    test('only when the batch at least doubles or at most halves', () {
      expect(scaleNeedsTasteNote(fromServings: 4, toServings: 6), isFalse);
      expect(scaleNeedsTasteNote(fromServings: 4, toServings: 8), isTrue);
      expect(scaleNeedsTasteNote(fromServings: 4, toServings: 2), isTrue);
      expect(scaleNeedsTasteNote(fromServings: 4, toServings: 3), isFalse);
      expect(scaleNeedsTasteNote(fromServings: 4, toServings: 4), isFalse);
    });
  });
}
