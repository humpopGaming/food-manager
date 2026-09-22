import 'dart:async';

import 'analytics_service.dart';

/// Fires `categorisation_outcome` for an item's AI-suggested category, resolving whether
/// the user accepted or corrected it (spec 018 §Clarifications 2026-09-22).
///
/// There's no explicit "confirm" action for acceptance, and recategorization
/// (`CorrectionService.record`) can happen at any point after add — not only right after,
/// via either the edit sheet or drag-reorder in `shopping_list_page.dart` — so a single
/// event can't be decided at add time. Instead: [suggested] starts a 2-minute observation
/// window per item; [corrected] cancels it and fires `outcome: corrected` immediately if
/// the item is still pending; if nothing calls [corrected] within the window, a timer
/// fires `outcome: accepted` on its own. A [corrected] call for an item with no pending
/// entry (added in a prior session, outside this tracker's in-memory state) is a no-op —
/// its original suggestion was never analytics-tracked, so there's no baseline outcome to
/// resolve.
class CategorisationOutcomeTracker {
  CategorisationOutcomeTracker(this._analytics, {Duration observationWindow = const Duration(minutes: 2)})
      : _observationWindow = observationWindow;

  final AnalyticsService _analytics;
  final Duration _observationWindow;
  final Map<String, _PendingSuggestion> _pending = <String, _PendingSuggestion>{};

  void suggested(String itemId, double similarity, DateTime addedAt) {
    _pending[itemId]?.timer.cancel();
    final ConfidenceBucket bucket = ConfidenceBucket.bucketFor(similarity);
    final Timer timer = Timer(_observationWindow, () => unawaited(_resolve(itemId, CategorisationOutcome.accepted)));
    _pending[itemId] = _PendingSuggestion(bucket: bucket, addedAt: addedAt, timer: timer);
  }

  Future<void> corrected(String itemId) => _resolve(itemId, CategorisationOutcome.corrected);

  /// Cancels every pending observation-window timer without firing
  /// `accepted` for any of them. Not used by production code (this
  /// tracker's timers are meant to outlive whichever page is currently
  /// open, for the app's whole process lifetime) — exists so tests that
  /// exercise the add flow can avoid leaving a real `Timer` pending past
  /// `tearDown`.
  void dispose() {
    for (final _PendingSuggestion pending in _pending.values) {
      pending.timer.cancel();
    }
    _pending.clear();
  }

  Future<void> _resolve(String itemId, CategorisationOutcome outcome) async {
    final _PendingSuggestion? pending = _pending.remove(itemId);
    if (pending == null) return; // no observation-window entry — nothing to resolve
    pending.timer.cancel();
    final int secondsSinceAdd = DateTime.now().toUtc().difference(pending.addedAt).inSeconds;
    await _analytics.categorisationOutcome(outcome, pending.bucket, secondsSinceAdd);
  }
}

class _PendingSuggestion {
  _PendingSuggestion({required this.bucket, required this.addedAt, required this.timer});
  final ConfidenceBucket bucket;
  final DateTime addedAt;
  final Timer timer;
}
