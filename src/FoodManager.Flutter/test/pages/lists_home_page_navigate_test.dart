import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('single-tapping a list row opens it', (tester) async {
    final AppServices services = AppServices();
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    await tester.tap(find.text('My List'));
    await settleRealIO(tester);
    // Let the push-route transition animation finish before the test ends
    // (ShoppingListPage's own periodic auto-delete timer means we still
    // can't use pumpAndSettle here).
    await tester.pump(const Duration(milliseconds: 400));

    // ShoppingListPage's app bar title is the static "My Lists" string,
    // regardless of which list was opened (STITCH-HANDOVER.md §2.1) — its
    // presence here just proves the tap opened the page at all.
    expect(find.widgetWithText(AppBar, 'My Lists'), findsOneWidget);

    // Tear down the whole tree so every page's dispose() runs (in
    // particular ShoppingListPage's periodic auto-delete-sweep Timer) before
    // the test ends — otherwise flutter_test's teardown invariant checks fail.
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
