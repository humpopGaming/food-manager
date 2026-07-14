import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;

import '../models/category.dart';
import 'embedder.dart';

/// Suggests a category for a new shopping item by comparing its embedding
/// against cached embeddings of each category's name. Dart port of
/// `EmbeddingCategorizationService` from the original app: L2-normalized
/// vectors, cosine similarity, threshold 0.35, Uncategorized as the fallback.
class AiCategorizationService {
  AiCategorizationService(this._embedder);

  static const double _confidenceThreshold = 0.35;

  final Embedder _embedder;
  Map<String, List<double>> _categoryEmbeddings = <String, List<double>>{};
  Set<String> _cachedCategoryIds = <String>{};

  Future<String> suggestCategory(String itemName, List<Category> categories) async {
    if (itemName.trim().isEmpty) {
      return kUncategorizedId;
    }

    await _ensureCategoryEmbeddings(categories);

    final List<double> itemEmbedding = await _embedder.embed(itemName.trim());
    debugPrint('DragDebug embed "$itemName" -> length ${itemEmbedding.length}');
    if (itemEmbedding.isEmpty) {
      debugPrint('DragDebug itemEmbedding empty, returning Uncategorized');
      return kUncategorizedId;
    }
    final List<double> normalized = _normalize(itemEmbedding);

    String bestId = kUncategorizedId;
    double bestScore = _confidenceThreshold;

    for (final MapEntry<String, List<double>> entry in _categoryEmbeddings.entries) {
      final double score = _dot(normalized, entry.value);
      debugPrint('DragDebug categorize "$itemName" vs ${entry.key}: $score');
      if (score > bestScore) {
        bestScore = score;
        bestId = entry.key;
      }
    }
    debugPrint('DragDebug categorize "$itemName" chose $bestId (threshold $_confidenceThreshold)');
    return bestId;
  }

  Future<void> _ensureCategoryEmbeddings(List<Category> categories) async {
    final List<Category> scoreable = categories.where((Category c) => c.id != kUncategorizedId).toList();
    final Set<String> incomingIds = scoreable.map((Category c) => c.id).toSet();
    if (incomingIds.length == _cachedCategoryIds.length && incomingIds.containsAll(_cachedCategoryIds)) {
      return;
    }

    final Map<String, List<double>> newEmbeddings = <String, List<double>>{};
    for (final Category category in scoreable) {
      final List<double> embedding = await _embedder.embed(category.name.replaceAll('&', 'and'));
      debugPrint('DragDebug embed category "${category.name}" -> length ${embedding.length}');
      if (embedding.isEmpty) {
        debugPrint('DragDebug category embedding empty for "${category.name}", aborting cache build');
        return; // Model unavailable — skip caching, matches original service.
      }
      newEmbeddings[category.id] = _normalize(embedding);
    }
    _categoryEmbeddings = newEmbeddings;
    _cachedCategoryIds = incomingIds;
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
