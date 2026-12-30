import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

/// #167: Undo after a delete, when an Item with the same name is already back on the list, says so
/// instead of throwing. One test per file (settleRealIO, test_support.dart).
void main() {
  late Directory documents;
  setUp(() async => documents = await createTempDocumentsDir());

  testWidgets('undo says the item is already on the list, and reports nothing', (tester) async {
    final AppServices services = AppServices();
    late final ShoppingList list;
    ShoppingItem milk() {
      final DateTime now = DateTime.now().toUtc();
      return ShoppingItem(id: '', name: 'Milk', categoryId: 'other', createdAt: now, updatedAt: now);
    }

    await tester.runAsync(() async {
      list = await services.listRepository.create('Hardware Store');
      await services.shoppingListRepositoryFor(list).add(milk());
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));
    await settleRealIO(tester);

    await tester.drag(find.text('Milk'), const Offset(-600, 0));
    // Wait for the delete to be saved: writing again before then would wait on it for ever.
    await settleRealIOUntil(
        tester, () => !File('${documents.path}/lists.json').readAsStringSync().contains('"Milk"'));
    // The same name arrives again (typed, or synced onto a shared list) before Undo is tapped.
    await tester.runAsync(() => services.shoppingListRepositoryFor(list).add(milk()));

    await tester.tap(find.text('UNDO'));
    await settleRealIO(tester, cycles: 10);

    expect(tester.takeException(), isNull);
    expect(find.text('"Milk" is already on your list'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // let the toast and undo timers finish
  });
}
