import 'dart:io';
import 'dart:math' as math;

import 'error_reporting_service.dart';
import 'json_store.dart';

/// On-device record of what the user adds to their lists, used to suggest Items as they type
/// (premium `Feature.listPrediction`, #77). Private by construction: it lives in one JSON file
/// under the app documents directory and is never sent anywhere — no analytics event, no sync
/// payload, no server.
///
/// Each Item keeps a count, the time of its last add and an exponentially decayed score: every
/// add is worth 1, and a score loses half its value every [halfLife]. Ranking by that score is
/// "frequency weighted by recency" — an old habit fades and a new one takes over quickly — and it
/// needs only a few numbers per Item rather than every add's timestamp.
class PurchaseHistoryService {
  PurchaseHistoryService({DateTime Function()? now, ErrorReporter? onError})
    : _now = now ?? DateTime.now,
      _onError = onError,
      _store = JsonStore(fileName: 'purchase_history.json', seedAssetPath: 'assets/data/purchase_history.json');

  /// Bounds the file: past this many distinct Items the weakest are dropped.
  static const int maxItems = 300;

  static const Duration halfLife = Duration(days: 30);

  /// With no text typed, an Item must have been added at least this often to count as a habit.
  static const int _minAddsForHabit = 2;

  final DateTime Function() _now;
  final ErrorReporter? _onError;
  final JsonStore _store;

  /// Lower-cases, trims and collapses runs of whitespace, so "Oat  Milk " and "oat milk" are one Item.
  static String normalise(String name) => name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Notes one add of [name]. Call after the Item was really added, never on Delete.
  Future<void> record(String name) async {
    final String display = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    final String key = normalise(name);
    if (key.isEmpty) return;
    final DateTime now = _now().toUtc();
    try {
      await _store.update((Map<String, dynamic> doc) async {
        final Map<String, dynamic> items = _itemsOf(doc);
        final Map<String, dynamic>? existing = items[key] as Map<String, dynamic>?;
        final _Entry? previous = existing == null ? null : _Entry.fromJson(existing);
        items[key] = _Entry(display, (previous?.count ?? 0) + 1, (previous?.decayedTo(now) ?? 0) + 1, now).toJson();
        _prune(items, now);
        doc['items'] = items;
      });
    } catch (error, stack) {
      await _recover(error, stack, 'purchase_history.record');
    }
  }

  /// Up to [limit] Item names to suggest, best first. An empty [prefix] means "no text typed yet":
  /// only habitual Items. Otherwise an Item matches when its name, or any word in it, starts with
  /// [prefix]; names that start with it rank first. Items in [exclude] (already on the list) are
  /// left out. Never throws: an unreadable history just means no suggestions.
  Future<List<String>> suggest({String prefix = '', Set<String> exclude = const <String>{}, int limit = 5}) async {
    if (limit <= 0) return const <String>[];
    final String query = normalise(prefix);
    final Set<String> excluded = exclude.map(normalise).toSet();
    final DateTime now = _now().toUtc();
    final Map<String, dynamic> items;
    try {
      items = _itemsOf(await _store.read());
    } catch (error, stack) {
      await _recover(error, stack, 'purchase_history.suggest');
      return const <String>[];
    }

    final List<({String name, bool startsWith, double score})> matches =
        <({String name, bool startsWith, double score})>[];
    items.forEach((String key, dynamic value) {
      if (excluded.contains(key)) return;
      final _Entry entry = _Entry.fromJson(value as Map<String, dynamic>);
      if (query.isEmpty) {
        if (entry.count < _minAddsForHabit) return;
      } else if (!_matches(key, query)) {
        return;
      }
      matches.add((
        name: entry.name,
        startsWith: query.isNotEmpty && key.startsWith(query),
        score: entry.decayedTo(now),
      ));
    });
    matches.sort((a, b) {
      if (a.startsWith != b.startsWith) return a.startsWith ? -1 : 1;
      return b.score.compareTo(a.score);
    });
    return matches.take(limit).map((m) => m.name).toList();
  }

  /// How many distinct Items are remembered.
  Future<int> count() async {
    try {
      return _itemsOf(await _store.read()).length;
    } catch (_) {
      return 0;
    }
  }

  Future<void> clear() => _store.overwrite(<String, dynamic>{'items': <String, dynamic>{}});

  static bool _matches(String key, String query) => key.split(' ').any((String word) => word.startsWith(query));

  static Map<String, dynamic> _itemsOf(Map<String, dynamic> doc) =>
      Map<String, dynamic>.from((doc['items'] as Map<String, dynamic>?) ?? <String, dynamic>{});

  static void _prune(Map<String, dynamic> items, DateTime now) {
    if (items.length <= maxItems) return;
    final List<MapEntry<String, double>> ranked =
        items.entries
            .map(
              (MapEntry<String, dynamic> e) =>
                  MapEntry<String, double>(e.key, _Entry.fromJson(e.value as Map<String, dynamic>).decayedTo(now)),
            )
            .toList()
          ..sort((a, b) => a.value.compareTo(b.value));
    for (final MapEntry<String, double> weakest in ranked.take(items.length - maxItems)) {
      items.remove(weakest.key);
    }
  }

  /// A file that cannot be parsed is replaced by an empty history, so one bad write never turns the
  /// feature off for good. There is no network here, so nothing is a connectivity error; a plain
  /// disk error is skipped (it will recur or clear by itself) and everything else is reported.
  Future<void> _recover(Object error, StackTrace stack, String area) async {
    if (error is! FileSystemException) _onError?.call(error, stack, area);
    if (error is FormatException || error is TypeError) {
      try {
        await _store.overwrite(<String, dynamic>{'items': <String, dynamic>{}});
      } catch (_) {
        // Nothing more to do; suggestions stay empty until the next successful write.
      }
    }
  }
}

class _Entry {
  const _Entry(this.name, this.count, this.score, this.lastAt);

  factory _Entry.fromJson(Map<String, dynamic> json) => _Entry(
    json['name'] as String,
    (json['count'] as num).toInt(),
    (json['score'] as num).toDouble(),
    DateTime.parse(json['lastAt'] as String),
  );

  final String name;
  final int count;

  /// Decayed score as of [lastAt].
  final double score;
  final DateTime lastAt;

  double decayedTo(DateTime now) {
    final double halfLives = now.difference(lastAt).inMilliseconds / PurchaseHistoryService.halfLife.inMilliseconds;
    return halfLives <= 0 ? score : score * math.pow(0.5, halfLives);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'count': count,
    'score': score,
    'lastAt': lastAt.toUtc().toIso8601String(),
  };
}
