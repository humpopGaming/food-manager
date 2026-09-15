import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/lists/customize_category_sheet.dart';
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

  // Alone in its own file — commits real repository I/O
  // (`CategoryRepository.update`), which `settleRealIO` at the end lets
  // resolve; per test_support.dart's doc comment, a test using it for an
  // interaction must not be followed by another test in the same file.
  testWidgets('double-tapping a category opens the Customize Category sheet '
      'and Save Category commits name/icon/color', (tester) async {
    // The Customize Category sheet's full body doesn't fit the default
    // 800x600 test surface — taps below the fold fail hit-testing.
    // See `category_management_page_test.dart`'s own precedent.
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 1.0;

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

    expect(find.byType(FmCustomizeCategorySheet), findsOneWidget);

    await tester.enterText(find.byKey(const Key('fm-customize-category-name-field')), 'Fruit & Veg');
    await tester.tap(find.byKey(const Key('fm-customize-category-icon-🍎')));
    await tester.tap(find.byKey(const Key('fm-customize-category-swatch-sunny-lemon')));
    await tester.tap(find.byKey(const Key('fm-customize-category-save')));
    await tester.pumpAndSettle();

    expect(find.text('Fruit & Veg'), findsOneWidget);
    expect(find.text('Produce'), findsNothing);

    await settleRealIO(tester);

    final bool persisted = await tester.runAsync(() async {
      final categories = await services.categoryRepository.getAll();
      return categories.any((c) =>
          c.id == '00000000-0000-0000-0000-000000000000' &&
          c.name == 'Fruit & Veg' &&
          c.icon == '🍎' &&
          c.color == 'sunny-lemon');
    }) as bool;
    expect(persisted, isTrue);
  });
}
