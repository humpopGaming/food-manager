import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/lists/edit_category_sheet.dart';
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

  // Alone in its own file — the rename commits via real repository I/O
  // (`CategoryRepository.rename`), which `settleRealIO` at the end lets
  // resolve; per test_support.dart's doc comment, a test using it for an
  // interaction must not be followed by another test in the same file.
  testWidgets('double-tapping a category name opens the edit-category sheet '
      'and commits a rename', (tester) async {
    final AppServices services = AppServices();
    final ShoppingList list = await _seedList(tester, services);
    await pumpWithRealIO(
      tester,
      MaterialApp(home: CategoryManagementPage(services: services, list: list)),
    );

    await tester.tap(find.text('Produce'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Produce'));
    await tester.pumpAndSettle();

    expect(find.byType(FmEditCategorySheet), findsOneWidget);

    await tester.enterText(find.byKey(const Key('fm-edit-category-name-field')), 'Fruit & Veg');
    await tester.tap(find.byKey(const Key('fm-bottom-sheet-done')));
    await tester.pumpAndSettle();

    expect(find.text('Fruit & Veg'), findsOneWidget);
    expect(find.text('Produce'), findsNothing);

    await settleRealIO(tester);

    final ShoppingList reloaded =
        (await tester.runAsync(() => services.listRepository.getById(list.id)))!;
    final bool persisted = await tester.runAsync(() async {
      final categories = await services.categoryRepository.getAll();
      return categories.any((c) => c.id == '00000000-0000-0000-0000-000000000000' && c.name == 'Fruit & Veg');
    }) as bool;
    expect(persisted, isTrue);
    expect(reloaded.id, list.id); // sanity: same list, no navigation happened
  });
}
