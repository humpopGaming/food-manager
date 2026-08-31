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

/// The two places any Alexa connect/manage action can originate — a list drawer or Settings. One
/// enum for every such parameter (`entry_point` on the connect funnel, `from` on
/// disconnect/voice-list-change); the old identical `AnalyticsFrom` was merged in (Workstream I).
enum AnalyticsEntryPoint { listDrawer, settings }

enum A2aResult { success, cancelled, error }

enum LinkConfirmedVia { redirect, resumePoll, identityPoll }

enum VoiceListMode { auto, manual }

enum FallbackReason { noAlexaApp, launchFailed, userCancelled, linkFailed }

enum ConnectStageParam { started, intro, launched, returned, confirming, designating }

enum ConnectFailureReason { expiredNonce, pkceMismatch, network, serverError, cancelled, notLinked }

enum ReconciliationChoice { adoptNew, relinkCurrent }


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

  // ── The 15 connect-journey events ──────────────────────────────────────────

  Future<void> connectStarted(AnalyticsEntryPoint entryPoint) =>
      _log('alexa_connect_started', <String, Object?>{'entry_point': _snake(entryPoint)});

  Future<void> connectIntroContinued() => _log('alexa_connect_intro_continued');

  Future<void> a2aLaunched() => _log('alexa_a2a_launched');

  Future<void> a2aReturned(A2aResult result) =>
      _log('alexa_a2a_returned', <String, Object?>{'result': _snake(result)});

  Future<void> linkConfirmed(LinkConfirmedVia via) =>
      _log('alexa_link_confirmed', <String, Object?>{'via': _snake(via)});

  Future<void> voiceListSet(VoiceListMode mode) =>
      _log('alexa_voice_list_set', <String, Object?>{'mode': _snake(mode)});

  Future<void> connectCompleted(AnalyticsEntryPoint entryPoint, {required bool usedFallback}) => _log(
        'alexa_connect_completed',
        <String, Object?>{'entry_point': _snake(entryPoint), 'used_fallback': usedFallback},
      );

  Future<void> fallbackShown(FallbackReason reason) =>
      _log('alexa_fallback_shown', <String, Object?>{'reason': _snake(reason)});

  Future<void> fallbackSigninDone() => _log('alexa_fallback_signin_done');

  Future<void> connectFailed(ConnectStageParam stage, ConnectFailureReason reason) => _log(
        'alexa_connect_failed',
        <String, Object?>{'stage': _snake(stage), 'reason': _snake(reason)},
      );

  Future<void> connectAbandoned(ConnectStageParam lastStage) =>
      _log('alexa_connect_abandoned', <String, Object?>{'last_stage': _snake(lastStage)});

  Future<void> reconciliationShown() => _log('alexa_reconciliation_shown');

  Future<void> reconciliationResolved(ReconciliationChoice choice) =>
      _log('alexa_reconciliation_resolved', <String, Object?>{'choice': _snake(choice)});

  Future<void> disconnected(AnalyticsEntryPoint from) =>
      _log('alexa_disconnected', <String, Object?>{'from': _snake(from)});

  Future<void> voiceListChanged(AnalyticsEntryPoint from) =>
      _log('alexa_voice_list_changed', <String, Object?>{'from': _snake(from)});
}
