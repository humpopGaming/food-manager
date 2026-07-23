import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';

void main() {
  ShoppingItem buildItem(String name) {
    final DateTime now = DateTime.now().toUtc();
    return ShoppingItem(id: 'item-1', name: name, categoryId: 'cat-1', createdAt: now, updatedAt: now);
  }

  test('fromJson/toJson round-trips all fields', () {
    final DateTime now = DateTime.now().toUtc();
    final ShoppingList list = ShoppingList(
      id: 'list-1',
      name: 'Weekly Groceries',
      displayOrder: 2,
      categoryOrder: <String>['cat-1', 'cat-2'],
      items: <ShoppingItem>[buildItem('Milk')],
      householdId: 'household-1',
      ownerDeviceId: 'device-1',
      createdAt: now,
      updatedAt: now,
    );

    final ShoppingList roundTripped = ShoppingList.fromJson(list.toJson());

    expect(roundTripped.id, 'list-1');
    expect(roundTripped.name, 'Weekly Groceries');
    expect(roundTripped.displayOrder, 2);
    expect(roundTripped.categoryOrder, <String>['cat-1', 'cat-2']);
    expect(roundTripped.items, hasLength(1));
    expect(roundTripped.items.single.name, 'Milk');
    expect(roundTripped.householdId, 'household-1');
    expect(roundTripped.ownerDeviceId, 'device-1');
  });

  test('fromJson defaults null householdId/ownerDeviceId for a local-only list', () {
    final DateTime now = DateTime.now().toUtc();
    final ShoppingList list = ShoppingList(
      id: 'list-2',
      name: 'My List',
      displayOrder: 0,
      categoryOrder: <String>[],
      items: <ShoppingItem>[],
      createdAt: now,
      updatedAt: now,
    );

    final ShoppingList roundTripped = ShoppingList.fromJson(list.toJson());

    expect(roundTripped.householdId, isNull);
    expect(roundTripped.ownerDeviceId, isNull);
  });

  test('validateListName rejects empty and whitespace-only names', () {
    expect(() => validateListName(''), throwsArgumentError);
    expect(() => validateListName('   '), throwsArgumentError);
  });

  test('validateListName trims and accepts a non-empty name', () {
    expect(validateListName('  Hardware Store  '), 'Hardware Store');
  });

  test('isOwnedByDevice is true for an unshared list regardless of device', () {
    final DateTime now = DateTime.now().toUtc();
    final ShoppingList list = ShoppingList(
      id: 'list-1',
      name: 'My List',
      displayOrder: 0,
      categoryOrder: <String>[],
      items: <ShoppingItem>[],
      createdAt: now,
      updatedAt: now,
    );

    expect(list.isOwnedByDevice('any-device'), isTrue);
  });

  test('isOwnedByDevice is true only for the sharing device once a list is shared', () {
    final DateTime now = DateTime.now().toUtc();
    final ShoppingList list = ShoppingList(
      id: 'list-1',
      name: 'Shared List',
      displayOrder: 0,
      categoryOrder: <String>[],
      items: <ShoppingItem>[],
      householdId: 'household-1',
      ownerDeviceId: 'owner-device',
      createdAt: now,
      updatedAt: now,
    );

    expect(list.isOwnedByDevice('owner-device'), isTrue);
    expect(list.isOwnedByDevice('some-other-device'), isFalse);
  });
}
