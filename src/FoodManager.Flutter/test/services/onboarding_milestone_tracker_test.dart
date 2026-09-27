import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/onboarding_milestone_tracker.dart';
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

  (OnboardingMilestoneTracker, _RecordingSink) make() {
    final settings = SettingsService();
    final sink = _RecordingSink();
    final analytics = AnalyticsService(settingsService: settings, sink: sink, enabled: true);
    return (OnboardingMilestoneTracker(settings, analytics), sink);
  }

  test('recordFirstLaunch fires onboarding_milestone(first_launch) with zero delta', () async {
    final (tracker, sink) = make();
    await tracker.recordFirstLaunch();
    expect(sink.events.single.name, 'onboarding_milestone');
    expect(sink.events.single.params, {'milestone': 'first_launch', 'seconds_since_previous': 0});
  });

  test('recordFirstLaunch called twice fires only once', () async {
    final (tracker, sink) = make();
    await tracker.recordFirstLaunch();
    await tracker.recordFirstLaunch();
    expect(sink.events, hasLength(1));
  });

  test('recordListCreated fires first_list', () async {
    final (tracker, sink) = make();
    await tracker.recordListCreated();
    expect(sink.events.single.params['milestone'], 'first_list');
  });

  test('recordItemAdded fires first_item once, then fifth_item on the 5th call', () async {
    final (tracker, sink) = make();
    await tracker.recordItemAdded();
    expect(sink.events, hasLength(1));
    expect(sink.events.single.params['milestone'], 'first_item');

    await tracker.recordItemAdded();
    await tracker.recordItemAdded();
    await tracker.recordItemAdded();
    expect(sink.events, hasLength(1)); // still just first_item — no re-fire, no fifth_item yet

    await tracker.recordItemAdded(); // 5th
    expect(sink.events, hasLength(2));
    expect(sink.events.last.params['milestone'], 'fifth_item');
  });

  test('recordItemAdded called a 6th time does not refire fifth_item', () async {
    final (tracker, sink) = make();
    for (var i = 0; i < 6; i++) {
      await tracker.recordItemAdded();
    }
    expect(sink.events.where((e) => e.params['milestone'] == 'fifth_item'), hasLength(1));
  });

  test('secondsSincePrevious is computed from the prior milestone\'s persisted timestamp', () async {
    final settings = SettingsService();
    final sink = _RecordingSink();
    final analytics = AnalyticsService(settingsService: settings, sink: sink, enabled: true);
    final tracker = OnboardingMilestoneTracker(settings, analytics);

    final DateTime launchAt = DateTime.now().toUtc().subtract(const Duration(seconds: 90));
    await settings.setOnboardingMilestoneAt(OnboardingMilestoneKey.firstLaunch, launchAt);

    await tracker.recordListCreated();

    final int delta = sink.events.single.params['seconds_since_previous'] as int;
    expect(delta, greaterThanOrEqualTo(89));
    expect(delta, lessThanOrEqualTo(120));
  });

  test('milestone state persists across a fresh tracker instance against the same settings', () async {
    final settings = SettingsService();
    final sink = _RecordingSink();
    final analytics = AnalyticsService(settingsService: settings, sink: sink, enabled: true);

    await OnboardingMilestoneTracker(settings, analytics).recordFirstLaunch();
    await OnboardingMilestoneTracker(settings, analytics).recordFirstLaunch();

    expect(sink.events, hasLength(1));
  });
}
