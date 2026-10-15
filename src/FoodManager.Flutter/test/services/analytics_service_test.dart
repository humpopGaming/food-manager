import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingSink implements AnalyticsSink {
  final List<({String name, Map<String, Object?> params})> events = <({String name, Map<String, Object?> params})>[];
  bool? collectionEnabled;

  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async {
    // Mirrors firebase_analytics's own runtime assertion (found the hard way: a `bool`
    // param on `item_added` passed this fake sink silently in earlier tests but threw
    // on-device against the real plugin, and AnalyticsService._log's catch-all swallowed
    // it — the event was dropped on every call with no test failure anywhere). Catching
    // this here means a future non-String/num parameter fails a unit test, not just a
    // manual device walkthrough.
    for (final MapEntry<String, Object?> entry in parameters.entries) {
      final Object? value = entry.value;
      assert(
        value is String || value is num,
        'AnalyticsSink.logEvent: "String" OR "num" must be the value of parameter '
        '"${entry.key}" on event "$name" — firebase_analytics has this exact assertion at '
        'runtime; ${value.runtimeType} was passed.',
      );
    }
    events.add((name: name, params: parameters));
  }

  @override
  Future<void> setCollectionEnabled(bool enabled) async => collectionEnabled = enabled;
}

/// Every event name in contracts/analytics-events.md, and the closed enum for each parameter.
const Set<String> _allEventNames = <String>{
  'alexa_connect_started',
  'alexa_link_confirmed',
  'alexa_voice_list_set',
  'alexa_connect_completed',
  'alexa_connect_failed',
  'alexa_connect_abandoned',
  'alexa_disconnected',
  'alexa_voice_list_changed',
  'onboarding_milestone',
  'categorisation_outcome',
  'item_added',
  'add_abandoned',
};

const Map<String, Set<String>> _closedEnums = <String, Set<String>>{
  'entry_point': <String>{'list_drawer', 'settings'},
  'mode': <String>{'auto', 'manual'},
  'reason': <String>{'sign_in_failed', 'network', 'not_linked', 'relink_in_alexa', 'server'},
  'from': <String>{'list_drawer', 'settings'},
  'milestone': <String>{'first_launch', 'first_list', 'first_item', 'fifth_item'},
  'outcome': <String>{'accepted', 'corrected'},
  'confidence_bucket': <String>{'low', 'medium', 'high'},
  'submit_method': <String>{'keyboard', 'button'},
  // firebase_analytics requires String or num — quantityTouched (bool, Dart-side) is sent
  // as its string form, not a native bool.
  'quantity_touched': <String>{'true', 'false'},
};

