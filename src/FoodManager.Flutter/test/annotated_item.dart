import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';

/// An Item carrying everything a shared list must not lose (#127).
ShoppingItem annotatedItem() => ShoppingItem(
      id: 'annotated-1',
      name: 'Milk',
      categoryId: '00000000-0001-0001-0001-000000000000',
      note: 'semi-skimmed',
      isPurchased: true,
      isStruck: true,
      checkedAt: DateTime.utc(2026, 12, 20, 9, 30),
      createdAt: DateTime.utc(2026, 12, 20),
      updatedAt: DateTime.utc(2026, 12, 20),
    );

/// Checks [item], as sent to the server, still carries what [annotatedItem] held.
void expectAnnotations(Map<String, dynamic> item) {
  expect(item['note'], 'semi-skimmed');
  expect(item['isPurchased'], isTrue);
  expect(item['isStruck'], isTrue);
  expect(item['checkedAt'], '2026-12-20T09:30:00.000Z');
}
