import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/lists/customize_category_sheet.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/pages/category_management_page.dart';
import 'package:food_manager/pages/paywall_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  Future<AppServices> servicesWith({required bool premium}) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      if (premium) 'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
    });
    final EntitlementService entitlement =
        EntitlementService(provider: StubPurchaseProvider(), settings: SettingsService());
    await entitlement.hydrate();
    return AppServices(entitlementService: entitlement);
  }

  Future<void> openSheet(WidgetTester tester, AppServices services) async {
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 1.0;
    final ShoppingList list =
        (await tester.runAsync(() async => (await services.listRepository.getAllOrdered()).first))!;
    await pumpWithRealIO(tester, MaterialApp(home: CategoryManagementPage(services: services, list: list)));
    await tester.tap(find.text('Produce'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Produce'));
    await tester.pumpAndSettle();
    expect(find.byType(FmCustomizeCategorySheet), findsOneWidget);
  }

  testWidgets('a free user tapping More colours is taken to the paywall', (tester) async {
    final AppServices services = await servicesWith(premium: false);
    await openSheet(tester, services);

    await tester.tap(find.byKey(const Key('fm-customize-category-more-colours')));
    // The paywall rotates for ever, so it never settles: let the route finish opening instead.

    await tester.pump();

    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(PaywallPage), findsOneWidget);
    await settleRealIO(tester);
  });

  testWidgets('a Premium user sees nothing locked', (tester) async {
    final AppServices services = await servicesWith(premium: true);
    await openSheet(tester, services);

    expect(find.byKey(const Key('fm-customize-category-more-colours')), findsNothing);
    expect(find.byKey(const Key('fm-customize-category-icon-🍇')), findsOneWidget);
    await settleRealIO(tester);
  });
}
