import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/category_management_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

double _top(WidgetTester tester, String text) => tester.getTopLeft(find.text(text).first).dy;

void main() {
  setUp(createTempDocumentsDir);

  // Regression: reorder categories, leave Manage Categories, open it again — the order must still be
  // the reordered one. ShoppingListPage keeps passing the SAME `list` object it was given when it was
  // pushed, and ListRepository.setCategoryOrder writes to a freshly deserialised copy, so that object
  // never sees the change. The page therefore has to re-read the order from disk when it loads.
  //
  // Alone in its own file: it drives real file I/O with settleRealIO (see test_support.dart).
  testWidgets('a reorder is still there when Manage Categories is reopened with the same (stale) list object',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final AppServices services = AppServices();
    final ShoppingList staleList = (await tester.runAsync(() async => (await services.listRepository.getAllOrdered()).first))!;

    await pumpWithRealIO(tester, MaterialApp(home: CategoryManagementPage(services: services, list: staleList)));
    expect(_top(tester, 'Produce'), lessThan(_top(tester, 'Dairy')), reason: 'starts Produce above Dairy');

    final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Produce')));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    await gesture.moveBy(const Offset(0, 90));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(_top(tester, 'Dairy'), lessThan(_top(tester, 'Produce')), reason: 'reordered on screen');
    await settleRealIO(tester);

    // Leave the page, then open it again with the SAME list object, as ShoppingListPage does.
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpWithRealIO(tester, MaterialApp(home: CategoryManagementPage(services: services, list: staleList)));

    expect(_top(tester, 'Dairy'), lessThan(_top(tester, 'Produce')), reason: 'reorder must survive reopening');
  });
}
