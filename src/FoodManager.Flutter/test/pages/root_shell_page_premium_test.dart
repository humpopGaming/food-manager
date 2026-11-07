import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/pages/paywall_page.dart';
import 'package:food_manager/pages/root_shell_page.dart';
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
        appName: 'Food Manager',
        packageName: 'com.foodmanager.app',
        version: '0.1.0',
        buildNumber: '1',
        buildSignature: '');
  });

  Future<AppServices> servicesWith({required bool premium}) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      if (premium) 'premium_until': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
    });
    final SettingsService settings = SettingsService();
    final EntitlementService entitlement = EntitlementService(provider: StubPurchaseProvider(), settings: settings);
    await entitlement.hydrate();
    return AppServices(entitlementService: entitlement);
  }

  testWidgets('a list added behind My Lists (joining an invite in Settings) shows when the user comes back to it',
      (tester) async {
    final AppServices services = await servicesWith(premium: false);
    await pumpWithRealIO(tester, MaterialApp(home: RootShellPage(services: services)));
    await tester.tap(find.text('Settings').last);
    await tester.pump(const Duration(milliseconds: 300));

    await tester.runAsync(() => services.listRepository.create('Joined elsewhere'));
    await tester.tap(find.text('My Lists').last);
    await settleRealIO(tester);

    expect(find.text('Joined elsewhere'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a free user sees the house ad above the nav bar; tapping it opens the paywall', (tester) async {
    final AppServices services = await servicesWith(premium: false);
    await pumpWithRealIO(tester, MaterialApp(home: RootShellPage(services: services)));

    expect(find.byType(FmHouseAdBanner), findsOneWidget);
    expect(tester.getBottomLeft(find.byType(FmHouseAdBanner)).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(NavigationBar)).dy));

    await tester.tap(find.byType(FmHouseAdBanner));
    // The paywall rotates for ever, so it never settles: let the route finish opening instead.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(PaywallPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a free user on Meal Planner or Recipes sees the paywall there and no house ad under it', (tester) async {
    final AppServices services = await servicesWith(premium: false);
    await pumpWithRealIO(tester, MaterialApp(home: RootShellPage(services: services)));
    expect(find.byType(FmHouseAdBanner), findsOneWidget);

    for (final String tab in <String>['Meal Planner', 'Recipes']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(PaywallPage), findsOneWidget, reason: tab);
      expect(find.byType(FmHouseAdBanner), findsNothing, reason: '$tab: the paywall is the upsell');
    }

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('My Lists')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(FmHouseAdBanner), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a trial that ends while the app is open: the next tab change brings the paywall and the ad back',
      (tester) async {
    final DateTime start = DateTime.now().toUtc();
    DateTime clock = start;
    SharedPreferences.setMockInitialValues(<String, Object>{
      'premium_until': start.add(const Duration(days: 14)).toIso8601String(),
    });
    final EntitlementService entitlement =
        EntitlementService(provider: StubPurchaseProvider(), settings: SettingsService(), now: () => clock);
    await entitlement.hydrate();
    final AppServices services = AppServices(entitlementService: entitlement);
    await pumpWithRealIO(tester, MaterialApp(home: RootShellPage(services: services)));
    expect(find.byType(FmHouseAdBanner), findsNothing, reason: 'on the trial there are no ads');

    clock = start.add(const Duration(days: 14, minutes: 1));
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Recipes')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(PaywallPage), findsOneWidget, reason: 'Recipes is locked again');

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('My Lists')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(FmHouseAdBanner), findsOneWidget, reason: 'the ad is back');

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a premium user sees no ad', (tester) async {
    final AppServices services = await servicesWith(premium: true);
    await pumpWithRealIO(tester, MaterialApp(home: RootShellPage(services: services)));

    expect(find.byType(FmHouseAdBanner), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('bottom nav is My Lists / Meal Planner / Recipes / Settings', (tester) async {
    final AppServices services = await servicesWith(premium: true);
    await pumpWithRealIO(tester, MaterialApp(home: RootShellPage(services: services)));

    for (final String label in <String>['My Lists', 'Meal Planner', 'Recipes', 'Settings']) {
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)), findsOneWidget,
          reason: label);
    }
    expect(find.text('Pantry & Fridge'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
