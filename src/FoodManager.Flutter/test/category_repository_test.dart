import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/category_repository.dart';
import 'package:food_manager/services/duplicate_category_name_exception.dart';
import 'package:food_manager/services/list_repository.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  test('getAll returns the global category set with no forced order', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepo = CategoryRepository(listRepository);

    final List<Category> categories = await categoryRepo.getAll();

    expect(categories, isNotEmpty);
    expect(categories.any((Category c) => c.id == kUncategorizedId), isTrue);
  });

  test('add appends the new category id to every existing list\'s categoryOrder', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepo = CategoryRepository(listRepository);
    await listRepository.create('Hardware Store');

    final Category added = await categoryRepo.add(
      Category(id: '', name: 'Camping Gear', isSystemDefault: false, createdAt: DateTime.now().toUtc()),
    );

    final List<ShoppingList> lists = await listRepository.getAllOrdered();
    for (final ShoppingList list in lists) {
      expect(list.categoryOrder, contains(added.id));
    }
  });

  // Bug #8a (2026-09-26 QA pass): creating two categories with the same
  // name (case-insensitive, trimmed) silently succeeded with no warning.
  test('add throws DuplicateCategoryNameException for a case-insensitive, trimmed name match', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepo = CategoryRepository(listRepository);
    await categoryRepo.add(
      Category(id: '', name: 'QA Aisle', isSystemDefault: false, createdAt: DateTime.now().toUtc()),
    );

    await expectLater(
      categoryRepo.add(
        Category(id: '', name: '  qa aisle  ', isSystemDefault: false, createdAt: DateTime.now().toUtc()),
      ),
      throwsA(isA<DuplicateCategoryNameException>()),
    );

    final List<Category> categories = await categoryRepo.getAll();
    expect(categories.where((Category c) => c.name.toLowerCase() == 'qa aisle'), hasLength(1));
  });

  test('deleting a category reassigns its items to Uncategorized across every list, not just one', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepo = CategoryRepository(listRepository);

    final Category custom = await categoryRepo.add(
      Category(id: '', name: 'Camping Gear', isSystemDefault: false, createdAt: DateTime.now().toUtc()),
    );

    final ShoppingList firstList = (await listRepository.getAllOrdered()).first;
    final ShoppingList secondList = await listRepository.create('Hardware Store');
    final ShoppingListRepository firstRepo =
        ShoppingListRepository(listId: firstList.id, listRepository: listRepository);
    final ShoppingListRepository secondRepo =
        ShoppingListRepository(listId: secondList.id, listRepository: listRepository);

    final DateTime now = DateTime.now().toUtc();
    final ShoppingItem firstItem = await firstRepo.add(
      ShoppingItem(id: '', name: 'Crisps', categoryId: custom.id, createdAt: now, updatedAt: now),
    );
    final ShoppingItem secondItem = await secondRepo.add(
      ShoppingItem(id: '', name: 'Nails', categoryId: custom.id, createdAt: now, updatedAt: now),
    );

    await categoryRepo.delete(custom.id);

    final ShoppingItem reassignedFirst =
        (await firstRepo.getAll()).firstWhere((ShoppingItem i) => i.id == firstItem.id);
    final ShoppingItem reassignedSecond =
        (await secondRepo.getAll()).firstWhere((ShoppingItem i) => i.id == secondItem.id);
    expect(reassignedFirst.categoryId, kUncategorizedId);
    expect(reassignedSecond.categoryId, kUncategorizedId);
  });

  test('deleting the Uncategorized category throws', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepo = CategoryRepository(listRepository);

    await expectLater(categoryRepo.delete(kUncategorizedId), throwsStateError);
  });

  test('deleting a non-Uncategorized default category succeeds', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepo = CategoryRepository(listRepository);

    final List<Category> categories = await categoryRepo.getAll();
    final Category defaultCategory =
        categories.firstWhere((Category c) => c.isSystemDefault && c.id != kUncategorizedId);

    await categoryRepo.delete(defaultCategory.id);

    final List<Category> remaining = await categoryRepo.getAll();
    expect(remaining.any((Category c) => c.id == defaultCategory.id), isFalse);
  });

  test('update persists a new name', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepo = CategoryRepository(listRepository);
    final Category added = await categoryRepo.add(
      Category(id: '', name: 'Camping Gear', isSystemDefault: false, createdAt: DateTime.now().toUtc()),
    );

    await categoryRepo.update(added.id, name: 'Snacks & Treats');

    final Category renamed = (await categoryRepo.getAll()).firstWhere((Category c) => c.id == added.id);
    expect(renamed.name, 'Snacks & Treats');
  });

  test('update persists icon and color independently of name', () async {
    final ListRepository listRepository = ListRepository();
    final CategoryRepository categoryRepo = CategoryRepository(listRepository);
    final Category added = await categoryRepo.add(
      Category(id: '', name: 'Camping Gear', isSystemDefault: false, createdAt: DateTime.now().toUtc()),
    );

    await categoryRepo.update(added.id, icon: '🍫', color: 'sunny-lemon');

    final Category updated = (await categoryRepo.getAll()).firstWhere((Category c) => c.id == added.id);
    expect(updated.name, 'Camping Gear');
    expect(updated.icon, '🍫');
    expect(updated.color, 'sunny-lemon');
  });
}
