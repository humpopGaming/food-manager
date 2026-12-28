import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/first_launch_intro.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/guided_tour_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Sink implements AnalyticsSink {
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async {}
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late GuidedTourService tour;

  setUp(() {
    tour = GuidedTourService(AnalyticsService(settingsService: SettingsService(), sink: _Sink()));
  });

  Future<GlobalKey<NavigatorState>> pumpApp(WidgetTester tester) async {
    final GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const Scaffold(body: Text('home'))));
    return navigator;
  }

  testWidgets('a fresh install is offered the tour; Start tour starts it, then the analytics notice follows',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final GlobalKey<NavigatorState> navigator = await pumpApp(tester);

    unawaited(showFirstLaunchIntro(navigator, SettingsService(), tour));
    await tester.pumpAndSettle();
    expect(find.text('Take a quick tour?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('first-launch-start-tour')));
    await tester.pumpAndSettle();
    expect(tour.isRunning, isTrue);
    expect(find.byKey(const Key('analytics-disclosure-got-it')), findsNothing);

    tour.skip();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('analytics-disclosure-got-it')), findsOneWidget);
  });

  testWidgets('Not now goes straight to the analytics notice, and the offer never comes back', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SettingsService settings = SettingsService();
    final GlobalKey<NavigatorState> navigator = await pumpApp(tester);

    unawaited(showFirstLaunchIntro(navigator, settings, tour));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('first-launch-not-now')));
    await tester.pumpAndSettle();
    expect(tour.isRunning, isFalse);
    await tester.tap(find.byKey(const Key('analytics-disclosure-got-it')));
    await tester.pumpAndSettle();

    unawaited(showFirstLaunchIntro(navigator, settings, tour));
    await tester.pumpAndSettle();
    expect(find.text('Take a quick tour?'), findsNothing);
    expect(find.byKey(const Key('analytics-disclosure-got-it')), findsNothing);
  });

  testWidgets('an existing user who updates is not offered the tour', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{'analytics_disclosure_seen': true});
    final GlobalKey<NavigatorState> navigator = await pumpApp(tester);

    unawaited(showFirstLaunchIntro(navigator, SettingsService(), tour));
    await tester.pumpAndSettle();

    expect(find.text('Take a quick tour?'), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });
}
