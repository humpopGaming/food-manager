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
enum AnalyticsEntryPoint { listDrawer, settings, voiceListPrompt }

enum VoiceListMode { auto, manual }

/// Why a connect attempt failed — a closed set, no free text, no PII. [relinkInAlexa]: not linked,
/// but this account's link was removed here before, so Alexa still shows the skill as enabled and
/// the user has to disable and re-enable the skill there.
enum ConnectFailureReason { signInFailed, network, notLinked, relinkInAlexa, server }

/// The four one-time onboarding milestones (spec 018 FR-009).
enum AnalyticsMilestone { firstLaunch, firstList, firstItem, fifthItem }

/// Whether the user kept the AI's suggested category or corrected it, or Categorisation was
/// not sure (the Item stayed Uncategorised; spec 033).
enum CategorisationOutcome { accepted, corrected, notSure }

/// Rounds a similarity or margin to the nearest 0.05 (spec 033): no finer detail leaves the device.
double roundToStep(double value) => (value.clamp(0.0, 1.0) * 20).round() / 20;

/// What decided a suggestion (spec 033, contracts/categorisation-outcome-event.md). Keys and closed
/// values only: never an Item name, a Category name or an identifier.
class CategorisationDetails {
  const CategorisationDetails({
    required this.source,
    required this.similarity,
    required this.margin,
    required this.exactSeed,
    required this.modelV,
    required this.seedV,
    required this.addPath,
    required this.suggested,
    required this.categories,
    required this.corrections,
  });

  final String source;
  final double similarity;
  final double margin;
  final bool exactSeed;
  final String modelV;
  final String seedV;
  final String addPath;
  final String suggested;
  final String categories;
  final String corrections;

  Map<String, Object?> get _parameters => <String, Object?>{
        'source': source,
        'similarity': roundToStep(similarity),
        'margin': roundToStep(margin),
        // A string: firebase_analytics refuses a bool.
        'exact_seed': exactSeed.toString(),
        'model_v': modelV,
        'seed_v': seedV,
        'add_path': addPath,
        'suggested': suggested,
        'categories': categories,
        'corrections': corrections,
      };
}

/// Confidence-bucket boundaries for `categorisation_outcome` (spec 018 §Clarifications
/// 2026-09-22): low 0.35–0.55, medium 0.55–0.75, high 0.75–1.0, off the original
/// 0.35 resolve floor. The item-level floor `kConfidenceThreshold` in `category_matcher.dart`
/// was later raised to 0.50 (not-sure outcome), so in practice the low bucket now spans
/// 0.50–0.55; the boundaries are kept so historical GA4 data stays comparable.
enum ConfidenceBucket {
  low,
  medium,
  high;

  static ConfidenceBucket bucketFor(double similarity) {
    if (similarity < 0.55) return ConfidenceBucket.low;
    if (similarity < 0.75) return ConfidenceBucket.medium;
    return ConfidenceBucket.high;
  }
}

/// Which control submitted an add-item action.
enum SubmitMethod { keyboard, button }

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

  /// Told when the user changes consent, so queued data can be dropped at once (spec 033).
  Future<void> Function(bool enabled)? onEnabledChanged;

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
    // Last: dropping what is queued is file work the toggle itself need not wait behind.
    await onEnabledChanged?.call(value);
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

  // ── Core-loop events (spec 018) ─────────────────────────────────────────────
  // See specs/012-alexa-connect-experience/contracts/analytics-events.md
  // §"Core-loop events (spec 018, added 2026-09-22)" for the full contract.

  Future<void> onboardingMilestone(AnalyticsMilestone milestone, int secondsSincePrevious) => _log(
        'onboarding_milestone',
        <String, Object?>{'milestone': _snake(milestone), 'seconds_since_previous': secondsSincePrevious},
      );

  Future<void> categorisationOutcome(
    CategorisationOutcome outcome,
    ConfidenceBucket confidenceBucket,
    int secondsSinceAdd, {
    CategorisationDetails? details,
    String? chosen,
    String? nearest,
  }) =>
      _log('categorisation_outcome', <String, Object?>{
        'outcome': _snake(outcome),
        'confidence_bucket': _snake(confidenceBucket),
        'seconds_since_add': secondsSinceAdd,
        ...?details?._parameters,
        if (chosen != null) 'chosen': chosen,
        if (nearest != null) 'nearest': nearest,
      });

  /// The first move of an Item after its outcome was already recorded (spec 033).
  Future<void> lateCorrection(
    CategorisationDetails details,
    ConfidenceBucket confidenceBucket, {
    required String from,
    required String to,
    required int secondsSinceAdd,
  }) =>
      _log('late_correction', <String, Object?>{
        'confidence_bucket': _snake(confidenceBucket),
        'seconds_since_add': secondsSinceAdd,
        ...details._parameters,
        'from': from,
        'to': to,
      });

  Future<void> itemAdded(SubmitMethod submitMethod, bool quantityTouched) => _log('item_added', <String, Object?>{
        'submit_method': _snake(submitMethod),
        // firebase_analytics asserts every parameter value is a String or num — a bare bool
        // throws (caught, but silently, by _log's catch-all, so the event was dropped every
        // time). 'true'/'false' as a string matches this file's existing convention of
        // snake_case string tokens for every other parameter anyway.
        'quantity_touched': quantityTouched.toString(),
      });

  Future<void> addAbandoned() => _log('add_abandoned');

  // ── The guided tour funnel ─────────────────────────────────────────────────

  /// `source`: `first_launch` or `settings`.
  Future<void> tourStarted(String source) => _log('tour_started', <String, Object?>{'source': source});

  /// Once for every step the user reaches, so the steps show where people drop off.
  Future<void> tourStep(String step, int stepNumber, int stepCount) => _log('tour_step',
      <String, Object?>{'step': step, 'step_number': stepNumber, 'step_count': stepCount});

  Future<void> tourCompleted(int stepCount) => _log('tour_completed', <String, Object?>{'step_count': stepCount});

  Future<void> tourSkipped(String step, int stepNumber, int stepCount) => _log('tour_skipped',
      <String, Object?>{'step': step, 'step_number': stepNumber, 'step_count': stepCount});
}
