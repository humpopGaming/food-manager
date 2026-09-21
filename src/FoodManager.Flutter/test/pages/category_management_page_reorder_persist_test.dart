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

  // This test reads persisted repository state after the gesture via real
  // I/O (`settleRealIO`), so it is deliberately alone in its own file — see
  // test_support.dart's doc comment on why an interaction that needs real
  // I/O afterward should not be followed by another test in the same file.
  testWidgets(
      'long-press-dragging a category reorders _categories and persists '
      'via ListRepository.setCategoryOrder', (tester) async {
    // The fixed chrome above the reorderable list (sub-nav, info banner, add
    // -category card, aisle-sequence header) plus this round's taller
    // Stitch-styled cards leave little viewport on the default 800x600 test
    // surface — a tall surface ensures both rows this test checks are laid
    // out (same reasoning as category_management_page_test.dart's "locked
    // row" group).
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

    expect(_top(tester, 'Produce'), lessThan(_top(tester, 'Dairy')));

    final TestGesture gesture =
        await tester.startGesture(tester.getCenter(find.text('Produce')));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    // Drag Produce (index 0) down past Dairy (index 1).
    await gesture.moveBy(const Offset(0, 90));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(_top(tester, 'Dairy'), lessThan(_top(tester, 'Produce')));

    await settleRealIO(tester);

    final ShoppingList reloaded =
        (await tester.runAsync(() => services.listRepository.getById(list.id)))!;
    final int produceIndex = reloaded.categoryOrder.indexOf('00000000-0000-0000-0000-000000000000');
    final int dairyIndex = reloaded.categoryOrder.indexOf('00000000-0001-0001-0001-000000000000');
    expect(dairyIndex, lessThan(produceIndex));
  });
}
