import '../models/category.dart';

/// Where a [Neighbor] in the k-NN candidate pool came from. Determines its
/// [Neighbor.weight] — see `contracts/category-matcher.md` and
/// `research.md` §2/§3 for why these three sources and this ordering.
enum NeighborSource { correction, seed, categoryName }

const int kNeighborCount = 5;
/// Minimum raw cosine for an item to be given a category at all; below it the
/// item is Uncategorised (the "not sure" outcome). Re-tuned 0.35 -> 0.50 after
/// random-letter strings scored up to 0.47 and were categorised. Chosen with the
/// on-device accuracy suite (`integration_test/categorization_accuracy_test.dart`):
/// real items sit at 0.47+ only for rare words (tilapia, fudge, clams), while
/// gibberish clusters at 0.35-0.47. A small number of genuine rare words are now
/// Uncategorised; a few gibberish strings (e.g. keyboard runs like "plokij")
/// still score above 0.50.
const double kConfidenceThreshold = 0.50;

/// Minimum cosine for a seed *label* to resolve to one of the user's categories
/// (`AiCategorizationService`). Deliberately separate from [kConfidenceThreshold]:
/// it gates which seed neighbours join the pool, not whether an item is categorised.
const double kLabelResolveThreshold = 0.35;

const double kCorrectionWeight = 1.0;
const double kSeedWeight = 0.7;
const double kCategoryNameWeight = 0.5;

/// One candidate vote in the k-NN pool. `weight` is derived from `source`,
/// never stored directly, so the weight ordering (correction > seed >
/// categoryName, FR-003) is structurally guaranteed rather than a value that
/// could accidentally be passed wrong at a call site.
class Neighbor {
  Neighbor({required this.categoryId, required this.embedding, required this.source});

  /// The category this neighbour votes for. Must refer to a category that
  /// currently exists — filtering orphaned corrections is the caller's job.
  final String categoryId;

  /// Already L2-normalized. `matchCategory` does not normalize.
  final List<double> embedding;

  final NeighborSource source;

  double get weight {
    switch (source) {
      case NeighborSource.correction:
        return kCorrectionWeight;
      case NeighborSource.seed:
        return kSeedWeight;
      case NeighborSource.categoryName:
        return kCategoryNameWeight;
    }
  }
}

/// The result of a `matchCategory` call.
class CategoryMatch {
  const CategoryMatch({required this.categoryId, required this.score, required this.topSimilarity});

  /// `kUncategorizedId` when nothing clears the confidence threshold.
  final String categoryId;

  /// The winning category's accumulated weighted sum.
  final double score;

  /// The best raw cosine similarity backing the winner — the value the
  /// confidence gate is actually applied to (research.md §2).
  final double topSimilarity;
}

const CategoryMatch _uncategorizedMatch = CategoryMatch(categoryId: kUncategorizedId, score: 0, topSimilarity: 0);

/// Pure, synchronous k-NN scoring core. No IO, no async, no Flutter imports —
/// see `contracts/category-matcher.md` for the full normative behaviour.
CategoryMatch matchCategory({
  required List<double> itemEmbedding,
  required List<Neighbor> pool,
  int k = kNeighborCount,
  double threshold = kConfidenceThreshold,
}) {
  if (itemEmbedding.isEmpty || pool.isEmpty) {
    return _uncategorizedMatch;
  }

  // sim = dot(itemEmbedding, neighbor.embedding), over min(length) — defensive
  // against a short/corrupt vector, never throws.
  final List<_ScoredNeighbor> scored = <_ScoredNeighbor>[];
  for (final Neighbor neighbor in pool) {
    final double sim = _dot(itemEmbedding, neighbor.embedding);
    if (sim <= 0) {
      continue; // Prune non-positive similarity.
    }
    scored.add(_ScoredNeighbor(neighbor, sim));
  }

  if (scored.isEmpty) {
    return _uncategorizedMatch;
  }

  // Select top k by sim descending; ties broken by categoryId ascending so
  // selection is stable and deterministic regardless of pool ordering.
  scored.sort((_ScoredNeighbor a, _ScoredNeighbor b) {
    final int simCompare = b.sim.compareTo(a.sim);
    if (simCompare != 0) {
      return simCompare;
    }
    return a.neighbor.categoryId.compareTo(b.neighbor.categoryId);
  });
  final List<_ScoredNeighbor> selected = scored.take(k).toList();

  // Accumulate score[categoryId] += sim * weight over the selected neighbours.
  final Map<String, double> scoreByCategory = <String, double>{};
  final Map<String, double> bestSimByCategory = <String, double>{};
  for (final _ScoredNeighbor s in selected) {
    final String id = s.neighbor.categoryId;
    scoreByCategory[id] = (scoreByCategory[id] ?? 0) + s.sim * s.neighbor.weight;
    final double? currentBest = bestSimByCategory[id];
    if (currentBest == null || s.sim > currentBest) {
      bestSimByCategory[id] = s.sim;
    }
  }

  // Rank: highest score wins; ties broken by (a) highest single raw sim
  // backing that category, then (b) categoryId ascending.
  String? winnerId;
  double winnerScore = double.negativeInfinity;
  double winnerBestSim = 0;
  for (final MapEntry<String, double> entry in scoreByCategory.entries) {
    final String id = entry.key;
    final double score = entry.value;
    final double bestSim = bestSimByCategory[id]!;
    if (winnerId == null ||
        score > winnerScore ||
        (score == winnerScore && bestSim > winnerBestSim) ||
        (score == winnerScore && bestSim == winnerBestSim && id.compareTo(winnerId) < 0)) {
      winnerId = id;
      winnerScore = score;
      winnerBestSim = bestSim;
    }
  }

  // Gate on the raw cosine, not the weighted sum (research.md §2).
  if (winnerId == null || winnerBestSim < threshold) {
    return _uncategorizedMatch;
  }

  return CategoryMatch(categoryId: winnerId, score: winnerScore, topSimilarity: winnerBestSim);
}

class _ScoredNeighbor {
  _ScoredNeighbor(this.neighbor, this.sim);
  final Neighbor neighbor;
  final double sim;
}

double _dot(List<double> a, List<double> b) {
  double sum = 0;
  final int len = a.length < b.length ? a.length : b.length;
  for (int i = 0; i < len; i++) {
    sum += a[i] * b[i];
  }
  return sum;
}
