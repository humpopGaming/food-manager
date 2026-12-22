import 'dart:math' as math;

import '../models/categorisation_suggestion.dart';
import '../models/category.dart';
import '../models/category_correction.dart';
import 'category_matcher.dart';
import 'correction_service.dart';
import 'embedder.dart';
import 'error_reporting_service.dart' show ErrorReporter;
import 'seed_dictionary.dart';

/// Suggests a category for a new shopping item by running a weighted k-NN
/// vote (`matchCategory`) over a pool assembled from three sources of
/// descending trust (research.md §1/§2):
///
///  - the user's own past corrections (weight 1.0)
///  - a curated seed grocery dictionary, mapped onto the user's categories
///    (weight 0.7)
///  - the category's own name (weight 0.5) — today's behaviour, retained as
///    a permanent floor
///
/// Public signature is unchanged from the pre-feature version — only the
/// internals are replaced (`contracts/category-matcher.md`).
class AiCategorizationService {
  AiCategorizationService(
    this._embedder, {
    required CorrectionService correctionService,
    Future<SeedDictionary> Function()? seedDictionaryLoader,
    ErrorReporter? onError,
  })  : _onError = onError,
        _correctionService = correctionService,
        _seedDictionaryLoader = seedDictionaryLoader ?? SeedDictionary.load;

  final Embedder _embedder;
  final ErrorReporter? _onError;
  final CorrectionService _correctionService;
  final Future<SeedDictionary> Function() _seedDictionaryLoader;

  Map<String, List<double>> _categoryNameEmbeddings = <String, List<double>>{};
  Set<String> _cachedCategoryKey = <String>{};
  Map<String, String> _labelToCategoryId = <String, String>{};

  SeedDictionary? _seedDictionary;
  Future<SeedDictionary>? _seedDictionaryFuture;

  Future<String> suggestCategory(String itemName, List<Category> categories) async =>
      (await suggestCategoryWithConfidence(itemName, categories)).categoryId;

  /// Same suggestion as [suggestCategory], plus the match's top cosine similarity — needed
  /// by `CategorisationTelemetryService` (spec 018) to bucket `categorisation_outcome`'s
  /// `confidence_bucket` parameter. Added as a sibling rather than changing
  /// [suggestCategory]'s return type, to keep that pre-existing public signature (and
  /// every call site/test not concerned with confidence) untouched.
  Future<({String categoryId, double similarity})> suggestCategoryWithConfidence(
    String itemName,
    List<Category> categories,
  ) async {
    final CategoryMatch? match = await _match(itemName, categories);
    return (categoryId: match?.categoryId ?? kUncategorizedId, similarity: match?.topSimilarity ?? 0.0);
  }

  /// The same suggestion as [suggestCategory] with what decided it, for the categorisation quality
  /// data (spec 033).
  Future<CategorisationResult> suggestWithDetails(String itemName, List<Category> categories) async {
    final CategoryMatch? match = await _match(itemName, categories);
    // Without a match the add must not wait for the dictionary to load.
    final SeedDictionary? seeds = match == null ? _seedDictionary : await _ensureSeedDictionary();
    final String name = itemName.trim().toLowerCase();
    return CategorisationResult(
      categoryId: match?.categoryId ?? kUncategorizedId,
      similarity: match?.nearestSimilarity ?? 0,
      margin: match?.margin ?? 0,
      source: switch (match?.winningSource) {
        NeighborSource.correction => SuggestionSource.correction,
        NeighborSource.seed => SuggestionSource.seed,
        NeighborSource.categoryName => SuggestionSource.categoryName,
        null => SuggestionSource.none,
      },
      nearestCategoryId: match?.nearestCategoryId,
      exactSeedMatch: seeds?.entries.any((SeedEntry e) => e.name.trim().toLowerCase() == name) ?? false,
      modelSha: seeds?.modelSha ?? 'unknown',
      seedSha: seeds?.seedSha ?? 'unknown',
    );
  }

  /// Null when there is nothing to match: a blank name, or no embedding.
  Future<CategoryMatch?> _match(String itemName, List<Category> categories) async {
    if (itemName.trim().isEmpty) {
      return null;
    }

    await _ensureCategoryEmbeddings(categories);

    final List<double> rawEmbedding = await _embedder.embed(itemName.trim());
    if (rawEmbedding.isEmpty) {
      // The embedder returns empty only when its model/worker failed to load — the on-device
      // categorisation feature is then down for this session. (Deduped by the reporter.)
      _onError?.call(StateError('Embedder returned no vector (model failed to load)'), StackTrace.current,
          'categorization.embedder_unavailable');
      return null;
    }
    final List<double> itemEmbedding = _normalize(rawEmbedding);

    final List<Neighbor> pool = await _buildPool(categories);

    return matchCategory(itemEmbedding: itemEmbedding, pool: pool);
  }

