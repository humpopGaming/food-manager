import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_support.dart';

// Smart item suggestions (#77), premium path: chips come from the user's own add history, are
// filtered by what they type, leave out Items already on the list, and tapping one adds the Item
// through the normal add path. Premium-only behaviour is in the _free_ and _disabled_ files.

class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

Key _chip(String name) => Key('fm-add-item-bar-suggestion-$name');

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('a premium user sees habitual Items as chips, then filtered by typing; a chip adds the Item',
      (tester) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
      });
      final EntitlementService entitlement =
          EntitlementService(provider: StubPurchaseProvider(), settings: SettingsService());
      await entitlement.hydrate();
      services = AppServices(embedder: _NullEmbedder(), entitlementService: entitlement);
      list = (await services.listRepository.getAllOrdered()).first;
      for (final String name in <String>['Milk', 'Milk', 'Mince', 'Mince', 'Eggs', 'Eggs']) {
        await services.purchaseHistoryService.record(name);
      }
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    // Nothing before the add field is focused.
    expect(find.byKey(const Key('fm-add-item-bar-suggestions')), findsNothing);

    // Focus with no text: habitual Items.
    await tester.tap(find.byKey(const Key('fm-add-item-bar-name')));
    await settleRealIO(tester, cycles: 6);
    expect(find.byKey(_chip('Milk')), findsOneWidget);
    expect(find.byKey(_chip('Mince')), findsOneWidget);
    expect(find.byKey(_chip('Eggs')), findsOneWidget);

    // Typing narrows them.
    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'mi');
    await settleRealIO(tester, cycles: 6);
    expect(find.byKey(_chip('Milk')), findsOneWidget);
    expect(find.byKey(_chip('Mince')), findsOneWidget);
    expect(find.byKey(_chip('Eggs')), findsNothing);

    // Tapping a chip adds that Item to the list (and Categorises it).
    await tester.tap(find.byKey(_chip('Milk')));
    await settleRealIO(tester);
    final List<ShoppingItem> items = (await tester.runAsync(() => services.shoppingListRepositoryFor(list).getAll()))!;
    expect(items.map((ShoppingItem i) => i.name), contains('Milk'));
    expect(items.single.categoryId, isNotEmpty);

    // It is now on the list, so it is no longer suggested.
    await tester.tap(find.byKey(const Key('fm-add-item-bar-name')));
    await settleRealIO(tester, cycles: 6);
    expect(find.byKey(_chip('Milk')), findsNothing);
    expect(find.byKey(_chip('Mince')), findsOneWidget);

    services.categorisationTelemetryService.dispose();
  });
}
