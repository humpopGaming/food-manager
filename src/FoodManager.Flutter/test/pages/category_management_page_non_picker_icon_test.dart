import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/category_management_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  // Issue #44: the picker offers only 12 icons, but a category saved with an
  // icon outside them (the dormant catalog entries) must still render it.
  // Own file: it uses real repository I/O (see test_support.dart).
  testWidgets('a category saved with a non-picker icon still renders it in its row', (tester) async {
    final AppServices services = AppServices();
    late ShoppingList list;
    late String name;
    await tester.runAsync(() async {
      list = (await services.listRepository.getAllOrdered()).first;
      final categories = await services.categoryRepository.getAll();
      name = categories[0].name;
    });
    final String seed = (await tester.runAsync(() => services.categoryRepository.getAll()))![0].id;
    bool saved = false;
    services.categoryRepository.update(seed, icon: '🧽').then((_) => saved = true);
    await settleRealIO(tester);
    expect(saved, isTrue);
    await pumpWithRealIO(
      tester,
      MaterialApp(home: CategoryManagementPage(services: services, list: list)),
    );

    final Finder row = find.ancestor(of: find.text(name), matching: find.byType(Row)).first;
    expect(find.descendant(of: row, matching: find.text('🧽')), findsOneWidget);
  });
}
