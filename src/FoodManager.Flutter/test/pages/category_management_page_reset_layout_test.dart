import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/category_management_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

Future<ShoppingList> _seedList(WidgetTester tester, AppServices services) async {
  final ShoppingList? list = await tester.runAsync(() async {
    final List<ShoppingList> lists = await services.listRepository.getAllOrdered();
    return lists.first;
  });
  return list!;
}

double _top(WidgetTester tester, String text) => tester.getTopLeft(find.text(text).first).dy;

void main() {
  setUp(createTempDocumentsDir);

  // Alone in its own file for the same reason as
  // category_management_page_reorder_persist_test.dart — `settleRealIO`
  // after an interaction must not be followed by another test in the file.
  testWidgets('"Reset to Default Market Layout" restores the global category '
      'order and keeps the locked category last', (tester) async {
    // See category_management_page_reorder_persist_test.dart's identical
    // comment on why this needs a tall surface.
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final AppServices services = AppServices();
    final ShoppingList list = await _seedList(tester, services);
    await pumpWithRealIO(
      tester,
      MaterialApp(home: CategoryManagementPage(services: services, list: list)),
    );

    final TestGesture gesture =
        await tester.startGesture(tester.getCenter(find.text('Produce')));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    await gesture.moveBy(const Offset(0, 90));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(_top(tester, 'Dairy'), lessThan(_top(tester, 'Produce')));

    await settleRealIO(tester);

    await tester.tap(find.byKey(const Key('fm-reset-layout-button')));
    await tester.pump();
    await settleRealIO(tester);

    expect(_top(tester, 'Produce'), lessThan(_top(tester, 'Dairy')));
    expect(_top(tester, 'Uncategorized'), greaterThan(_top(tester, 'Household')));
  });
}
