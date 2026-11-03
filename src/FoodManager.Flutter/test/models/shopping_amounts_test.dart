import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_amounts.dart';

AmountAccumulator _sum(List<(double?, String?)> amounts) {
  final AmountAccumulator a = AmountAccumulator();
  for (final (double? q, String? u) in amounts) {
    a.add(q, u);
  }
  return a;
}

void main() {
  group('adding the same ingredient across recipes', () {
    test('three recipes needing 1 kg of chicken become 3 kg', () {
      final AmountAccumulator a = _sum(<(double?, String?)>[(1, 'kg'), (1, 'kg'), (1, 'kg')]);

      expect(a.parts, <ListAmount>[const ListAmount(3, 'kg')]);
    });

    test('grams and kilograms add, and the total is said in the sensible unit', () {
      expect(_sum(<(double?, String?)>[(500, 'g'), (1, 'kg')]).parts, <ListAmount>[const ListAmount(1.5, 'kg')]);
      expect(_sum(<(double?, String?)>[(300, 'g'), (200, 'g')]).parts, <ListAmount>[const ListAmount(500, 'g')]);
      expect(_sum(<(double?, String?)>[(0.5, 'kg'), (0.25, 'kg')]).parts, <ListAmount>[const ListAmount(750, 'g')]);
    });

    test('millilitres and litres add the same way', () {
      expect(_sum(<(double?, String?)>[(250, 'ml'), (0.75, 'litre')]).parts, <ListAmount>[const ListAmount(1, 'l')]);
      expect(_sum(<(double?, String?)>[(100, 'ml'), (100, 'ml')]).parts, <ListAmount>[const ListAmount(200, 'ml')]);
    });

    test('unit spellings, plurals and full-stop forms are the same unit', () {
      expect(_sum(<(double?, String?)>[(1, 'Kilogram'), (2, 'KG.')]).parts, <ListAmount>[const ListAmount(3, 'kg')]);
      expect(
          _sum(<(double?, String?)>[(2, 'cloves'), (1, 'clove')]).parts, <ListAmount>[const ListAmount(3, 'cloves')]);
    });

    test('teaspoons and tablespoons add', () {
      expect(_sum(<(double?, String?)>[(1, 'tbsp'), (3, 'tsp')]).parts, <ListAmount>[const ListAmount(2, 'tbsp')]);
      expect(_sum(<(double?, String?)>[(1, 'tbsp'), (1, 'tsp')]).parts, <ListAmount>[const ListAmount(4, 'tsp')]);
    });

    test('counts add and are rounded up (you cannot buy half a lemon)', () {
      expect(_sum(<(double?, String?)>[(2, null), (1.5, null)]).parts, <ListAmount>[const ListAmount(4)]);
      expect(_sum(<(double?, String?)>[(1, null)]).parts.single.label, '1');
    });

    test('other words keep their word and take the plural', () {
      expect(_sum(<(double?, String?)>[(1, 'tin')]).parts, <ListAmount>[const ListAmount(1, 'tin')]);
      expect(_sum(<(double?, String?)>[(1, 'tin'), (1, 'tins')]).parts, <ListAmount>[const ListAmount(2, 'tins')]);
      expect(
          _sum(<(double?, String?)>[(1, 'bunch'), (1, 'bunches')]).parts, <ListAmount>[const ListAmount(2, 'bunches')]);
    });

    test('different kinds are kept apart rather than guessed at', () {
      final AmountAccumulator a = _sum(<(double?, String?)>[(2, 'cloves'), (1, 'tbsp'), (3, null)]);

      expect(a.parts.map((ListAmount p) => p.label), <String>['2 cloves', '1 tbsp', '3']);
      expect(describeAmounts(a.parts), '2 cloves + 1 tbsp + 3');
    });

    test('grams and ounces are not converted into each other', () {
      expect(_sum(<(double?, String?)>[(100, 'g'), (4, 'oz')]).parts.map((ListAmount p) => p.label),
          <String>['100 g', '4 oz']);
      expect(_sum(<(double?, String?)>[(8, 'oz'), (8, 'oz')]).parts, <ListAmount>[const ListAmount(1, 'lb')]);
    });

    test('a line with no amount adds nothing, so "salt" never becomes "Salt x3"', () {
      final AmountAccumulator a = _sum(<(double?, String?)>[(null, null), (null, 'pinch'), (0, 'g')]);

      expect(a.hasAmount, isFalse);
      expect(a.parts, isEmpty);
    });

    test('an amount alongside names only still counts', () {
      final AmountAccumulator a = _sum(<(double?, String?)>[(null, null), (2, 'cups')]);

      expect(a.parts, <ListAmount>[const ListAmount(2, 'cups')]);
    });

    test('cups', () {
      expect(_sum(<(double?, String?)>[(1, 'cup'), (0.5, 'cups')]).parts, <ListAmount>[const ListAmount(1.5, 'cups')]);
    });
  });

  group('adding to an Item already on the list', () {
    test('the same kind adds to it', () {
      expect(mergeAmount(6, null, const ListAmount(3)), const ListAmount(9));
      expect(mergeAmount(500, 'g', const ListAmount(1, 'kg')), const ListAmount(1.5, 'kg'));
    });

    test('an Item with no quantity counts as 1', () {
      expect(mergeAmount(null, null, const ListAmount(6)), const ListAmount(7));
      expect(mergeAmount(null, null, const ListAmount(3)), const ListAmount(4));
    });

    test('a different kind cannot be added', () {
      expect(mergeAmount(2, null, const ListAmount(500, 'g')), isNull);
      expect(mergeAmount(1, 'kg', const ListAmount(1, 'l')), isNull);
      expect(mergeAmount(3, 'cloves', const ListAmount(1, 'tbsp')), isNull);
    });
  });

  group('labels', () {
    test('whole and fractional quantities', () {
      expect(const ListAmount(3).label, '3');
      expect(const ListAmount(1.5, 'kg').label, '1.5 kg');
      expect(const ListAmount(0.25, 'cups').label, '0.25 cups');
      expect(const ListAmount(2, 'cloves').label, '2 cloves');
    });
  });
}
