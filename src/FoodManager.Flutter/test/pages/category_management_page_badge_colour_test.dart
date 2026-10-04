import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/tokens/category_swatches.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/category_management_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  // Issue #45: the picker was capped at 6 swatches, so a saved colour id can
  // name a removed swatch. Own file: it uses real repository I/O (see
  // test_support.dart's note on `runAsync`).
  testWidgets('badge: removed saved colour id renders the default swatch; '
      'no saved colour keeps the cycling decorative colour', (tester) async {
    final AppServices services = AppServices();
    late ShoppingList list;
    late List<String> names;
    late String seed;
    await tester.runAsync(() async {
      list = (await services.listRepository.getAllOrdered()).first;
      final categories = await services.categoryRepository.getAll();
      seed = categories[0].id;
      names = categories.map((c) => c.name).toList();
    });
    // JsonStore.update only completes while the test pumps (see
    // `settleRealIO`), so start it here and let it settle.
    bool saved = false;
    services.categoryRepository.update(seed, color: 'sunny-lemon').then((_) => saved = true);
    await settleRealIO(tester);
    expect(saved, isTrue);
    await pumpWithRealIO(
      tester,
      MaterialApp(home: CategoryManagementPage(services: services, list: list)),
    );

    Color badgeOf(String name) {
      final Finder row = find.ancestor(of: find.text(name), matching: find.byType(Row)).first;
      final Container badge = tester
          .widgetList<Container>(find.descendant(of: row, matching: find.byType(Container)))
          .firstWhere((c) => c.decoration is BoxDecoration && c.constraints?.maxWidth == 40);
      return (badge.decoration! as BoxDecoration).color!;
    }

    expect(badgeOf(names[0]), fmDefaultCategorySwatch.background);
    // A category with no saved colour is not forced onto the default swatch.
    expect(badgeOf(names[1]), isNot(fmDefaultCategorySwatch.background));
  });
}
