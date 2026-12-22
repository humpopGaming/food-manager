import 'dart:async';

import 'package:package_info_plus/package_info_plus.dart';

import '../models/categorisation_suggestion.dart';
import '../models/category.dart';
import '../models/shopping_item.dart';
import '../models/shopping_list.dart';
import 'analytics_service.dart';
import 'category_keys.dart';
import 'error_reporting_service.dart' show ErrorReporter;
import 'list_repository.dart';
import 'outbox_repository.dart';
import 'settings_service.dart';
import 'shopping_list_repository.dart';

/// Records how good each Categorisation turned out to be (spec 033, data-model.md).
///
/// The suggestion is stored on the Item when it is added (or filed on a voice sync), so a move is
/// attributed to it even after the app was closed. Outcomes go to GA4 and, through the outbox, to our
/// server, only while analytics consent is on. Nothing here touches the network or throws: every
/// call is safe to leave unawaited from a page.
///
/// Each method writes the Item's new state before its first `await`, so calls take effect in the
/// order they are made (the list store serialises writes).
class CategorisationTelemetryService {
  CategorisationTelemetryService({
    required AnalyticsService analytics,
    required SettingsService settings,
    required OutboxRepository outbox,
    required ListRepository listRepository,
    required Future<List<Category>> Function() categories,
    required Future<int> Function() correctionCount,
    Future<String> Function()? appVersion,
    Duration observationWindow = const Duration(minutes: 2),
    DateTime Function()? now,
    ErrorReporter? onError,
    void Function()? onEnqueued,
  })  : _analytics = analytics,
        _settings = settings,
        _outbox = outbox,
        _listRepository = listRepository,
        _categories = categories,
        _correctionCount = correctionCount,
        _appVersion = appVersion ?? _packageVersion,
        _window = observationWindow,
        _now = now ?? DateTime.now,
        _onError = onError,
        _onEnqueued = onEnqueued {
    _analytics.onEnabledChanged = _onAnalyticsConsent;
  }

  final AnalyticsService _analytics;
  final SettingsService _settings;
  final OutboxRepository _outbox;
  final ListRepository _listRepository;
  final Future<List<Category>> Function() _categories;
  final Future<int> Function() _correctionCount;
  final Future<String> Function() _appVersion;
  final Duration _window;
  final DateTime Function() _now;
  final ErrorReporter? _onError;
  final void Function()? _onEnqueued;

  final Map<String, Timer> _timers = <String, Timer>{};
  bool _disposed = false;

  static Future<String> _packageVersion() async {
    try {
      final PackageInfo info = await PackageInfo.fromPlatform();
      return '${info.version}+${info.buildNumber}';
    } catch (_) {
      return 'unknown';
    }
  }

  ShoppingListRepository _repository(String listId) =>
      ShoppingListRepository(listId: listId, listRepository: _listRepository);

  /// Resolves what expired while the app was closed and watches what is still inside its window.
  Future<void> start() => _guarded(() async {
        for (final ShoppingList list in await _listRepository.getAllOrdered()) {
          for (final ShoppingItem item in list.items) {
            final CategorisationSuggestion? s = item.suggestion;
            if (s == null || s.state != SuggestionState.pending) continue;
            final Duration left = s.addedAt.add(_window).difference(_now().toUtc());
            if (left > Duration.zero) {
              _watch(list.id, item.id, left);
            } else {
              await _resolve(list.id, item.id);
            }
          }
        }
      });

