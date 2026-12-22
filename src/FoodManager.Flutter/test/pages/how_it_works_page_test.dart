import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/how_it_works_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  Future<AppServices> pump(WidgetTester tester) async {
    final AppServices services = AppServices();
    await tester.runAsync(services.featureTips.hydrate);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(HowItWorksPage.route(services)),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return services;
  }

  testWidgets('shows the tour and the tips switch', (tester) async {
    await pump(tester);
    expect(find.text('How Food Manager works'), findsOneWidget);
    expect(find.byKey(const Key('how-it-works-start-tour')), findsOneWidget);
    expect(find.byKey(const Key('settings-tips-switch')), findsOneWidget);
  });

  testWidgets('Take the tour closes the page and starts the tour', (tester) async {
    final AppServices services = await pump(tester);
    await tester.tap(find.byKey(const Key('how-it-works-start-tour')));
    await tester.pumpAndSettle();

    expect(find.byType(HowItWorksPage), findsNothing);
    expect(services.guidedTour.isRunning, isTrue);
    services.guidedTour.skip();
  });

  testWidgets('the switch turns tips off and on', (tester) async {
    final AppServices services = await pump(tester);
    final Finder toggle = find.byKey(const Key('settings-tips-switch'));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(services.featureTips.enabled, isFalse);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(services.featureTips.enabled, isTrue);
  });

  test('the page has its own route name for analytics', () {
    expect(HowItWorksPage.route(AppServices()).settings.name, '/settings/how-it-works');
  });
}
