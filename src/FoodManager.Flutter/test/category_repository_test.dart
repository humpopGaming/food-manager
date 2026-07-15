import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/services/category_repository.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  test('deleting a category reassigns its items to Uncategorized', () async {
    final ShoppingListRepository shoppingListRepo = ShoppingListRepository();
    final CategoryRepository categoryRepo = CategoryRepository(shoppingListRepo);

    final Category custom = await categoryRepo.add(
      Category(id: '', name: 'Snacks', displayOrder: 0, isSystemDefault: false, createdAt: DateTime.now().toUtc()),
    );
    final DateTime now = DateTime.now().toUtc();
    final ShoppingItem item = await shoppingListRepo.add(
      ShoppingItem(id: '', name: 'Crisps', categoryId: custom.id, createdAt: now, updatedAt: now),
    );

    await categoryRepo.delete(custom.id);

    final List<ShoppingItem> items = await shoppingListRepo.getAll();
    final ShoppingItem reassigned = items.firstWhere((ShoppingItem i) => i.id == item.id);
    expect(reassigned.categoryId, kUncategorizedId);
  });

  test('deleting the Uncategorized category throws', () async {
    final ShoppingListRepository shoppingListRepo = ShoppingListRepository();
    final CategoryRepository categoryRepo = CategoryRepository(shoppingListRepo);

    await expectLater(categoryRepo.delete(kUncategorizedId), throwsStateError);
  });

  test('deleting a non-Uncategorized default category succeeds', () async {
    final ShoppingListRepository shoppingListRepo = ShoppingListRepository();
    final CategoryRepository categoryRepo = CategoryRepository(shoppingListRepo);

    final List<Category> categories = await categoryRepo.getAllOrdered();
    final Category defaultCategory =
        categories.firstWhere((Category c) => c.isSystemDefault && c.id != kUncategorizedId);

    await categoryRepo.delete(defaultCategory.id);

    final List<Category> remaining = await categoryRepo.getAllOrdered();
    expect(remaining.any((Category c) => c.id == defaultCategory.id), isFalse);
  });

  test('reorder persists the new display order', () async {
    final ShoppingListRepository shoppingListRepo = ShoppingListRepository();
    final CategoryRepository categoryRepo = CategoryRepository(shoppingListRepo);

    final Category a = await categoryRepo.add(
      Category(id: '', name: 'A', displayOrder: 0, isSystemDefault: false, createdAt: DateTime.now().toUtc()),
    );
    final Category b = await categoryRepo.add(
      Category(id: '', name: 'B', displayOrder: 0, isSystemDefault: false, createdAt: DateTime.now().toUtc()),
    );

    await categoryRepo.reorder(<String>[b.id, a.id]);

    final List<Category> reordered = await categoryRepo.getAllOrdered();
    final int bIndex = reordered.indexWhere((Category c) => c.id == b.id);
    final int aIndex = reordered.indexWhere((Category c) => c.id == a.id);
    expect(bIndex, lessThan(aIndex));
  });
}
