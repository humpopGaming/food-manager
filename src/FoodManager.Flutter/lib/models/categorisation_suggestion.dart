/// What Categorisation suggested for an Item, kept on the device so a later move can be attributed
/// to it, across app restarts (spec 033, data-model.md). Never synced to other phones.
library;

/// What decided a suggestion.
enum SuggestionSource {
  correction('correction'),
  seed('seed'),
  categoryName('category_name'),
  none('none');

  const SuggestionSource(this.wire);
  final String wire;
}

/// How the Item arrived.
enum AddPath {
  typed('typed'),
  voiceSync('voice_sync');

  const AddPath(this.wire);
  final String wire;
}

/// `pending` → `resolved` → `moved`, or `notSure` → `filed`/`unfiled`. [unknown] is a value written by
/// a newer build: nothing more is recorded for it.
enum SuggestionState { pending, resolved, moved, notSure, filed, unfiled, unknown }

class CategorisationSuggestion {
  const CategorisationSuggestion({
    required this.categoryId,
    required this.categoryKey,
    this.nearestKey,
    required this.similarity,
    required this.margin,
    required this.source,
    required this.exactSeedMatch,
    required this.modelSha,
    required this.seedSha,
    required this.addPath,
    required this.addedAt,
    required this.state,
    this.outcomesDropped = false,
  });

  /// The suggested Category (device only; [categoryKey] is what is reported).
  final String categoryId;
  final String categoryKey;
  final String? nearestKey;
  final double similarity;
  final double margin;
  final SuggestionSource source;
  final bool exactSeedMatch;
  final String modelSha;
  final String seedSha;
  final AddPath addPath;
  final DateTime addedAt;
  final SuggestionState state;

  /// Analytics was off while this was pending: no outcome is ever recorded for it.
  final bool outcomesDropped;

  CategorisationSuggestion copyWith({SuggestionState? state, bool? outcomesDropped}) => CategorisationSuggestion(
        categoryId: categoryId,
        categoryKey: categoryKey,
        nearestKey: nearestKey,
        similarity: similarity,
        margin: margin,
        source: source,
        exactSeedMatch: exactSeedMatch,
        modelSha: modelSha,
        seedSha: seedSha,
        addPath: addPath,
        addedAt: addedAt,
        state: state ?? this.state,
        outcomesDropped: outcomesDropped ?? this.outcomesDropped,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'categoryId': categoryId,
        'categoryKey': categoryKey,
        if (nearestKey != null) 'nearestKey': nearestKey,
        'similarity': similarity,
        'margin': margin,
        'source': source.wire,
        'exactSeedMatch': exactSeedMatch,
        'modelSha': modelSha,
        'seedSha': seedSha,
        'addPath': addPath.wire,
        'addedAt': addedAt.toUtc().toIso8601String(),
        'state': state.name,
        if (outcomesDropped) 'outcomesDropped': true,
      };

  /// Null for anything unreadable: a bad suggestion must never stop a Shopping List loading.
  static CategorisationSuggestion? tryParse(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    try {
      return CategorisationSuggestion(
        categoryId: json['categoryId'] as String,
        categoryKey: json['categoryKey'] as String,
        nearestKey: json['nearestKey'] as String?,
        similarity: (json['similarity'] as num).toDouble(),
        margin: (json['margin'] as num).toDouble(),
        source: SuggestionSource.values.firstWhere(
          (SuggestionSource s) => s.wire == json['source'],
          orElse: () => SuggestionSource.none,
        ),
        exactSeedMatch: json['exactSeedMatch'] as bool,
        modelSha: json['modelSha'] as String,
        seedSha: json['seedSha'] as String,
        addPath: json['addPath'] == AddPath.voiceSync.wire ? AddPath.voiceSync : AddPath.typed,
        addedAt: DateTime.parse(json['addedAt'] as String),
        state: SuggestionState.values.firstWhere(
          (SuggestionState s) => s.name == json['state'],
          orElse: () => SuggestionState.unknown,
        ),
        outcomesDropped: json['outcomesDropped'] as bool? ?? false,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Everything one run of Categorisation decided (not persisted as such).
class CategorisationResult {
  const CategorisationResult({
    required this.categoryId,
    required this.similarity,
    required this.margin,
    required this.source,
    required this.nearestCategoryId,
    required this.exactSeedMatch,
    required this.modelSha,
    required this.seedSha,
  });

  final String categoryId;

  /// Best raw cosine; for "not sure", that of [nearestCategoryId].
  final double similarity;
  final double margin;
  final SuggestionSource source;
  final String? nearestCategoryId;
  final bool exactSeedMatch;
  final String modelSha;
  final String seedSha;
}
