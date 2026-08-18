import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/list/item_row.dart' show ItemRowDragGrip;
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('pressing and holding then dragging a row persists a new order', (tester) async {
    final AppServices services = AppServices();
    await tester.runAsync(() => services.listRepository.create('Hardware Store'));
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    expect(find.text('My List'), findsOneWidget);
    expect(find.text('Hardware Store'), findsOneWidget);

    // The drag gesture must start on the row's drag handle icon, not its
    // text — only the handle is wrapped by ReorderableDelayedDragStartListener.
    // "Hardware Store" is the second row (index 1), so its handle is the
    // second ItemRowDragGrip in the tree (FmListRow reuses ItemRow's
    // six-dot grip painter). ReorderableDelayedDragStartListener requires
    // holding briefly before the drag itself is recognized.
    final TestGesture gesture = await tester.startGesture(tester.getCenter(find.byType(ItemRowDragGrip).at(1)));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(0, -200));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(0, -1)); // extra nudge some ReorderableListView builds need to commit the swap
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await settleRealIO(tester);

    final List<ShoppingList> lists = await tester.runAsync(() => services.listRepository.getAllOrdered())
        as List<ShoppingList>;
    expect(lists.first.name, 'Hardware Store');
  });
}
