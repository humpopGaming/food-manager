import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/lists/edit_item_sheet.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/category_management_page.dart';
import 'package:food_manager/pages/guided_tour_layer.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/pages/root_shell_page.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/guided_tour_service.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../test_support.dart';

class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
  });

  Future<AppServices> pumpApp(WidgetTester tester) async {
    final AppServices services = AppServices(embedder: _NullEmbedder());
    await pumpWithRealIO(
      tester,
      MaterialApp(
        builder: (BuildContext context, Widget? child) => GuidedTourLayer(tour: services.guidedTour, child: child!),
        home: RootShellPage(services: services),
      ),
    );
    return services;
  }

  Future<void> settle(WidgetTester tester) async {
    await settleRealIO(tester);
    await tester.pump(const Duration(milliseconds: 600));
    await settleRealIO(tester, cycles: 10);
  }

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('guided-tour-next')).hitTestable());
    await settle(tester);
  }

  bool spotlit(WidgetTester tester, AppServices services, TourTarget target) {
    final Finder spot = find.byKey(const Key('guided-tour-spotlight'));
    final Finder part = find.byKey(services.guidedTour.keyFor(target));
    if (spot.evaluate().isEmpty || part.evaluate().isEmpty) return false;
    return tester.getRect(spot).contains(tester.getCenter(part));
  }

  Future<List<String>> itemNames(WidgetTester tester, AppServices services) async {
    final List<ShoppingList> lists = (await tester.runAsync(services.listRepository.getAllOrdered))!;
    return lists.expand((ShoppingList l) => l.items).map((ShoppingItem i) => i.name).toList();
  }

  testWidgets('the tour works on the real screens: it adds a real item, opens its edit sheet, the options '
      'menu and Manage Categories, then deletes the item', (tester) async {
    final AppServices services = await pumpApp(tester);

    services.guidedTour.start(TourSource.settings);
    await settle(tester);

    // 1. Start a list: the example is typed into the real field.
    expect(find.text('Step 1 of ${tourSteps.length}'), findsOneWidget);
    expect(find.byType(ListsHomePage), findsOneWidget);
    expect(spotlit(tester, services, TourTarget.addList), isTrue);
    expect(find.widgetWithText(TextField, 'Test list'), findsOneWidget);

    // 2. Your lists: the example is cleared, never created.
    await next(tester);
    expect(spotlit(tester, services, TourTarget.firstList), isTrue);
    expect(find.widgetWithText(TextField, 'Test list'), findsNothing);

    // 3. Add items: the tour opens the list and types into the real add bar.
    await next(tester);
    expect(find.byType(ShoppingListPage), findsOneWidget);
    expect(spotlit(tester, services, TourTarget.addItem), isTrue);
    expect(find.widgetWithText(TextField, 'Test item'), findsOneWidget);

    // 4. The item is really added and shown in its category.
    await next(tester);
    expect(find.widgetWithText(TextField, 'Test item'), findsNothing);
    expect(find.text('Test item'), findsWidgets);
    expect(await itemNames(tester, services), contains('Test item'));
    expect(spotlit(tester, services, TourTarget.newItem), isTrue);

    // 5. Its real edit sheet opens, as press and hold would.
    await next(tester);
    expect(find.byType(FmEditItemSheet), findsOneWidget);
    expect(spotlit(tester, services, TourTarget.editSheet), isTrue);

    // Back from the sheet returns to the item, sheet closed; Next opens it again.
    await tester.tap(find.byKey(const Key('guided-tour-back')).hitTestable());
    await settle(tester);
    expect(find.byType(FmEditItemSheet), findsNothing);
    expect(spotlit(tester, services, TourTarget.newItem), isTrue);
    await next(tester);
    expect(find.byType(FmEditItemSheet), findsOneWidget);

    // 6. The sheet closes and the real list options menu opens.
    await next(tester);
    expect(find.byType(FmEditItemSheet), findsNothing);
    expect(find.text('Manage Categories'), findsOneWidget);
    expect(spotlit(tester, services, TourTarget.optionsMenu), isTrue);

    // Back from the menu reopens the edit sheet, menu closed.
    await tester.tap(find.byKey(const Key('guided-tour-back')).hitTestable());
    await settle(tester);
    expect(find.text('Organize & custom aisles'), findsNothing);
    expect(find.byType(FmEditItemSheet), findsOneWidget);
    await next(tester);

    // 7. The menu stays open and the spotlight moves to its Manage Categories row, so it is clear
    // where the next page comes from.
    await next(tester);
    expect(find.text('Organize & custom aisles'), findsOneWidget);
    expect(find.byType(CategoryManagementPage), findsNothing);
    expect(spotlit(tester, services, TourTarget.categoriesRow), isTrue);

    // 8. The menu closes and the real Manage Categories page opens.
    await next(tester);
    expect(find.text('Organize & custom aisles'), findsNothing); // the menu has closed
    expect(find.byType(CategoryManagementPage), findsOneWidget);
    expect(spotlit(tester, services, TourTarget.categories), isTrue);

    // Back from the page closes it and shows the menu again, on that row.
    await tester.tap(find.byKey(const Key('guided-tour-back')).hitTestable());
    await settle(tester);
    expect(find.byType(CategoryManagementPage), findsNothing);
    expect(spotlit(tester, services, TourTarget.categoriesRow), isTrue);
    await next(tester);
    expect(find.byType(CategoryManagementPage), findsOneWidget);

    // 9. Back on the list, with the Settings tab lit.
    await next(tester);
    expect(find.byType(CategoryManagementPage), findsNothing);
    expect(spotlit(tester, services, TourTarget.settingsTab), isTrue);
    expect(find.text('Finish'), findsOneWidget);

    await next(tester);
    expect(services.guidedTour.isRunning, isFalse);
    expect(find.byKey(const Key('guided-tour-card')), findsNothing);
    expect(await itemNames(tester, services), isNot(contains('Test item')));
    expect(find.text('Test item'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('starting the tour from another tab goes back to My Lists', (tester) async {
    final AppServices services = await pumpApp(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Settings')));
    await settleRealIO(tester);

    services.guidedTour.start(TourSource.settings);
    await settle(tester);

    expect(spotlit(tester, services, TourTarget.addList), isTrue);
    services.guidedTour.skip();
    await settle(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