/// Numeric parameters aren't enum-checked by `_closedEnums` (they're not free text either —
/// snake_case-string-only is the concern that check guards against).
const Set<String> _nonEnumParameters = <String>{'seconds_since_previous', 'seconds_since_add'};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<(AnalyticsService, _RecordingSink)> make({bool enabled = true}) async {
    final sink = _RecordingSink();
    final service = AnalyticsService(settingsService: SettingsService(), sink: sink, enabled: enabled);
    return (service, sink);
  }

  /// Drives every event so the schema audit sees the full surface.
  Future<void> emitEverything(AnalyticsService s) async {
    await s.connectStarted(AnalyticsEntryPoint.listDrawer);
    await s.linkConfirmed();
    await s.voiceListSet(VoiceListMode.auto);
    await s.connectCompleted(AnalyticsEntryPoint.settings);
    await s.connectFailed(ConnectFailureReason.notLinked);
    await s.connectAbandoned();
    await s.disconnected(AnalyticsEntryPoint.settings);
    await s.voiceListChanged(AnalyticsEntryPoint.listDrawer);
    await s.onboardingMilestone(AnalyticsMilestone.firstItem, 42);
    await s.categorisationOutcome(CategorisationOutcome.corrected, ConfidenceBucket.medium, 7);
    await s.itemAdded(SubmitMethod.keyboard, true);
    await s.addAbandoned();
  }

  test('consent gate short-circuits — no event constructed while off', () async {
    final (service, sink) = await make(enabled: false);
    await emitEverything(service);
    expect(sink.events, isEmpty);
  });

  test('all event names are exactly the snake_case strings in the contract', () async {
    final (service, sink) = await make();
    await emitEverything(service);
    expect(sink.events.map((e) => e.name).toSet(), _allEventNames);
    expect(sink.events, hasLength(_allEventNames.length));
  });

  test('every parameter value is a member of its closed enum — no free text', () async {
    final (service, sink) = await make();
    await emitEverything(service);
    for (final event in sink.events) {
      event.params.forEach((String key, Object? value) {
        if (_nonEnumParameters.contains(key)) return;
        final allowed = _closedEnums[key];
        expect(allowed, isNotNull, reason: 'unexpected parameter "$key" on ${event.name}');
        expect(allowed, contains(value), reason: '"$value" is not in the closed enum for "$key"');
      });
    }
  });

  test('no event ever carries an email, name, list name or user id', () async {
    final (service, sink) = await make();
    await emitEverything(service);
    final joined = sink.events.map((e) => '${e.name} ${e.params}').join(' ');
    expect(joined.contains('@'), isFalse);
    expect(joined.toLowerCase().contains('email'), isFalse);
    expect(joined.toLowerCase().contains('user_id'), isFalse);
  });

  test('turning analytics off mid-journey stops further events immediately', () async {
    final (service, sink) = await make();
    await service.connectStarted(AnalyticsEntryPoint.listDrawer);
    await service.linkConfirmed();
    expect(sink.events, hasLength(2));

    await service.setEnabled(false);

    await service.linkConfirmed();
    await service.connectCompleted(AnalyticsEntryPoint.listDrawer);
    expect(sink.events, hasLength(2)); // no further events constructed
  });

  test('every string parameter is a snake_case enum token — no free text is possible', () async {
    final (service, sink) = await make();
    await emitEverything(service);
    for (final event in sink.events) {
      for (final value in event.params.values) {
        expect(value is String ? RegExp(r'^[a-z_]+$').hasMatch(value) : true, isTrue,
            reason: '${event.name} parameter "$value" is not a snake_case enum token');
      }
    }
  });

  test('setEnabled toggles the SDK-level collection flag and persists', () async {
    final (service, sink) = await make();
    await service.setEnabled(false);
    expect(sink.collectionEnabled, isFalse);
    expect(await SettingsService().getAnalyticsEnabled(), isFalse);
    expect(service.enabled, isFalse);
  });

  test('onboardingMilestone records exact name and parameters', () async {
    final (service, sink) = await make();
    await service.onboardingMilestone(AnalyticsMilestone.fifthItem, 120);
    expect(sink.events.single.name, 'onboarding_milestone');
    expect(sink.events.single.params, {'milestone': 'fifth_item', 'seconds_since_previous': 120});
  });

  test('categorisationOutcome records exact name and parameters', () async {
    final (service, sink) = await make();
    await service.categorisationOutcome(CategorisationOutcome.accepted, ConfidenceBucket.high, 30);
    expect(sink.events.single.name, 'categorisation_outcome');
    expect(sink.events.single.params, {'outcome': 'accepted', 'confidence_bucket': 'high', 'seconds_since_add': 30});
  });

  test('itemAdded records exact name and parameters', () async {
    final (service, sink) = await make();
    await service.itemAdded(SubmitMethod.button, false);
    expect(sink.events.single.name, 'item_added');
    expect(sink.events.single.params, {'submit_method': 'button', 'quantity_touched': 'false'});
  });

  test('itemAdded sends quantity_touched as a string, never a bool (firebase_analytics '
      'asserts every parameter is a String or num — a bare bool throws)', () async {
    final (service, sink) = await make();
    await service.itemAdded(SubmitMethod.keyboard, true);
    expect(sink.events.single.params['quantity_touched'], isA<String>());
  });

  test('addAbandoned records exact name with no parameters', () async {
    final (service, sink) = await make();
    await service.addAbandoned();
    expect(sink.events.single.name, 'add_abandoned');
    expect(sink.events.single.params, isEmpty);
  });

  test('ConfidenceBucket.bucketFor buckets off the 0.35 resolve floor', () {
    expect(ConfidenceBucket.bucketFor(0.35), ConfidenceBucket.low);
    expect(ConfidenceBucket.bucketFor(0.54), ConfidenceBucket.low);
    expect(ConfidenceBucket.bucketFor(0.55), ConfidenceBucket.medium);
    expect(ConfidenceBucket.bucketFor(0.74), ConfidenceBucket.medium);
    expect(ConfidenceBucket.bucketFor(0.75), ConfidenceBucket.high);
    expect(ConfidenceBucket.bucketFor(1.0), ConfidenceBucket.high);
  });
}
