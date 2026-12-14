import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/list_repository.dart';

import 'test_support.dart';

ShoppingItem _item(String id, {required bool isPurchased}) {
  final DateTime now = DateTime.now().toUtc();
  return ShoppingItem(
    id: id,
    name: 'Item $id',
    categoryId: 'cat-1',
    isPurchased: isPurchased,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  test('getAllOrdered returns the seeded fresh-install default list', () async {
    final ListRepository repo = ListRepository();
    final List<ShoppingList> lists = await repo.getAllOrdered();

    expect(lists, hasLength(1));
    expect(lists.single.name, 'My List');
    expect(lists.single.items, isEmpty);
  });

  test('create rejects an empty or whitespace-only name', () async {
    final ListRepository repo = ListRepository();
    await expectLater(repo.create(''), throwsArgumentError);
    await expectLater(repo.create('   '), throwsArgumentError);
  });

  test('create assigns a fresh id, appends after existing displayOrder, and seeds categoryOrder', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList created = await repo.create('Hardware Store');

    expect(created.id, isNotEmpty);
    expect(created.displayOrder, 1); // after the seeded "My List" at 0
    expect(created.items, isEmpty);
    expect(created.categoryOrder, isNotEmpty);
    expect(created.householdId, isNull);
    expect(created.ownerDeviceId, isNull);

    final List<ShoppingList> all = await repo.getAllOrdered();
    expect(all.map((ShoppingList l) => l.name), containsAll(<String>['My List', 'Hardware Store']));
  });

  test('getById returns the matching list and throws for an unknown id', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList created = await repo.create('Hardware Store');

    final ShoppingList found = await repo.getById(created.id);
    expect(found.name, 'Hardware Store');

    await expectLater(repo.getById('does-not-exist'), throwsStateError);
  });

  test('saveOrder persists a new Lists Home display order', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList second = await repo.create('Hardware Store');
    final List<ShoppingList> before = await repo.getAllOrdered();
    final String firstId = before.first.id;

    await repo.saveOrder(<String>[second.id, firstId]);

    final List<ShoppingList> after = await repo.getAllOrdered();
    expect(after.first.id, second.id);
    expect(after.last.id, firstId);
  });

  test('appendCategoryToAllLists adds the new id to every list and is a no-op if already present', () async {
    final ListRepository repo = ListRepository();
    await repo.create('Hardware Store');

    await repo.appendCategoryToAllLists('new-category-id');
    List<ShoppingList> lists = await repo.getAllOrdered();
    for (final ShoppingList l in lists) {
      expect(l.categoryOrder, contains('new-category-id'));
    }
    final int countBefore = lists.first.categoryOrder.where((String id) => id == 'new-category-id').length;

    await repo.appendCategoryToAllLists('new-category-id');
    lists = await repo.getAllOrdered();
    final int countAfter = lists.first.categoryOrder.where((String id) => id == 'new-category-id').length;
    expect(countAfter, countBefore);
  });

  test('rename rejects an empty or whitespace-only name', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList seeded = (await repo.getAllOrdered()).first;

    await expectLater(repo.rename(seeded.id, ''), throwsArgumentError);
    await expectLater(repo.rename(seeded.id, '   '), throwsArgumentError);
  });

  test('rename persists the trimmed name and bumps updatedAt', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList seeded = (await repo.getAllOrdered()).first;
    final DateTime beforeUpdate = seeded.updatedAt;

    await repo.rename(seeded.id, '  Hardware Store  ');

    final ShoppingList renamed = await repo.getById(seeded.id);
    expect(renamed.name, 'Hardware Store');
    expect(renamed.updatedAt.isAfter(beforeUpdate), isTrue);
  });

  test('updateAppearance persists badge colours independently of name', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList seeded = (await repo.getAllOrdered()).first;
    final DateTime beforeUpdate = seeded.updatedAt;

    await repo.updateAppearance(seeded.id, color: 'sky-blue', textColor: 'citrus-amber', outlineColor: 'coral');

    final ShoppingList updated = await repo.getById(seeded.id);
    expect(updated.name, seeded.name);
    expect(updated.color, 'sky-blue');
    expect(updated.textColor, 'citrus-amber');
    expect(updated.outlineColor, 'coral');
    expect(updated.updatedAt.isAfter(beforeUpdate), isTrue);
  });

  test('updateAppearance with null text/outline colours clears them back to auto/none', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList seeded = (await repo.getAllOrdered()).first;
    await repo.updateAppearance(seeded.id, color: 'coral', textColor: 'sky-blue', outlineColor: 'coral');

    await repo.updateAppearance(seeded.id, color: 'coral');

    final ShoppingList updated = await repo.getById(seeded.id);
    expect(updated.textColor, isNull);
    expect(updated.outlineColor, isNull);
  });

  test('delete permanently removes the list and its items, leaving others untouched', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList first = (await repo.getAllOrdered()).first;
    final ShoppingList second = await repo.create('Hardware Store');

    await repo.delete(second.id);

    final List<ShoppingList> remaining = await repo.getAllOrdered();
    expect(remaining.map((ShoppingList l) => l.id), <String>[first.id]);
  });

  test('restore re-inserts a previously deleted list as-is (undo)', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList second = await repo.create('Hardware Store');
    await repo.delete(second.id);
    expect((await repo.getAllOrdered()).any((ShoppingList l) => l.id == second.id), isFalse);

    await repo.restore(second);

    final ShoppingList restored = await repo.getById(second.id);
    expect(restored.name, 'Hardware Store');
  });

  test('applyRemoteDelete removes whichever list is shared under the given householdId', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList shared = await repo.create('Hardware Store');
    await repo.setHouseholdId(shared.id, 'household-1', 'device-1');

    await repo.applyRemoteDelete('household-1');

    final List<ShoppingList> remaining = await repo.getAllOrdered();
    expect(remaining.any((ShoppingList l) => l.id == shared.id), isFalse);
  });

  test('applyRemoteDelete is a no-op if no local list is shared under that householdId', () async {
    final ListRepository repo = ListRepository();
    final List<ShoppingList> before = await repo.getAllOrdered();

    await repo.applyRemoteDelete('unknown-household');

    final List<ShoppingList> after = await repo.getAllOrdered();
    expect(after.map((ShoppingList l) => l.id), before.map((ShoppingList l) => l.id));
  });

  test('applyRemoteRename updates whichever list is shared under the given householdId', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList shared = await repo.create('Hardware Store');
    await repo.setHouseholdId(shared.id, 'household-1', 'device-1');

    await repo.applyRemoteRename('household-1', 'Renamed Remotely');

    final ShoppingList updated = await repo.getById(shared.id);
    expect(updated.name, 'Renamed Remotely');
  });

  test('setCategoryOrder persists a full replacement of one list\'s categoryOrder only', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList first = (await repo.getAllOrdered()).first;
    final ShoppingList second = await repo.create('Hardware Store');
    final List<String> newOrder = <String>['cat-z', 'cat-a'];

    await repo.setCategoryOrder(second.id, newOrder);

    final ShoppingList updatedSecond = await repo.getById(second.id);
    expect(updatedSecond.categoryOrder, newOrder);

    final ShoppingList untouchedFirst = await repo.getById(first.id);
    expect(untouchedFirst.categoryOrder, isNot(newOrder));
  });

  test('duplicate "whole" copies every item and the categoryOrder, naming the copy "<name> copy"', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList source = await repo.create('Groceries');
    await repo.setCategoryOrder(source.id, <String>['cat-a', 'cat-b']);
    await repo.updateItems(source.id, (List<ShoppingItem> items) async {
      items.addAll(<ShoppingItem>[_item('i1', isPurchased: false), _item('i2', isPurchased: true)]);
      return null;
    });

    final ShoppingList copy = await repo.duplicate(source.id, DuplicateListMode.whole);

    expect(copy.name, 'Groceries copy');
    expect(copy.id, isNot(source.id));
    expect(copy.categoryOrder, <String>['cat-a', 'cat-b']);
    expect(copy.items.map((ShoppingItem i) => i.name), <String>['Item i1', 'Item i2']);
    expect(copy.items.map((ShoppingItem i) => i.id), isNot(containsAll(<String>['i1', 'i2'])));
    expect(copy.householdId, isNull);
    expect(copy.ownerDeviceId, isNull);
  });

  test('duplicate "unpurchased"/"purchased" filter items by purchase state', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList source = await repo.create('Groceries');
    await repo.updateItems(source.id, (List<ShoppingItem> items) async {
      items.addAll(<ShoppingItem>[_item('i1', isPurchased: false), _item('i2', isPurchased: true)]);
      return null;
    });

    final ShoppingList unpurchasedCopy = await repo.duplicate(source.id, DuplicateListMode.unpurchased);
    expect(unpurchasedCopy.items.map((ShoppingItem i) => i.name), <String>['Item i1']);

    final ShoppingList purchasedCopy = await repo.duplicate(source.id, DuplicateListMode.purchased);
    expect(purchasedCopy.items.map((ShoppingItem i) => i.name), <String>['Item i2']);
  });

  test('duplicate "empty" produces a copy with no items but keeps the categoryOrder', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList source = await repo.create('Groceries');
    await repo.updateItems(source.id, (List<ShoppingItem> items) async {
      items.add(_item('i1', isPurchased: false));
      return null;
    });

    final ShoppingList copy = await repo.duplicate(source.id, DuplicateListMode.empty);

    expect(copy.items, isEmpty);
    expect(copy.categoryOrder, source.categoryOrder);
  });

  test('duplicate never inherits sharing state, even from a shared source list', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList source = await repo.create('Groceries');
    await repo.setHouseholdId(source.id, 'household-1', 'device-1');

    final ShoppingList copy = await repo.duplicate(source.id, DuplicateListMode.whole);

    expect(copy.householdId, isNull);
    expect(copy.ownerDeviceId, isNull);
  });

  test('editing the duplicate afterward does not affect the source, or vice versa', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList source = await repo.create('Groceries');
    await repo.updateItems(source.id, (List<ShoppingItem> items) async {
      items.add(_item('i1', isPurchased: false));
      return null;
    });

    final ShoppingList copy = await repo.duplicate(source.id, DuplicateListMode.whole);
    await repo.rename(copy.id, 'Groceries copy renamed');

    final ShoppingList untouchedSource = await repo.getById(source.id);
    expect(untouchedSource.name, 'Groceries');
  });

  test('setHouseholdId persists sharing state for one list only', () async {
    final ListRepository repo = ListRepository();
    final ShoppingList second = await repo.create('Hardware Store');

    await repo.setHouseholdId(second.id, 'household-1', 'device-1');

    final ShoppingList updated = await repo.getById(second.id);
    expect(updated.householdId, 'household-1');
    expect(updated.ownerDeviceId, 'device-1');

    final List<ShoppingList> all = await repo.getAllOrdered();
    final ShoppingList untouched = all.firstWhere((ShoppingList l) => l.id != second.id);
    expect(untouched.householdId, isNull);
  });

  // Open-testing feedback: someone with a single list who connects Alexa from Settings should not
  // be asked which list to use — there is only one answer. With two or more lists we still ask.
  group('onlyList', () {
    test('returns the list when there is exactly one', () async {
      final ListRepository repo = ListRepository();
      final ShoppingList? only = await repo.onlyList();
      expect(only?.name, 'My List');
    });

    test('returns null when there are two or more lists', () async {
      final ListRepository repo = ListRepository();
      await repo.create('Asda');
      expect(await repo.onlyList(), isNull);
    });

    test('returns null when there are no lists', () async {
      final ListRepository repo = ListRepository();
      final ShoppingList only = (await repo.getAllOrdered()).single;
      await repo.delete(only.id);
      expect(await repo.onlyList(), isNull);
    });
  });
}
