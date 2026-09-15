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

  // This test uses `tester.runAsync` for a navigation push, which — like
  // every other real-I/O interaction test in this suite — leaves the test
  // binding unable to reliably service real async I/O for whichever test
  // runs next in the same file (test_support.dart's doc comment on this).
  // Deliberately alone in its own file.
  testWidgets('tapping "Done" pops the route', (tester) async {
    final AppServices services = AppServices();
    final ShoppingList list = await _seedList(tester, services);
    final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
    await pumpWithRealIO(
      tester,
      MaterialApp(navigatorKey: navKey, home: const Scaffold(body: Text('base'))),
    );

    await tester.runAsync(() async {
      navKey.currentState!.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => CategoryManagementPage(services: services, list: list),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // push transition

    expect(find.byType(CategoryManagementPage), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.byType(CategoryManagementPage), findsNothing);
    expect(find.text('base'), findsOneWidget);
  });
}
