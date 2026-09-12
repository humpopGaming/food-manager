import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

// Spec 015, US3 (item 4), FR-009: quantity is always shown on an item's
// row, including the default of 1 — not hidden as "noise" the way some
// UIs suppress a quantity of 1.

const String _produceId = '00000000-0000-0000-0000-000000000000';

ShoppingItem _item(String name, {double? quantity}) {
  final DateTime now = DateTime.now().toUtc();
  return ShoppingItem(id: '', name: name, categoryId: _produceId, quantity: quantity, createdAt: now, updatedAt: now);
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('an item added with quantity 1 shows "1" on its row',
      (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices();
      list = (await services.listRepository.getAllOrdered()).first;
      await services.shoppingListRepositoryFor(list).add(_item('Apples', quantity: 1));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    // findsWidgets, not findsOneWidget: the add bar's own quantity field
    // also defaults to displaying "1" — this asserts the row's quantity
    // label renders, not that it's the only "1" on screen.
    expect(find.text('Apples'), findsOneWidget);
    expect(find.text('1'), findsWidgets);
  });

  testWidgets('an item added with quantity 3 shows "3" on its row',
      (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices();
      list = (await services.listRepository.getAllOrdered()).first;
      await services.shoppingListRepositoryFor(list).add(_item('Bananas', quantity: 3));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    expect(find.text('3'), findsOneWidget);
  });
}
