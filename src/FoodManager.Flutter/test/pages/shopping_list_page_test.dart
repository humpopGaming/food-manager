import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

ShoppingItem _item(String name) {
  final DateTime now = DateTime.now().toUtc();
  return ShoppingItem(
    id: '',
    name: name,
    categoryId: '00000000-0000-0000-0000-000000000000', // "Produce" — a real seeded category
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('shows only the items belonging to the list it was constructed with', (tester) async {
    final AppServices services = AppServices();
    late final ShoppingList secondList;

    await tester.runAsync(() async {
      // Create the second list *before* reading the full list (rather than
      // after) — the reverse order has proven unreliable in this
      // environment for a `testWidgets` test mixing a JsonStore read with a
      // subsequent write in the same real-I/O excursion.
      secondList = await services.listRepository.create('Hardware Store');
      final ShoppingList firstList =
          (await services.listRepository.getAllOrdered()).firstWhere((l) => l.id != secondList.id);
      await services.shoppingListRepositoryFor(firstList).add(_item('Milk'));
      await services.shoppingListRepositoryFor(secondList).add(_item('Hammer'));
      await tester.pumpWidget(MaterialApp(home: ShoppingListPage(services: services, list: secondList)));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pump();
    await settleRealIO(tester);

    expect(find.text('Hammer'), findsOneWidget);
    expect(find.text('Milk'), findsNothing);
  });
}