  void dispose() {
    _disposed = true;
    for (final Timer timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
  }

  /// Categorisation put [item] where [result] says: an add, or a voice Item filed on sync.
  Future<void> itemAdded(
    String listId,
    ShoppingItem item,
    CategorisationResult result, {
    AddPath addPath = AddPath.typed,
  }) =>
      _guarded(() async {
        final bool sure = result.categoryId != kUncategorizedId;
        final String? nearest = result.nearestCategoryId;
        final CategorisationSuggestion suggestion = CategorisationSuggestion(
          categoryId: result.categoryId,
          categoryKey: categoryKeyFor(result.categoryId),
          nearestKey: nearest == null ? null : categoryKeyFor(nearest),
          similarity: result.similarity,
          margin: result.margin,
          source: result.source,
          exactSeedMatch: result.exactSeedMatch,
          modelSha: result.modelSha,
          seedSha: result.seedSha,
          addPath: addPath,
          addedAt: _now().toUtc(),
          state: sure ? SuggestionState.pending : SuggestionState.notSure,
          outcomesDropped: !_analytics.enabled,
        );
        final CategorisationSuggestion? stored = await _repository(listId).updateSuggestion(
          item.id,
          (CategorisationSuggestion? old) {
            // A voice Item left Uncategorised is tried again on every sync: only a first Category
            // replaces what was stored.
            if (old == null) return suggestion;
            return sure && old.state == SuggestionState.notSure && old.addPath == AddPath.voiceSync
                ? suggestion
                : null;
          },
        );
        if (stored == null) return;
        item.suggestion = stored;
        if (sure) {
          _watch(listId, item.id, _window);
        } else {
          await _record(CategorisationOutcome.notSure, stored);
        }
      });

  /// The user moved [item] to another Category (edit sheet or drag).
  Future<void> itemMoved(
    String listId,
    ShoppingItem item, {
    required String fromCategoryId,
    required String toCategoryId,
  }) =>
      _guarded(() async {
        if (fromCategoryId == toCategoryId) return;
        CategorisationSuggestion? before;
        bool insideWindow = false;
        final CategorisationSuggestion? after = await _repository(listId).updateSuggestion(
          item.id,
          (CategorisationSuggestion? s) {
            // Only the first move away from where Categorisation put it says anything about it.
            if (s == null || s.categoryId != fromCategoryId) return null;
            before = s;
            insideWindow = _now().toUtc().difference(s.addedAt) < _window;
            return switch (s.state) {
              SuggestionState.pending || SuggestionState.resolved => s.copyWith(state: SuggestionState.moved),
              SuggestionState.notSure => s.copyWith(state: SuggestionState.filed),
              _ => null,
            };
          },
        );
        if (after == null) return;
        item.suggestion = after;
        _timers.remove(item.id)?.cancel();

        final String from = categoryKeyFor(fromCategoryId);
        final String to = categoryKeyFor(toCategoryId);
        final bool pending = before!.state == SuggestionState.pending;
        if (pending && insideWindow) {
          await _record(CategorisationOutcome.corrected, after, fromKey: from, toKey: to);
          return;
        }
        // The window had passed before the timer ran (the app was asleep).
        if (pending) await _record(CategorisationOutcome.accepted, after);
        await _record(null, after, fromKey: from, toKey: to);
      });

  /// The user Deleted [item]. Called before the Delete is saved.
  Future<void> itemDiscarded(String listId, ShoppingItem item) => _guarded(() async {
        final CategorisationSuggestion? after = await _repository(listId).updateSuggestion(
          item.id,
          (CategorisationSuggestion? s) =>
              s?.state == SuggestionState.pending ? s!.copyWith(state: SuggestionState.resolved) : null,
        );
        if (after == null) return;
        item.suggestion = after;
        _timers.remove(item.id)?.cancel();
        await _record(CategorisationOutcome.accepted, after);
      });

  void _watch(String listId, String itemId, Duration left) {
    if (_disposed) return;
    _timers.remove(itemId)?.cancel();
    _timers[itemId] = Timer(left, () => unawaited(_guarded(() => _resolve(listId, itemId))));
  }

  Future<void> _resolve(String listId, String itemId) async {
    _timers.remove(itemId)?.cancel();
    final CategorisationSuggestion? after = await _repository(listId).updateSuggestion(
      itemId,
      (CategorisationSuggestion? s) =>
          s?.state == SuggestionState.pending ? s!.copyWith(state: SuggestionState.resolved) : null,
    );
    if (after != null) await _record(CategorisationOutcome.accepted, after);
  }

  /// Records one outcome to GA4 and the outbox. A null [outcome] is a late correction.
  Future<void> _record(
    CategorisationOutcome? outcome,
    CategorisationSuggestion s, {
    String? fromKey,
    String? toKey,
  }) async {
    if (s.outcomesDropped || !_analytics.enabled) return;
    final int seconds = outcome == CategorisationOutcome.notSure
        ? 0
        : _now().toUtc().difference(s.addedAt).inSeconds.clamp(0, 1 << 31);
    final int categoryCount = (await _categories()).where((Category c) => c.id != kUncategorizedId).length;
    final CategorisationDetails details = CategorisationDetails(
      source: s.source.wire,
      similarity: s.similarity,
      margin: s.margin,
      exactSeed: s.exactSeedMatch,
      modelV: s.modelSha,
      seedV: s.seedSha,
      addPath: s.addPath.wire,
      suggested: s.categoryKey,
      categories: categoriesBucket(categoryCount),
      corrections: correctionsBucket(await _correctionCount()),
    );
    final ConfidenceBucket bucket = ConfidenceBucket.bucketFor(s.similarity);
    final String version = await _appVersion();
    // Consent can have been withdrawn while the above was read.
    if (!_analytics.enabled) return;

    if (outcome == null) {
      await _analytics.lateCorrection(details, bucket, from: fromKey!, to: toKey!, secondsSinceAdd: seconds);
    } else {
      await _analytics.categorisationOutcome(outcome, bucket, seconds, details: details, chosen: toKey);
    }
    await _outbox.enqueue(OutboxRepository.categorisationOutcomeType, <String, dynamic>{
      'schema': 1,
      'outcome': switch (outcome) {
        null => 'late_correction',
        CategorisationOutcome.accepted => 'accepted',
        CategorisationOutcome.corrected => 'corrected',
        CategorisationOutcome.notSure => 'not_sure',
      },
      'source': details.source,
      'similarity': roundToStep(s.similarity),
      'margin': roundToStep(s.margin),
      'exactSeedMatch': s.exactSeedMatch,
      'modelSha': s.modelSha,
      'seedSha': s.seedSha,
      'addPath': details.addPath,
      'suggestedKey': s.categoryKey,
      if (fromKey != null) 'fromKey': fromKey,
      if (toKey != null) 'toKey': toKey,
      'categoriesBucket': details.categories,
      'correctionsBucket': details.corrections,
      'secondsSinceAdd': seconds,
      'appVersion': version,
    });
    _onEnqueued?.call();
  }

  /// No consent, nothing sent later: queued outcomes go and pending ones are never recorded.
  Future<void> _onAnalyticsConsent(bool enabled) => _guarded(() async {
        if (enabled) return;
        for (final ShoppingList list in await _listRepository.getAllOrdered()) {
          for (final ShoppingItem item in list.items) {
            if (item.suggestion?.state != SuggestionState.pending) continue;
            await _repository(list.id).updateSuggestion(
              item.id,
              (CategorisationSuggestion? s) => s?.copyWith(outcomesDropped: true),
            );
          }
        }
        await _outbox.removeWhereType(OutboxRepository.categorisationOutcomeType);
      });

  Future<void> _guarded(Future<void> Function() action) async {
    try {
      await action();
    } catch (error, stack) {
      // Quality data is never worth interrupting the user for.
      _onError?.call(error, stack, 'categorization.telemetry');
    }
  }
}
