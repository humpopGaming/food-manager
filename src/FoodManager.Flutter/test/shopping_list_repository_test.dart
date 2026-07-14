import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/services/duplicate_item_exception.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  ShoppingItem buildItem(String name) {
    final DateTime now = DateTime.now().toUtc();
    return ShoppingItem(id: '', name: name, categoryId: 'cat-1', createdAt: now, updatedAt: now);
  }

  test('add assigns an id and persists the item', () async {
    final ShoppingListRepository repo = ShoppingListRepository();
    final ShoppingItem added = await repo.add(buildItem('Bananas'));

    expect(added.id, isNotEmpty);
    final List<ShoppingItem> all = await repo.getAll();
    expect(all.any((ShoppingItem i) => i.name == 'Bananas'), isTrue);
  });

  test('add throws DuplicateItemException for a case-insensitive name match', () async {
    final ShoppingListRepository repo = ShoppingListRepository();
    await repo.add(buildItem('Oat Milk'));

    await expectLater(repo.add(buildItem('oat milk')), throwsA(isA<DuplicateItemException>()));
  });

  test('delete then re-add via undo restores the item with a new id', () async {
    final ShoppingListRepository repo = ShoppingListRepository();
    final ShoppingItem added = await repo.add(buildItem('Bread'));
    await repo.delete(added.id);

    final List<ShoppingItem> afterDelete = await repo.getAll();
    expect(afterDelete.any((ShoppingItem i) => i.id == added.id), isFalse);

    final ShoppingItem restored = await repo.add(added);
    expect(restored.id, isNot(equals(added.id)));
    expect(restored.name, 'Bread');
  });
}
