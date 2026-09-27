import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/analytics_disclosure.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Widget host(SettingsService settings) => MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => maybeShowAnalyticsDisclosure(context, settings),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

  testWidgets('first run shows the notice with a single "Got it" and points at Settings', (tester) async {
    final settings = SettingsService();
    await tester.pumpWidget(host(settings));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.textContaining('anonymous usage data'), findsOneWidget);
    expect(find.textContaining('Settings → Food Manager'), findsOneWidget);
    // Not a blocking accept/reject — exactly one action.
    expect(find.byKey(const Key('analytics-disclosure-got-it')), findsOneWidget);
    expect(find.text('No thanks'), findsNothing);
    expect(find.text('Reject'), findsNothing);
  });

  testWidgets('acknowledging with "Got it" records it and it never reappears', (tester) async {
    final settings = SettingsService();
    await tester.pumpWidget(host(settings));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('analytics-disclosure-got-it')));
    await tester.pumpAndSettle();

    expect(await settings.getAnalyticsDisclosureSeen(), isTrue);

    // Second attempt — no-op.
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('anonymous usage data'), findsNothing);
  });
}
