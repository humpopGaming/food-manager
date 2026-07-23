import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  testWidgets("shows the list's own name as the app bar title", (tester) async {
    final AppServices services = AppServices();
    final ShoppingList list = await tester.runAsync(() => services.listRepository.create('Hardware Store'))
        as ShoppingList;

    await pumpWithRealIO(
      tester,
      MaterialApp(home: ShoppingListPage(services: services, list: list)),
    );

    expect(find.widgetWithText(AppBar, 'Hardware Store'), findsOneWidget);
  });
}
