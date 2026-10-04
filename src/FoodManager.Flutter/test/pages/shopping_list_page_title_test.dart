import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  // Bug #55: the app bar previously showed a hardcoded "My Lists" title
  // regardless of which list was open (a stale nav-model decision from
  // 2026-09-15, STITCH-HANDOVER.md §2.1, from back when this page only ever
  // showed one implicit list). Multi-list support (list badges, letter
  // colours) has since made that stale: the app bar must show the active
  // list's own name so the user can tell which list they're viewing.
  testWidgets('shows the active list\'s own name as the app bar title', (tester) async {
    final AppServices services = AppServices();
    final ShoppingList list = await tester.runAsync(() => services.listRepository.create('Lidl Run'))
        as ShoppingList;

    await pumpWithRealIO(
      tester,
      MaterialApp(home: ShoppingListPage(services: services, list: list)),
    );

    expect(find.widgetWithText(AppBar, 'Lidl Run'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'My Lists'), findsNothing);
  });
}
