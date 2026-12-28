import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/guided_tour_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Sink implements AnalyticsSink {
  final List<(String, Map<String, Object?>)> events = <(String, Map<String, Object?>)>[];
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async => events.add((name, parameters));
  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

void main() {
  late _Sink sink;
  late GuidedTourService tour;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    sink = _Sink();
    tour = GuidedTourService(AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true));
  });

  test('the tour covers the main parts of the app in order', () {
    expect(tourSteps.map((TourStep s) => s.target), <TourTarget>[
      TourTarget.addList,
      TourTarget.firstList,
      TourTarget.addItem,
      TourTarget.newItem,
      TourTarget.editSheet,
      TourTarget.optionsMenu,
      TourTarget.categoriesRow,
      TourTarget.categories,
      TourTarget.settingsTab,
    ]);
  });

  test('starting shows step 1 and records the start and the step', () async {
    tour.start(TourSource.settings);
    await pumpEventQueue();

    expect(tour.current.value, tourSteps.first);
    expect(tour.stepNumber, 1);
    expect(tour.stepCount, tourSteps.length);
    expect(sink.events[0].$1, 'tour_started');
    expect(sink.events[0].$2, <String, Object?>{'source': 'settings'});
    expect(sink.events[1].$1, 'tour_step');
    expect(sink.events[1].$2, <String, Object?>{'step': 'add_list', 'step_number': 1, 'step_count': tourSteps.length});
  });

  test('Next walks every step, records each one reached, and finishing ends the tour', () async {
    final Future<void> done = tour.start(TourSource.firstLaunch);
    for (int i = 1; i < tourSteps.length; i++) {
      tour.next();
      expect(tour.stepNumber, i + 1);
    }
    tour.next();
    await done;
    await pumpEventQueue();

    expect(tour.current.value, isNull);
    final List<String> names = sink.events.map(((String, Map<String, Object?>) e) => e.$1).toList();
    expect(names.where((String n) => n == 'tour_step').length, tourSteps.length);
    expect(sink.events.last.$1, 'tour_completed');
    expect(sink.events.last.$2, <String, Object?>{'step_count': tourSteps.length});
  });

  test('skipping records the step the user got to', () async {
    final Future<void> done = tour.start(TourSource.firstLaunch);
    tour.next();
    tour.next();
    tour.skip();
    await done;
    await pumpEventQueue();

    expect(tour.current.value, isNull);
    expect(sink.events.last.$1, 'tour_skipped');
    expect(sink.events.last.$2, <String, Object?>{'step': 'add_item', 'step_number': 3, 'step_count': tourSteps.length});
  });

  test('each part of the app has one stable spotlight key', () {
    expect(tour.keyFor(TourTarget.addItem), same(tour.keyFor(TourTarget.addItem)));
    expect(tour.keyFor(TourTarget.addItem), isNot(same(tour.keyFor(TourTarget.newItem))));
  });

  test('works the same with analytics turned off, recording nothing', () async {
    final _Sink off = _Sink();
    final GuidedTourService quiet =
        GuidedTourService(AnalyticsService(settingsService: SettingsService(), sink: off, enabled: false));
    final Future<void> done = quiet.start(TourSource.settings);
    quiet.skip();
    await done;
    expect(off.events, isEmpty);
  });

  testWidgets('steps with an input field type an example into it, one letter at a time, and clear it on moving on',
      (tester) async {
    final GuidedTourService t =
        GuidedTourService(AnalyticsService(settingsService: SettingsService(), sink: _Sink(), enabled: true));
    t.start(TourSource.settings);
    expect(t.current.value!.target, TourTarget.addList);
    expect(t.current.value!.demoText, 'Test list');
    expect(t.typed.value, '');

    await tester.pump(const Duration(milliseconds: 120));
    expect(t.typed.value, isNotEmpty);
    expect('Test list'.startsWith(t.typed.value), isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(t.typed.value, 'Test list');

    t.next(); // Your lists: nothing to type.
    expect(t.typed.value, '');
    t.next(); // Add items
    await tester.pump(const Duration(seconds: 2));
    expect(t.typed.value, 'Test item');

    t.skip();
    expect(t.typed.value, '');
  });

  test('clean-up registered during the tour runs once when it ends, finished or skipped', () async {
    int cleaned = 0;
    final Future<void> done = tour.start(TourSource.settings);
    tour.onEnd(() async => cleaned++);
    tour.skip();
    await done;
    await pumpEventQueue();
    expect(cleaned, 1);

    final Future<void> again = tour.start(TourSource.settings);
    for (int i = 0; i < tourSteps.length; i++) {
      tour.next();
    }
    await again;
    await pumpEventQueue();
    expect(cleaned, 1, reason: 'clean-up from an earlier tour never runs twice');
  });

  test('Back returns to the previous step and records reaching it; it does nothing on step 1', () async {
    tour.start(TourSource.settings);
    tour.back();
    expect(tour.stepNumber, 1);
    tour.next();
    tour.next();
    expect(tour.stepNumber, 3);
    tour.back();
    await pumpEventQueue();
    expect(tour.stepNumber, 2);
    expect(tour.current.value, tourSteps[1]);
    expect(sink.events.last.$1, 'tour_step');
    expect(sink.events.last.$2['step_number'], 2);
    tour.skip();
  });

  test('every step is short: a line, or a few short bullet points', () {
    for (final TourStep step in tourSteps) {
      for (final String line in step.body.split('\n')) {
        expect(line.length, lessThanOrEqualTo(52), reason: '${step.id}: "$line"');
      }
    }
  });

  test('the item and menu steps say exactly what the user asked for', () {
    String body(String id) => tourSteps.firstWhere((TourStep s) => s.id == id).body;
    expect(body('your_item'),
        '• Tap to strike through\n• Swipe left to delete\n• Swipe right to collect\n• Hold to edit');
    expect(body('edit_item'), "• Change the item's name, category and quantity");
    expect(body('list_options'), 'Manage your list from here.');
  });
}
