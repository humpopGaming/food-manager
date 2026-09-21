import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  // Nav-model decision (2026-09-15, STITCH-HANDOVER.md §2.1): the app bar
  // title is the literal static string "My Lists" (matching Stitch exactly),
  // not this list's own name — the "My Lists" bottom-nav tab (RootShellPage)
  // is how a user returns to Lists Home instead of a per-list back arrow.
  testWidgets('shows the static "My Lists" app bar title', (tester) async {
    final AppServices services = AppServices();
    final ShoppingList list = await tester.runAsync(() => services.listRepository.create('Hardware Store'))
        as ShoppingList;

    await pumpWithRealIO(
      tester,
      MaterialApp(home: ShoppingListPage(services: services, list: list)),
    );

    expect(find.widgetWithText(AppBar, 'My Lists'), findsOneWidget);
  });
}
