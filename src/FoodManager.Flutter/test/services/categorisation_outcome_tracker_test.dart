import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/categorisation_outcome_tracker.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingSink implements AnalyticsSink {
  final List<({String name, Map<String, Object?> params})> events = <({String name, Map<String, Object?> params})>[];

  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async =>
      events.add((name: name, params: parameters));

  @override
  Future<void> setCollectionEnabled(bool enabled) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  (CategorisationOutcomeTracker, _RecordingSink) make({Duration window = const Duration(minutes: 2)}) {
    final sink = _RecordingSink();
    final analytics = AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: true);
    return (CategorisationOutcomeTracker(analytics, observationWindow: window), sink);
  }

  test('corrected within the observation window fires corrected immediately', () async {
    final (tracker, sink) = make();
    tracker.suggested('item-1', 0.8, DateTime.now().toUtc());
    await tracker.corrected('item-1');

    expect(sink.events.single.name, 'categorisation_outcome');
    expect(sink.events.single.params['outcome'], 'corrected');
    expect(sink.events.single.params['confidence_bucket'], 'high');
  });

  test('window elapsing with no correction fires accepted', () async {
    final (tracker, sink) = make(window: const Duration(milliseconds: 10));
    tracker.suggested('item-1', 0.6, DateTime.now().toUtc());

    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(sink.events.single.params['outcome'], 'accepted');
    expect(sink.events.single.params['confidence_bucket'], 'medium');
  });

  test('correcting an item with no pending suggestion is a no-op', () async {
    final (tracker, sink) = make();
    await tracker.corrected('unknown-item');
    expect(sink.events, isEmpty);
  });

  test('a resolved item does not fire again once its window elapses', () async {
    final (tracker, sink) = make(window: const Duration(milliseconds: 10));
    tracker.suggested('item-1', 0.8, DateTime.now().toUtc());
    await tracker.corrected('item-1');

    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(sink.events, hasLength(1)); // still just the corrected event — timer was cancelled
  });

  test('two items tracked independently', () async {
    final (tracker, sink) = make(window: const Duration(milliseconds: 10));
    tracker.suggested('item-1', 0.4, DateTime.now().toUtc());
    tracker.suggested('item-2', 0.9, DateTime.now().toUtc());
    await tracker.corrected('item-1');

    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(sink.events, hasLength(2));
    expect(sink.events[0].params['outcome'], 'corrected');
    expect(sink.events[1].params['outcome'], 'accepted');
  });
}
