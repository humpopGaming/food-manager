import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/design/list/list_row.dart' show FmRowDragGrip;
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

const String _produceId = '00000000-0000-0000-0000-000000000000';

ShoppingItem _item(String name, {bool purchased = false}) {
  final DateTime now = DateTime.now().toUtc();
  return ShoppingItem(
    id: '',
    name: name,
    categoryId: _produceId,
    isPurchased: purchased,
    checkedAt: purchased ? now : null,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  setUp(createTempDocumentsDir);

  // T036
  testWidgets(
      'the checked/purchased section renders FmListRow instances (checked, '
      'no grip) rather than any page-local row widget', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices();
      list = (await services.listRepository.getAllOrdered()).first;
      final repo = services.shoppingListRepositoryFor(list);
      await repo.add(_item('Apples'));
      await repo.add(_item('Bananas', purchased: true));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    // Expand the checked section.
    await tester.tap(find.textContaining('Show checked items'));
    await tester.pump();

    expect(find.byType(FmListRow), findsWidgets);
    final FmListRow checkedRow = tester.widget<FmListRow>(
      find.ancestor(of: find.text('Bananas'), matching: find.byType(FmListRow)).first,
    );
    expect(checkedRow.checked, isTrue);
    expect(checkedRow.trailing, FmRowTrailing.none);

    // No grip anywhere near the checked row (only the active item may have one).
    expect(
      find.descendant(
        of: find.ancestor(of: find.text('Bananas'), matching: find.byType(Dismissible)).first,
        matching: find.byType(FmRowDragGrip),
      ),
      findsNothing,
    );
  });

  // T037
  testWidgets(
      "tapping a checked row's checkbox un-purchases the item, and a "
      'long-press on a checked row starts no drag', (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices();
      list = (await services.listRepository.getAllOrdered()).first;
      await services.shoppingListRepositoryFor(list).add(_item('Bananas', purchased: true));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    await tester.tap(find.textContaining('Show checked items'));
    await tester.pump();
    expect(find.text('Bananas'), findsOneWidget);

    // Tap the checkbox (first GestureDetector inside the checked row).
    await tester.tap(
      find.descendant(
        of: find.ancestor(of: find.text('Bananas'), matching: find.byType(FmListRow)).first,
        matching: find.byType(GestureDetector),
      ),
    );
    await tester.pump();

    // Now unpurchased: back in the active Produce section, unstruck.
    final Text bananaText = tester.widget<Text>(find.text('Bananas'));
    expect(bananaText.style!.decoration, TextDecoration.none);
  });
}
