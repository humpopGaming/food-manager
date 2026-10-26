import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/paywall_page.dart';
import 'package:food_manager/pages/settings_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_support.dart';

void main() {
  setUp(() async {
    await createTempDocumentsDir();
    PackageInfo.setMockInitialValues(
        appName: 'Food Manager', packageName: 'com.foodmanager.app', version: '0.1.0', buildNumber: '1', buildSignature: '');
  });

  Future<AppServices> servicesWith({required bool premium}) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      if (premium) 'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
    });
    final EntitlementService entitlement =
        EntitlementService(provider: StubPurchaseProvider(), settings: SettingsService());
    await entitlement.hydrate();
    return AppServices(entitlementService: entitlement);
  }

  testWidgets('a free user sees "Go Premium" and tapping it opens the paywall', (tester) async {
    final AppServices services = await servicesWith(premium: false);
    await pumpWithRealIO(tester, MaterialApp(home: SettingsPage(services: services)));

    expect(find.byKey(const Key('settings-premium-card')), findsOneWidget);
    expect(find.text('Go Premium'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-premium-card')));
    // The paywall rotates for ever, so it never settles: let the route finish opening instead.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(PaywallPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a premium user sees Premium active instead', (tester) async {
    final AppServices services = await servicesWith(premium: true);
    await pumpWithRealIO(tester, MaterialApp(home: SettingsPage(services: services)));

    expect(find.text('Premium active'), findsOneWidget);
    expect(find.text('Go Premium'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
