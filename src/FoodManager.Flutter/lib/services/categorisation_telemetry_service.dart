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
import 'shared_name_cleaner.dart';
import 'shopping_list_repository.dart';

/// Records how good each Categorisation turned out to be (spec 033, data-model.md).
///
/// The suggestion is stored on the Item when it is added (or filed on a voice sync), so a move is
/// attributed to it even after the app was closed. Outcomes go to GA4 and, through the outbox, to our
/// server, only while analytics consent is on. Separately, while "Help improve categorisation" is on,
/// the names of Items it got wrong or was not sure about are queued for our server. Nothing here touches the network or throws: every
/// call is safe to leave unawaited from a page.
///
/// [itemAdded], [itemMoved] and [itemsDiscarded] queue their write of the Item's suggestion before
/// their first `await`, so they take effect ahead of a change saved straight after (the list store
/// serialises writes). A list that has gone is treated like an Item that has gone.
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

  /// The "Help improve categorisation" toggle. Turning it off drops every name still queued.
  Future<void> setShareNames(bool share) async {
    await _settings.setShareCategorisationNames(share);
    if (!share) await _outbox.removeWhereType(OutboxRepository.sharedNameType);
  }

  /// The user struck [item] through.
  Future<void> itemStruck(String listId, ShoppingItem item) => _guarded(() => _shareUnfiled(listId, item));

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
              SuggestionState.notSure || SuggestionState.unfiled => s.copyWith(state: SuggestionState.filed),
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
        } else {
          // The window had passed before the timer ran (the app was asleep).
          if (pending) await _record(CategorisationOutcome.accepted, after);
          await _record(null, after, fromKey: from, toKey: to);
        }
        // A name already shared as unfiled is not sent again.
        if (before!.state == SuggestionState.unfiled) return;
        final bool wasNotSure = before!.state == SuggestionState.notSure;
        await _share(item, after, outcome: wasNotSure ? 'not_sure_filed' : 'corrected', fromKey: from, toKey: to);
      });

  /// The user Deleted [item]. See [itemsDiscarded].
  Future<void> itemDiscarded(String listId, ShoppingItem item) => itemsDiscarded(listId, <ShoppingItem>[item]);

  /// [items] are being removed: a Delete, the auto-delete of collected Items or a list's Delete.
  /// Call before the removal is saved. The first thing this does, before any `await`, is queue the
  /// write that reads and settles their suggestions, so it lands ahead of the removal and nobody
  /// has to wait for it.
  Future<void> itemsDiscarded(String listId, List<ShoppingItem> items) => _guarded(() async {
        final List<ShoppingItem> leaving = List<ShoppingItem>.of(items);
        final Map<String, CategorisationSuggestion> stored = await _repository(listId).settleSuggestions(
          <String>{for (final ShoppingItem item in leaving) item.id},
          (CategorisationSuggestion s) =>
              s.state == SuggestionState.pending ? s.copyWith(state: SuggestionState.resolved) : s,
        );
        for (final ShoppingItem item in leaving) {
          final CategorisationSuggestion? before = stored[item.id];
          if (before == null) continue;
          _timers.remove(item.id)?.cancel();
          // The in-memory Item is what an undo puts back, so it carries what has been recorded.
          if (before.state == SuggestionState.pending) {
            final CategorisationSuggestion resolved = before.copyWith(state: SuggestionState.resolved);
            item.suggestion = resolved;
            await _record(CategorisationOutcome.accepted, resolved);
            continue;
          }
          item.suggestion = before;
          if (before.state == SuggestionState.notSure &&
              item.categoryId == kUncategorizedId &&
              await _settings.getShareCategorisationNames()) {
            final CategorisationSuggestion unfiled = before.copyWith(state: SuggestionState.unfiled);
            item.suggestion = unfiled;
            await _share(item, unfiled, outcome: 'unfiled', fromKey: categoryKeyFor(kUncategorizedId));
          }
        }
      });

  /// A not-sure Item the user is done with without ever filing it. Left as it is while sharing is
  /// off, so it can still be shared if the toggle is on the next time.
  Future<void> _shareUnfiled(String listId, ShoppingItem item) async {
    if (item.categoryId != kUncategorizedId || !await _settings.getShareCategorisationNames()) return;
    final CategorisationSuggestion? after = await _repository(listId).updateSuggestion(
      item.id,
      (CategorisationSuggestion? s) =>
          s?.state == SuggestionState.notSure ? s!.copyWith(state: SuggestionState.unfiled) : null,
    );
    if (after == null) return;
    item.suggestion = after;
    await _share(item, after, outcome: 'unfiled', fromKey: categoryKeyFor(kUncategorizedId));
  }

  /// Queues the Item's current name (spec 033, contracts/shared-names-api.md). No identifier.
  Future<void> _share(
    ShoppingItem item,
    CategorisationSuggestion s, {
    required String outcome,
    required String fromKey,
    String? toKey,
  }) async {
    final String? name = cleanSharedName(item.name);
    if (name == null) return;
    final String version = await _appVersion();
    if (!await _settings.getShareCategorisationNames()) return;
    await _outbox.enqueue(OutboxRepository.sharedNameType, <String, dynamic>{
      'schema': 1,
      'name': name,
      'outcome': outcome,
      'fromKey': fromKey,
      if (toKey != null) 'toKey': toKey,
      'similarity': roundToStep(s.similarity),
      'source': s.source.wire,
      'exactSeedMatch': s.exactSeedMatch,
      'modelSha': s.modelSha,
      'seedSha': s.seedSha,
      'addPath': s.addPath.wire,
      'appVersion': version,
    });
    _onEnqueued?.call();
  }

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
    final String? nearest = outcome == CategorisationOutcome.notSure ? s.nearestKey : null;
    final ConfidenceBucket bucket = ConfidenceBucket.bucketFor(s.similarity);
    final String version = await _appVersion();
    // Consent can have been withdrawn while the above was read.
    if (!_analytics.enabled) return;

    if (outcome == null) {
      await _analytics.lateCorrection(details, bucket, from: fromKey!, to: toKey!, secondsSinceAdd: seconds);
    } else {
      await _analytics.categorisationOutcome(outcome, bucket, seconds,
          details: details, chosen: toKey, nearest: nearest);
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
      if (nearest != null) 'nearestKey': nearest,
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
