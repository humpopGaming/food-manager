import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/settings_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_support.dart';

// "I usually cook for N" (#76): how many servings a recipe opens scaled to, shared with the Meal
// Planner. Premium users set it in Settings (default 2); free users have no recipes, so no card.

void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager',
        packageName: 'com.foodmanager.app',
        version: '0.1.0',
        buildNumber: '1',
        buildSignature: '');
  });

  Future<AppServices> servicesWith(
      {required bool premium, Map<String, Object> prefs = const <String, Object>{}}) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      if (premium) 'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
      ...prefs,
    });
    final EntitlementService entitlement =
        EntitlementService(provider: StubPurchaseProvider(), settings: SettingsService());
    await entitlement.hydrate();
    return AppServices(entitlementService: entitlement);
  }

  Future<void> pumpSettings(WidgetTester tester, AppServices services) async {
    // Tall enough that the whole ListView is built.
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpWithRealIO(tester, MaterialApp(home: SettingsPage(services: services)));
  }

  testWidgets('a free user does not see the cooking card', (tester) async {
    final AppServices services = await servicesWith(premium: false);
    await pumpSettings(tester, services);

    expect(find.byKey(const Key('settings-cookfor-count')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a premium user sees 2 by default', (tester) async {
    final AppServices services = await servicesWith(premium: true);
    await pumpSettings(tester, services);

    expect(find.text('I usually cook for'), findsOneWidget);
    expect(
        find.descendant(of: find.byKey(const Key('settings-cookfor-count')), matching: find.text('2')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the stepper changes the count and saves it, between 1 and 12', (tester) async {
    final AppServices services = await servicesWith(premium: true, prefs: <String, Object>{'cook_for_count': 1});
    await pumpSettings(tester, services);

    // At the bottom: the minus button is disabled.
    expect(tester.widget<IconButton>(find.byKey(const Key('settings-cookfor-dec'))).onPressed, isNull);

    await tester.tap(find.byKey(const Key('settings-cookfor-inc')));
    await settleRealIO(tester, cycles: 6);
    expect(await tester.runAsync(services.settingsService.getCookForCount), 2);
    expect(
        find.descendant(of: find.byKey(const Key('settings-cookfor-count')), matching: find.text('2')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the plus button stops at the maximum', (tester) async {
    final AppServices services =
        await servicesWith(premium: true, prefs: <String, Object>{'cook_for_count': SettingsService.maxCookForCount});
    await pumpSettings(tester, services);

    expect(tester.widget<IconButton>(find.byKey(const Key('settings-cookfor-inc'))).onPressed, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
