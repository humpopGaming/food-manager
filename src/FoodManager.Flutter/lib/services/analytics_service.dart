import 'package:firebase_analytics/firebase_analytics.dart';

import 'settings_service.dart';

/// Seam between [AnalyticsService] and the real `firebase_analytics` plugin, so
/// `flutter_test` asserts on recorded events without a platform channel (same
/// injectable-seam shape as `GoogleAuthClient`).
abstract class AnalyticsSink {
  Future<void> logEvent(String name, Map<String, Object?> parameters);
  Future<void> setCollectionEnabled(bool enabled);
}

class _FirebaseAnalyticsSink implements AnalyticsSink {
  // Resolved lazily — touching FirebaseAnalytics.instance before Firebase.initializeApp
  // throws, and AppServices is constructed (in widget tests too) before that runs.
  FirebaseAnalytics get _analytics => FirebaseAnalytics.instance;

  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) => _analytics.logEvent(
        name: name,
        parameters: parameters.isEmpty
            ? null
            : parameters.map((String k, Object? v) => MapEntry<String, Object>(k, v as Object)),
      );

  @override
  Future<void> setCollectionEnabled(bool enabled) => _analytics.setAnalyticsCollectionEnabled(enabled);
}

// ── Closed parameter enums (contracts/analytics-events.md) ───────────────────

/// The two places any Alexa connect/manage action can originate — a list drawer or Settings.
enum AnalyticsEntryPoint { listDrawer, settings }

enum VoiceListMode { auto, manual }

/// Why a connect attempt failed — a closed set, no free text, no PII.
enum ConnectFailureReason { signInFailed, network, notLinked }

String _snake(Enum e) => e.name.replaceAllMapped(RegExp('[A-Z]'), (Match m) => '_${m[0]!.toLowerCase()}');

/// The one place the app records analytics (constitution Principle II — no page calls
/// `FirebaseAnalytics` directly). Holds a consent gate that short-circuits so no event is even
/// constructed while off, alongside `setAnalyticsCollectionEnabled(false)` at the SDK level
/// (contracts/analytics-events.md). `setUserId` is never called; no PII is ever a parameter.
class AnalyticsService {
  AnalyticsService({
    required SettingsService settingsService,
    AnalyticsSink? sink,
    bool enabled = true,
  })  : _settings = settingsService,
        _sink = sink ?? _FirebaseAnalyticsSink(),
        _enabled = enabled;

  final SettingsService _settings;
  final AnalyticsSink _sink;
  bool _enabled;

  bool get enabled => _enabled;

  /// Read the persisted consent and mirror it into the SDK on startup.
  Future<void> initialise() async {
    _enabled = await _settings.getAnalyticsEnabled();
    await _sink.setCollectionEnabled(_enabled);
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    await _settings.setAnalyticsEnabled(value);
    // Best-effort SDK mirror: setAnalyticsCollectionEnabled throws when Firebase is inert (no
    // google-services.json). The persisted consent above is the source of truth and the consent
    // gate in _log already honours _enabled, so a throw here must not propagate (Workstream D).
    try {
      await _sink.setCollectionEnabled(value);
    } catch (_) {
      /* analytics is never on the critical path */
    }
  }

  Future<void> _log(String name, [Map<String, Object?> params = const <String, Object?>{}]) async {
    if (!_enabled) return; // consent gate — no event constructed while off
    try {
      await _sink.logEvent(name, params);
    } catch (_) {
      // Analytics is never on the critical path — a failure must never surface or block a connect.
    }
  }

  // ── The connect-journey funnel ─────────────────────────────────────────────

  Future<void> connectStarted(AnalyticsEntryPoint entryPoint) =>
      _log('alexa_connect_started', <String, Object?>{'entry_point': _snake(entryPoint)});

  Future<void> linkConfirmed() => _log('alexa_link_confirmed');

  Future<void> voiceListSet(VoiceListMode mode) =>
      _log('alexa_voice_list_set', <String, Object?>{'mode': _snake(mode)});

  Future<void> connectCompleted(AnalyticsEntryPoint entryPoint) =>
      _log('alexa_connect_completed', <String, Object?>{'entry_point': _snake(entryPoint)});

  Future<void> connectFailed(ConnectFailureReason reason) =>
      _log('alexa_connect_failed', <String, Object?>{'reason': _snake(reason)});

  Future<void> connectAbandoned() => _log('alexa_connect_abandoned');

  Future<void> disconnected(AnalyticsEntryPoint from) =>
      _log('alexa_disconnected', <String, Object?>{'from': _snake(from)});

  Future<void> voiceListChanged(AnalyticsEntryPoint from) =>
      _log('alexa_voice_list_changed', <String, Object?>{'from': _snake(from)});
}
