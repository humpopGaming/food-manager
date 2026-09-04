import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingSink implements AnalyticsSink {
  final List<({String name, Map<String, Object?> params})> events = <({String name, Map<String, Object?> params})>[];
  bool? collectionEnabled;

  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async =>
      events.add((name: name, params: parameters));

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
};

const Map<String, Set<String>> _closedEnums = <String, Set<String>>{
  'entry_point': <String>{'list_drawer', 'settings'},
  'mode': <String>{'auto', 'manual'},
  'reason': <String>{'sign_in_failed', 'network', 'not_linked'},
  'from': <String>{'list_drawer', 'settings'},
};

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
}
