import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/shopping_list_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/embedder.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_support.dart';

// Smart item suggestions (#77): a premium user can switch them off, or choose how many to show.

class _NullEmbedder implements Embedder {
  @override
  Future<List<double>> embed(String text) async => <double>[];
}

void main() {
  setUp(createTempDocumentsDir);

  Future<(AppServices, ShoppingList)> premiumServices(
    WidgetTester tester,
    Map<String, Object> extraPrefs,
  ) async {
    late final AppServices services;
    late final ShoppingList list;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
        ...extraPrefs,
      });
      final EntitlementService entitlement =
          EntitlementService(provider: StubPurchaseProvider(), settings: SettingsService());
      await entitlement.hydrate();
      services = AppServices(embedder: _NullEmbedder(), entitlementService: entitlement);
      list = (await services.listRepository.getAllOrdered()).first;
      for (final String name in <String>['Milk', 'Milk', 'Eggs', 'Eggs', 'Bread', 'Bread']) {
        await services.purchaseHistoryService.record(name);
      }
    });
    return (services, list);
  }

  testWidgets('with suggestions switched off, a premium user sees no chips', (tester) async {
    final (AppServices services, ShoppingList list) = await premiumServices(tester, <String, Object>{
      'suggestions_enabled': false,
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    await tester.tap(find.byKey(const Key('fm-add-item-bar-name')));
    await settleRealIO(tester, cycles: 6);

    expect(find.byKey(const Key('fm-add-item-bar-suggestions')), findsNothing);
  });

  testWidgets('the chosen count limits how many chips show; 0 shows none', (tester) async {
    final (AppServices services, ShoppingList list) = await premiumServices(tester, <String, Object>{
      'suggestion_count': 2,
    });
    await pumpWithRealIO(tester, MaterialApp(home: ShoppingListPage(services: services, list: list)));

    await tester.tap(find.byKey(const Key('fm-add-item-bar-name')));
    await settleRealIO(tester, cycles: 6);
    expect(find.byWidgetPredicate((Widget w) => w.key.toString().contains('fm-add-item-bar-suggestion-')),
        findsNWidgets(2));

    await tester.runAsync(() => services.settingsService.setSuggestionCount(0));
    await tester.enterText(find.byKey(const Key('fm-add-item-bar-name')), 'm');
    await settleRealIO(tester, cycles: 6);
    expect(find.byKey(const Key('fm-add-item-bar-suggestions')), findsNothing);
  });
}
