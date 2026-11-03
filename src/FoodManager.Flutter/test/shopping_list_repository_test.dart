import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/duplicate_item_exception.dart';
import 'package:food_manager/services/list_repository.dart';
import 'package:food_manager/services/shopping_list_repository.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  ShoppingItem buildItem(String name) {
    final DateTime now = DateTime.now().toUtc();
    return ShoppingItem(id: '', name: name, categoryId: 'cat-1', createdAt: now, updatedAt: now);
  }

  Future<ShoppingListRepository> repoForSeededList(ListRepository listRepository) async {
    final ShoppingList seeded = (await listRepository.getAllOrdered()).first;
    return ShoppingListRepository(listId: seeded.id, listRepository: listRepository);
  }

  test('add assigns an id and persists the item', () async {
    final ListRepository listRepository = ListRepository();
    final ShoppingListRepository repo = await repoForSeededList(listRepository);
    final ShoppingItem added = await repo.add(buildItem('Bananas'));

    expect(added.id, isNotEmpty);
    final List<ShoppingItem> all = await repo.getAll();
    expect(all.any((ShoppingItem i) => i.name == 'Bananas'), isTrue);
  });

  test('add capitalises the first letter of the name and trims it', () async {
    final ListRepository listRepository = ListRepository();
    final ShoppingListRepository repo = await repoForSeededList(listRepository);
    final ShoppingItem added = await repo.add(buildItem('  oat milk '));

    expect(added.name, 'Oat milk');
    expect((await repo.getAll()).any((ShoppingItem i) => i.name == 'Oat milk'), isTrue);
  });

  test('add reports a duplicate by its capitalised name', () async {
    final ListRepository listRepository = ListRepository();
    final ShoppingListRepository repo = await repoForSeededList(listRepository);
    await repo.add(buildItem('milk'));

    await expectLater(
      repo.add(buildItem('milk')),
      throwsA(isA<DuplicateItemException>().having((DuplicateItemException e) => e.itemName, 'itemName', 'Milk')),
    );
  });

  test('add throws DuplicateItemException for a case-insensitive name match', () async {
    final ListRepository listRepository = ListRepository();
    final ShoppingListRepository repo = await repoForSeededList(listRepository);
    await repo.add(buildItem('Oat Milk'));

    await expectLater(repo.add(buildItem('oat milk')), throwsA(isA<DuplicateItemException>()));
  });

  test('delete then re-add via undo restores the item with a new id', () async {
    final ListRepository listRepository = ListRepository();
    final ShoppingListRepository repo = await repoForSeededList(listRepository);
    final ShoppingItem added = await repo.add(buildItem('Bread'));
    await repo.delete(added.id);

    final List<ShoppingItem> afterDelete = await repo.getAll();
    expect(afterDelete.any((ShoppingItem i) => i.id == added.id), isFalse);

    final ShoppingItem restored = await repo.add(added);
    expect(restored.id, isNot(equals(added.id)));
    expect(restored.name, 'Bread');
  });

  test('items added to one list do not appear on another list (FR-004)', () async {
    final ListRepository listRepository = ListRepository();
    final ShoppingList firstList = (await listRepository.getAllOrdered()).first;
    final ShoppingList secondList = await listRepository.create('Hardware Store');

    final ShoppingListRepository firstRepo =
        ShoppingListRepository(listId: firstList.id, listRepository: listRepository);
    final ShoppingListRepository secondRepo =
        ShoppingListRepository(listId: secondList.id, listRepository: listRepository);

    await firstRepo.add(buildItem('Milk'));
    await secondRepo.add(buildItem('Hammer'));

    final List<ShoppingItem> firstItems = await firstRepo.getAll();
    final List<ShoppingItem> secondItems = await secondRepo.getAll();

    expect(firstItems.map((ShoppingItem i) => i.name), contains('Milk'));
    expect(firstItems.map((ShoppingItem i) => i.name), isNot(contains('Hammer')));
    expect(secondItems.map((ShoppingItem i) => i.name), contains('Hammer'));
    expect(secondItems.map((ShoppingItem i) => i.name), isNot(contains('Milk')));
  });
}