  Future<List<Neighbor>> _buildPool(List<Category> categories) async {
    final Set<String> validCategoryIds =
        categories.where((Category c) => c.id != kUncategorizedId).map((Category c) => c.id).toSet();

    final List<Neighbor> pool = <Neighbor>[];

    // Category names — always present, permanent floor (weight 0.5).
    for (final MapEntry<String, List<double>> entry in _categoryNameEmbeddings.entries) {
      pool.add(Neighbor(categoryId: entry.key, embedding: entry.value, source: NeighborSource.categoryName));
    }

    // Corrections — weight 1.0. Only those with a valid embedding whose
    // correctedCategoryId still exists among the passed-in categories
    // (orphaned corrections are dropped — spec Edge Cases).
    final List<CategoryCorrection> corrections = await _correctionService.getAll();
    for (final CategoryCorrection correction in corrections) {
      final List<double>? embedding = correction.embedding;
      if (embedding == null || embedding.isEmpty) {
        continue;
      }
      if (!validCategoryIds.contains(correction.correctedCategoryId)) {
        continue;
      }
      pool.add(
        Neighbor(categoryId: correction.correctedCategoryId, embedding: embedding, source: NeighborSource.correction),
      );
    }

    // Seed items — weight 0.7. One neighbour per seed item whose label
    // resolved to a user category at cosine >= kLabelResolveThreshold (research.md §3).
    final SeedDictionary seedDictionary = await _ensureSeedDictionary();
    if (!seedDictionary.isEmpty && _labelToCategoryId.isNotEmpty) {
      for (final SeedEntry entry in seedDictionary.entries) {
        final String? categoryId = _labelToCategoryId[entry.label];
        if (categoryId == null) {
          continue;
        }
        pool.add(Neighbor(categoryId: categoryId, embedding: entry.embedding, source: NeighborSource.seed));
      }
    }

    return pool;
  }

  Future<SeedDictionary> _ensureSeedDictionary() async {
    final SeedDictionary? loaded = _seedDictionary;
    if (loaded != null) {
      return loaded;
    }
    final SeedDictionary dictionary = await (_seedDictionaryFuture ??= _seedDictionaryLoader());
    _seedDictionary = dictionary;
    if (loaded == null && dictionary.isEmpty) {
      // The loader degrades to empty on any corrupt/missing asset (it never throws); without this
      // the categorisation quality drop would be invisible. Reported once (the load is memoised).
      _onError?.call(StateError('Seed dictionary loaded empty'), StackTrace.current, 'categorization.seed_dictionary');
    }
    return dictionary;
  }

  Future<void> _ensureCategoryEmbeddings(List<Category> categories) async {
    final List<Category> scoreable = categories.where((Category c) => c.id != kUncategorizedId).toList();
    // Cache key includes the name, not just the id, so a rename invalidates
    // the cache (research.md §3 — the bug this fixes: the old id-only cache
    // key left a stale embedding cached forever after a rename).
    final Set<String> incomingKey = scoreable.map((Category c) => '${c.id} ${c.name}').toSet();
    if (incomingKey.length == _cachedCategoryKey.length && incomingKey.containsAll(_cachedCategoryKey)) {
      return;
    }

    final Map<String, List<double>> newEmbeddings = <String, List<double>>{};
    for (final Category category in scoreable) {
      final List<double> embedding = await _embedder.embed(category.name.replaceAll('&', 'and'));
      if (embedding.isEmpty) {
        return; // Model unavailable — skip caching, matches original service.
      }
      newEmbeddings[category.id] = _normalize(embedding);
    }
    _categoryNameEmbeddings = newEmbeddings;
    _cachedCategoryKey = incomingKey;

    // Recompute the label->category resolution alongside the name cache,
    // since it depends on the same category-name embeddings.
    await _recomputeLabelResolution();
  }

  Future<void> _recomputeLabelResolution() async {
    final SeedDictionary seedDictionary = await _ensureSeedDictionary();
    if (seedDictionary.isEmpty) {
      _labelToCategoryId = <String, String>{};
      return;
    }

    final Map<String, String> resolution = <String, String>{};
    for (int labelIndex = 0; labelIndex < seedDictionary.labels.length; labelIndex++) {
      final String label = seedDictionary.labels[labelIndex];
      final List<double> labelEmbedding = seedDictionary.labelEmbeddings[labelIndex];

      String? bestCategoryId;
      double bestSim = kLabelResolveThreshold;
      for (final MapEntry<String, List<double>> entry in _categoryNameEmbeddings.entries) {
        final double sim = _dot(labelEmbedding, entry.value);
        if (sim >= bestSim) {
          bestSim = sim;
          bestCategoryId = entry.key;
        }
      }
      if (bestCategoryId != null) {
        resolution[label] = bestCategoryId;
      }
    }
    _labelToCategoryId = resolution;
  }

  static List<double> _normalize(List<double> v) {
    final double magnitude = math.sqrt(v.fold<double>(0, (double sum, double x) => sum + x * x));
    if (magnitude < 1e-8) {
      return v;
    }
    return v.map((double x) => x / magnitude).toList();
  }

  static double _dot(List<double> a, List<double> b) {
    double sum = 0;
    final int len = math.min(a.length, b.length);
    for (int i = 0; i < len; i++) {
      sum += a[i] * b[i];
    }
    return sum;
  }
}
