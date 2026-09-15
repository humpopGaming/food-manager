import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

// Spec 015, US1 (item 1): reordering categories in Manage Categories was not
// reflected on the shopping list on return — `shopping_list_page.dart` read
// `widget.list.categoryOrder` (a snapshot taken when the page was pushed)
// instead of re-fetching the list's own persisted order.

const String _produceId = '00000000-0000-0000-0000-000000000000';
const String _dairyId = '00000000-0001-0001-0001-000000000000';
const String _bakeryId = '00000000-0002-0002-0002-000000000000';

ShoppingItem _item(String name, String categoryId) {
  final DateTime now = DateTime.now().toUtc();
  return ShoppingItem(id: '', name: name, categoryId: categoryId, createdAt: now, updatedAt: now);
}

// `.first`: while a row is mid-drag its text exists twice in the tree — an
// invisible in-list slot plus the floating drag-proxy layer (spec 010
// visual-regression fix) — see the identical comment in
// shopping_list_page_reorder_test.dart's `_top`.
double _top(WidgetTester tester, String text) => tester.getTopLeft(find.text(text).first).dy;

void main() {
  setUp(createTempDocumentsDir);

  // Uses settleRealIO twice (navigation, then the drag's persisted write +
  // pop) — per test_support.dart's doc comment, an interaction needing real
  // I/O afterward should not be followed by another test in the same file,
  // so this file has exactly one test.
  testWidgets(
      'reordering categories in Manage Categories is reflected on the '
      'shopping list immediately on return, with no restart', (tester) async {
    // Manage Categories' fixed chrome (sub-nav, info banner, add-category
    // card, aisle-sequence header) above its reorderable list plus this
    // round's taller Stitch-styled cards (STITCH-HANDOVER.md §9/§10) leave
    // little viewport on the default 800x600 test surface for more than the
    // first row — a tall surface ensures every row this test checks is laid
    // out on both screens.
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      services = AppServices();
      list = (await services.listRepository.getAllOrdered()).first;
      final repo = services.shoppingListRepositoryFor(list);
      await repo.add(_item('Apples', _produceId));
      await repo.add(_item('Milk', _dairyId));
      await repo.add(_item('Bread', _bakeryId));
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    // ShoppingListPage's own category headers and Manage Categories' rows
    // are both title case (STITCH-HANDOVER.md §2.3/§9-10).
    expect(_top(tester, 'Produce'), lessThan(_top(tester, 'Dairy')));
    expect(_top(tester, 'Dairy'), lessThan(_top(tester, 'Bakery')));

    // Open the overflow menu (pure UI, no real I/O) and navigate to Manage
    // Categories — the pushed page's initState does real I/O, so the
    // navigation needs settleRealIO, not a plain pumpAndSettle (which hangs
    // forever on a Future started in flutter_test's fake-time zone).
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage Categories'));
    await tester.pump(const Duration(milliseconds: 300)); // sheet exit -> onTap -> push -> initState()
    await settleRealIO(tester);

    expect(find.text('Manage Categories'), findsOneWidget);

    // Drag Produce (index 0) down past Dairy and Bakery, to the bottom.
    final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Produce')));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    final double dy = _top(tester, 'Bakery') - _top(tester, 'Produce') + 10;
    await gesture.moveBy(Offset(0, dy));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(_top(tester, 'Dairy'), lessThan(_top(tester, 'Produce')));

    // Let the reorder's persisted write (ListRepository.setCategoryOrder,
    // fire-and-forget from CategoryManagementPage) actually land before
    // popping back.
    await settleRealIO(tester);

    // Back to the shopping list — this pop is where the stale-read bug
    // showed up: `shopping_list_page.dart` must re-fetch this list's own
    // `categoryOrder` (not trust the `widget.list` snapshot) once it
    // regains focus. `_load()` here chains six sequential repository reads
    // (one more than most pages, plus the new getById), so it needs more
    // settle cycles than the default budget to reliably resolve.
    await tester.tap(find.text('Done'));
    await tester.pump(const Duration(milliseconds: 300)); // pop transition
    await settleRealIO(tester, cycles: 60);

    expect(find.text('Produce'), findsOneWidget);
    expect(_top(tester, 'Dairy'), lessThan(_top(tester, 'Bakery')));
    expect(_top(tester, 'Bakery'), lessThan(_top(tester, 'Produce')));
  });
}
