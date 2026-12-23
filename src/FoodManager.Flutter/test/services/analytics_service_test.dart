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
  'late_correction',
};

/// Spec 033: the Category keys allowed in `suggested`/`chosen`/`from`/`to`.
const Set<String> _categoryKeys = <String>{'produce', 'dairy', 'bakery', 'frozen', 'custom', 'uncategorised'};

const Map<String, Set<String>> _closedEnums = <String, Set<String>>{
  'entry_point': <String>{'list_drawer', 'settings'},
  'mode': <String>{'auto', 'manual'},
  'reason': <String>{'sign_in_failed', 'network', 'not_linked', 'relink_in_alexa', 'server'},
  'from': <String>{'list_drawer', 'settings'},
  'milestone': <String>{'first_launch', 'first_list', 'first_item', 'fifth_item'},
  'outcome': <String>{'accepted', 'corrected', 'not_sure'},
  'source': <String>{'correction', 'seed', 'category_name', 'none'},
  'add_path': <String>{'typed', 'voice_sync'},
  'exact_seed': <String>{'true', 'false'},
  'suggested': _categoryKeys,
  'chosen': _categoryKeys,
  'nearest': _categoryKeys,
  'categories': <String>{'1-5', '6-10', '11-20', '21+'},
  'corrections': <String>{'0', '1-10', '11-50', '51-200', '201+'},
  'confidence_bucket': <String>{'low', 'medium', 'high'},
  'submit_method': <String>{'keyboard', 'button'},
  // firebase_analytics requires String or num — quantityTouched (bool, Dart-side) is sent
  // as its string form, not a native bool.
  'quantity_touched': <String>{'true', 'false'},
};

/// Numeric parameters aren't enum-checked by `_closedEnums` (they're not free text either —
/// snake_case-string-only is the concern that check guards against).
const Set<String> _nonEnumParameters = <String>{'seconds_since_previous', 'seconds_since_add', 'similarity', 'margin'};

/// Content fingerprints: 12 hex characters, nothing else.
const Set<String> _fingerprints = <String>{'model_v', 'seed_v'};

const CategorisationDetails _details = CategorisationDetails(
  source: 'category_name',
  similarity: 0.6321,
  margin: 0.21,
  exactSeed: false,
  modelV: '0a1b2c3d4e5f',
  seedV: 'abcdef012345',
  addPath: 'voice_sync',
  suggested: 'dairy',
  categories: '6-10',
  corrections: '1-10',
);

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
    await s.categorisationOutcome(CategorisationOutcome.corrected, ConfidenceBucket.medium, 7,
        details: _details, chosen: 'frozen');
    await s.lateCorrection(_details, ConfidenceBucket.medium, from: 'dairy', to: 'custom', secondsSinceAdd: 900);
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
        if (_fingerprints.contains(key)) {
          expect(value, matches(r'^[0-9a-f]{12}$'));
          return;
        }
        // `from` is an entry point on the Alexa events and a Category key on a late correction.
        final allowed = event.name == 'late_correction' && (key == 'from' || key == 'to')
            ? _categoryKeys
            : _closedEnums[key];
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
      // Buckets and fingerprints are checked against their own closed shapes above.
      for (final value in event.params.entries
          .where((e) => !<String>{..._fingerprints, 'categories', 'corrections'}.contains(e.key))
          .map((e) => e.value)) {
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

  test('categorisation_outcome carries what decided the suggestion, numbers in 0.05 steps', () async {
    final (service, sink) = await make();
    await service.categorisationOutcome(CategorisationOutcome.notSure, ConfidenceBucket.low, 0, details: _details);
    expect(sink.events.single.params, {
      'outcome': 'not_sure',
      'confidence_bucket': 'low',
      'seconds_since_add': 0,
      'source': 'category_name',
      'similarity': 0.65,
      'margin': 0.2,
      'exact_seed': 'false',
      'model_v': '0a1b2c3d4e5f',
      'seed_v': 'abcdef012345',
      'add_path': 'voice_sync',
      'suggested': 'dairy',
      'categories': '6-10',
      'corrections': '1-10',
    });
  });

  test('late_correction has the same parameters, with from and to instead of outcome', () async {
    final (service, sink) = await make();
    await service.lateCorrection(_details, ConfidenceBucket.medium, from: 'dairy', to: 'frozen', secondsSinceAdd: 900);
    expect(sink.events.single.name, 'late_correction');
    expect(sink.events.single.params.keys.toSet(), <String>{
      'confidence_bucket', 'seconds_since_add', 'source', 'similarity', 'margin', 'exact_seed', 'model_v', 'seed_v', //
      'add_path', 'suggested', 'categories', 'corrections', 'from', 'to',
    });
  });

  test('changing consent tells whoever is listening', () async {
    final (service, _) = await make();
    final List<bool> heard = <bool>[];
    service.onEnabledChanged = (bool value) async => heard.add(value);
    await service.setEnabled(false);
    await service.setEnabled(true);
    expect(heard, <bool>[false, true]);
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
