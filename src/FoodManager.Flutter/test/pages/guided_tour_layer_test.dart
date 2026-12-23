import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/guided_tour_layer.dart';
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

const List<TourStep> _steps = <TourStep>[
  TourStep(id: 'a', target: TourTarget.addItem, screen: TourScreen.any, title: 'First thing', body: 'Explained.'),
  TourStep(id: 'b', target: TourTarget.newItem, screen: TourScreen.any, title: 'Second thing', body: 'Also explained.'),
];

void main() {
  late GuidedTourService tour;
  late int taps;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tour = GuidedTourService(AnalyticsService(settingsService: SettingsService(), sink: _Sink()), steps: _steps);
    taps = 0;
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      builder: (BuildContext context, Widget? child) => GuidedTourLayer(tour: tour, child: child!),
      home: Scaffold(
        body: Column(
          children: <Widget>[
            const SizedBox(height: 100),
            ElevatedButton(
              key: tour.keyFor(TourTarget.addItem),
              onPressed: () => taps++,
              child: const Text('Target'),
            ),
            // TourTarget.newItem is not on this screen.
          ],
        ),
      ),
    ));
  }

  testWidgets('nothing is drawn until the tour starts', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('guided-tour-card')), findsNothing);
    await tester.tap(find.text('Target'));
    expect(taps, 1);
  });

  testWidgets('shows the step number, title and text, and Next moves on', (tester) async {
    await pump(tester);
    tour.start(TourSource.settings);
    await tester.pumpAndSettle();

    expect(find.text('Step 1 of 2'), findsOneWidget);
    expect(find.text('First thing'), findsOneWidget);
    expect(find.text('Explained.'), findsOneWidget);
    expect(find.byKey(const Key('guided-tour-spotlight')), findsOneWidget);

    await tester.tap(find.byKey(const Key('guided-tour-next')).hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Step 2 of 2'), findsOneWidget);
    expect(find.text('Second thing'), findsOneWidget);
    // The last step finishes rather than moving on.
    expect(find.text('Finish'), findsOneWidget);

    await tester.tap(find.byKey(const Key('guided-tour-next')).hitTestable());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guided-tour-card')), findsNothing);
    expect(tour.isRunning, isFalse);
  });

  testWidgets('the spotlight sits on the highlighted part of the screen', (tester) async {
    await pump(tester);
    tour.start(TourSource.settings);
    await tester.pumpAndSettle();

    final Rect target = tester.getRect(find.byKey(tour.keyFor(TourTarget.addItem)));
    final Rect hole = tester.getRect(find.byKey(const Key('guided-tour-spotlight')));
    expect(hole.contains(target.center), isTrue);
  });

  testWidgets('while the tour shows, the screen underneath cannot be tapped', (tester) async {
    await pump(tester);
    tour.start(TourSource.settings);
    await tester.pumpAndSettle();

    await tester.tapAt(tester.getCenter(find.byKey(tour.keyFor(TourTarget.addItem))));
    await tester.pumpAndSettle();
    expect(taps, 0);
  });

  testWidgets('tapping the app during the tour says it is paused, and how to carry on', (tester) async {
    await pump(tester);
    tour.start(TourSource.settings);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guided-tour-paused')), findsNothing);

    await tester.tapAt(const Offset(400, 500));
    await tester.pump();
    expect(find.byKey(const Key('guided-tour-paused')), findsOneWidget);
    expect(find.textContaining('paused during the tour'), findsOneWidget);
    expect(taps, 0);

    // It goes again after a few seconds, or on moving on.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guided-tour-paused')), findsNothing);
  });

  testWidgets('a step whose part is not on screen still shows its card', (tester) async {
    await pump(tester);
    tour.start(TourSource.settings);
    tour.next();
    await tester.pumpAndSettle();

    expect(find.text('Second thing'), findsOneWidget);
    expect(find.byKey(const Key('guided-tour-spotlight')), findsNothing);
  });

  testWidgets('Back is offered from step 2 and returns to the previous step', (tester) async {
    await pump(tester);
    tour.start(TourSource.settings);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guided-tour-back')), findsNothing);

    await tester.tap(find.byKey(const Key('guided-tour-next')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guided-tour-back')), findsOneWidget);

    await tester.tap(find.byKey(const Key('guided-tour-back')));
    await tester.pumpAndSettle();
    expect(find.text('Step 1 of 2'), findsOneWidget);
    expect(find.byKey(const Key('guided-tour-back')), findsNothing);
  });

  testWidgets('Skip tour ends it from any step', (tester) async {
    await pump(tester);
    tour.start(TourSource.settings);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('guided-tour-skip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guided-tour-card')), findsNothing);
    expect(tour.isRunning, isFalse);
  });

  testWidgets('large text does not overflow the card', (tester) async {
    await tester.pumpWidget(MaterialApp(
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
        child: GuidedTourLayer(tour: tour, child: child!),
      ),
      home: const Scaffold(body: SizedBox.expand()),
    ));
    tour.start(TourSource.settings);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
