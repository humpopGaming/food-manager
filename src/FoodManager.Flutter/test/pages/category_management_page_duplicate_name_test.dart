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

void main() {
  setUp(createTempDocumentsDir);

  // Bug #8a (2026-09-26 QA pass): creating a category with a name matching
  // an existing one (here, the default "Dairy", case/whitespace varied)
  // used to succeed silently with no warning. Alone in its own file per
  // this page's other tests' convention: `settleRealIO` after an
  // interaction must not be followed by another test in the same file.
  testWidgets('creating a category whose name already exists shows an error and does not create it',
      (tester) async {
    final AppServices services = AppServices();
    final ShoppingList list = await _seedList(tester, services);
    await pumpWithRealIO(
      tester,
      MaterialApp(home: CategoryManagementPage(services: services, list: list)),
    );

    expect(find.text('Dairy'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('fm-category-name-input')), '  dairy  ');
    await tester.pump();
    await tester.tap(find.byKey(const Key('fm-add-category-button')));
    await settleRealIO(tester);

    expect(find.text('"Dairy" already exists'), findsOneWidget);
    expect(find.text('Dairy'), findsOneWidget);
  });
}
