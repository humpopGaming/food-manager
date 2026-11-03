import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/settings_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_support.dart';

// Smart item suggestions (#77): Premium users can switch them off and choose how many to show
// (0 to 10). Free users have nothing to configure, so the card is not shown.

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

  testWidgets('a free user does not see the suggestions card', (tester) async {
    final AppServices services = await servicesWith(premium: false);
    await pumpSettings(tester, services);

    expect(find.byKey(const Key('settings-suggestions-switch')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a premium user sees suggestions on, showing 5', (tester) async {
    final AppServices services = await servicesWith(premium: true);
    await pumpSettings(tester, services);

    final SwitchListTile toggle = tester.widget(find.byKey(const Key('settings-suggestions-switch')));
    expect(toggle.value, isTrue);
    expect(find.descendant(of: find.byKey(const Key('settings-suggestions-count')), matching: find.text('5')),
        findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the switch turns suggestions off and the choice is saved', (tester) async {
    final AppServices services = await servicesWith(premium: true);
    await pumpSettings(tester, services);

    await tester.tap(find.byKey(const Key('settings-suggestions-switch')));
    await settleRealIO(tester, cycles: 6);

    expect(await tester.runAsync(services.settingsService.getSuggestionsEnabled), isFalse);
    // The count control is out of the way while suggestions are off.
    expect(find.byKey(const Key('settings-suggestions-count')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the stepper changes the count, from 0 up to 10, and saves it', (tester) async {
    final AppServices services = await servicesWith(premium: true, prefs: <String, Object>{'suggestion_count': 9});
    await pumpSettings(tester, services);

    await tester.tap(find.byKey(const Key('settings-suggestions-count-inc')));
    await settleRealIO(tester, cycles: 6);
    expect(await tester.runAsync(services.settingsService.getSuggestionCount), 10);

    // Already at the top: the plus button is disabled.
    await tester.tap(find.byKey(const Key('settings-suggestions-count-inc')));
    await settleRealIO(tester, cycles: 6);
    expect(await tester.runAsync(services.settingsService.getSuggestionCount), 10);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
