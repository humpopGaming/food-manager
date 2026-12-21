import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/onboarding_tour_page.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<GlobalKey<NavigatorState>> pumpApp(WidgetTester tester) async {
    final GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const Scaffold(body: Text('home'))));
    return navigator;
  }

  testWidgets('a fresh install sees the tour first, then the analytics notice, and neither again', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SettingsService settings = SettingsService();
    final GlobalKey<NavigatorState> navigator = await pumpApp(tester);

    unawaited(showFirstLaunchIntro(navigator, settings));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingTourPage), findsOneWidget);
    expect(find.byKey(const Key('analytics-disclosure-got-it')), findsNothing);

    await tester.tap(find.byKey(const Key('onboarding-skip')));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingTourPage), findsNothing);
    await tester.tap(find.byKey(const Key('analytics-disclosure-got-it')));
    await tester.pumpAndSettle();

    unawaited(showFirstLaunchIntro(navigator, settings));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingTourPage), findsNothing);
    expect(find.byKey(const Key('analytics-disclosure-got-it')), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('an existing user who updates is not shown the tour', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{'analytics_disclosure_seen': true});
    final GlobalKey<NavigatorState> navigator = await pumpApp(tester);

    unawaited(showFirstLaunchIntro(navigator, SettingsService()));
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingTourPage), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });
}
