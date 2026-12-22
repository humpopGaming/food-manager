import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/category.dart';
import 'package:food_manager/services/category_matcher.dart';

/// A trivially-normalized 2D-in-384-slots-style vector for tests: real
/// vectors are 384-dim and L2-normalized, but the matcher only ever sums
/// componentwise, so short hand-built vectors (already unit length) exercise
/// every rule exactly the same way.
List<double> _v(double x, double y) => <double>[x, y];

Neighbor _n(String categoryId, List<double> embedding, NeighborSource source) =>
    Neighbor(categoryId: categoryId, embedding: embedding, source: source);

void main() {
  group('matchCategory', () {
    test('empty item embedding returns Uncategorized', () {
      final CategoryMatch match = matchCategory(
        itemEmbedding: <double>[],
        pool: <Neighbor>[_n('dairy', _v(1, 0), NeighborSource.categoryName)],
      );
      expect(match.categoryId, kUncategorizedId);
      expect(match.score, 0);
      expect(match.topSimilarity, 0);
    });

    test('empty pool returns Uncategorized', () {
      final CategoryMatch match = matchCategory(itemEmbedding: _v(1, 0), pool: <Neighbor>[]);
      expect(match.categoryId, kUncategorizedId);
    });

    test('neighbours with sim <= 0 are pruned', () {
      // Orthogonal (sim 0) and opposite (sim -1) neighbours must never win.
      final CategoryMatch match = matchCategory(
        itemEmbedding: _v(1, 0),
        pool: <Neighbor>[
          _n('orthogonal', _v(0, 1), NeighborSource.categoryName),
          _n('opposite', _v(-1, 0), NeighborSource.categoryName),
        ],
      );
      expect(match.categoryId, kUncategorizedId);
    });

    test('only the top k=5 neighbours contribute, across the whole pool', () {
      // Six neighbours in the same category with descending similarity;
      // with k=5 the 6th (weakest) contribution must not affect the score.
      final List<Neighbor> pool = <Neighbor>[
        _n('a', _v(1.0, 0.0), NeighborSource.categoryName),
        _n('a', _v(0.99, 0.01), NeighborSource.categoryName),
        _n('a', _v(0.98, 0.02), NeighborSource.categoryName),
        _n('a', _v(0.97, 0.03), NeighborSource.categoryName),
        _n('a', _v(0.96, 0.04), NeighborSource.categoryName),
        _n('a', _v(0.50, 0.50), NeighborSource.categoryName), // 6th — excluded by k=5
      ];
      final CategoryMatch withSixth = matchCategory(itemEmbedding: _v(1, 0), pool: pool, k: 5);
      final CategoryMatch withoutSixth =
          matchCategory(itemEmbedding: _v(1, 0), pool: pool.sublist(0, 5), k: 5);
      expect(withSixth.score, closeTo(withoutSixth.score, 1e-9));
    });

    test('score accumulates sim * weight over the selected neighbours', () {
      // Two neighbours of the same category, both same weight (categoryName=0.5):
      // score should be sum of (sim * 0.5) for each.
      final CategoryMatch match = matchCategory(
        itemEmbedding: _v(1, 0),
        pool: <Neighbor>[
          _n('a', _v(1, 0), NeighborSource.categoryName), // sim 1.0
          _n('a', _v(0.6, 0.8), NeighborSource.categoryName), // sim 0.6
        ],
      );
      expect(match.categoryId, 'a');
      expect(match.score, closeTo(1.0 * 0.5 + 0.6 * 0.5, 1e-9));
    });

    test('weight ordering: correction (1.0) beats seed (0.7) beats categoryName (0.5) at equal sim', () {
      final CategoryMatch match = matchCategory(
        itemEmbedding: _v(1, 0),
        pool: <Neighbor>[
          _n('nameCat', _v(1, 0), NeighborSource.categoryName),
          _n('seedCat', _v(1, 0), NeighborSource.seed),
          _n('correctionCat', _v(1, 0), NeighborSource.correction),
        ],
      );
      expect(match.categoryId, 'correctionCat');
    });

    test('threshold gates on the winners best raw cosine, not the weighted sum', () {
      // Five (0.6-cosine) categoryName neighbours for "weak" sum to
      // 5 * 0.6 * 0.5 = 1.5 in weighted score, and each individual sim (0.6)
      // clears kConfidenceThreshold (0.50), so this should win.
      final CategoryMatch above = matchCategory(
        itemEmbedding: _v(1, 0),
        pool: List<Neighbor>.generate(5, (_) => _n('weak', _v(0.6, _sqrt1m(0.6)), NeighborSource.categoryName)),
      );
      expect(above.categoryId, 'weak');

      // Gating reads the raw sim, not the accumulated score: 5 neighbours at
      // raw sim 0.49 (< 0.50 threshold) each have a weighted sum of
      // 5*0.49*0.5=1.2 — well above the threshold — but the category must
      // still be rejected as Uncategorized.
      final CategoryMatch below = matchCategory(
        itemEmbedding: _v(1, 0),
        pool: List<Neighbor>.generate(5, (_) => _n('weak', _v(0.49, _sqrt1m(0.49)), NeighborSource.categoryName)),
      );
      expect(below.categoryId, kUncategorizedId);
    });

    test('sub-threshold winner falls back to Uncategorized', () {
      final CategoryMatch match = matchCategory(
        itemEmbedding: _v(1, 0),
        pool: <Neighbor>[_n('a', _v(0.2, _sqrt1m(0.2)), NeighborSource.categoryName)],
      );
      expect(match.categoryId, kUncategorizedId);
      expect(match.score, 0);
      expect(match.topSimilarity, 0);
    });

    test('not-sure outcome: the 0.468 similarity gibberish scored on-device is Uncategorized', () {
      // Regression for "gibberish gets categorised": random letters scored
      // 0.468 against the old 0.35 threshold and got a real category. The
      // threshold is now 0.50, chosen from the on-device accuracy suite.
      final CategoryMatch match = matchCategory(
        itemEmbedding: _v(1, 0),
        pool: <Neighbor>[_n('dairy', _v(0.468, _sqrt1m(0.468)), NeighborSource.seed)],
      );
      expect(match.categoryId, kUncategorizedId);
      expect(match.topSimilarity, 0);
    });

    test('a similarity exactly at kConfidenceThreshold is still categorised', () {
      final CategoryMatch match = matchCategory(
        itemEmbedding: _v(1, 0),
        pool: <Neighbor>[_n('dairy', _v(kConfidenceThreshold, _sqrt1m(kConfidenceThreshold)), NeighborSource.seed)],
      );
      expect(match.categoryId, 'dairy');
    });

    test('result is deterministic under pool reordering', () {
      final List<Neighbor> pool = <Neighbor>[
        _n('a', _v(0.9, _sqrt1m(0.9)), NeighborSource.correction),
        _n('b', _v(0.95, _sqrt1m(0.95)), NeighborSource.seed),
        _n('c', _v(0.5, _sqrt1m(0.5)), NeighborSource.categoryName),
      ];
      final CategoryMatch forward = matchCategory(itemEmbedding: _v(1, 0), pool: pool);
      final CategoryMatch reversed = matchCategory(itemEmbedding: _v(1, 0), pool: pool.reversed.toList());
      expect(forward.categoryId, reversed.categoryId);
      expect(forward.score, closeTo(reversed.score, 1e-9));
    });

    test('tie-break: highest raw sim among winner contributors, then categoryId ascending', () {
      // Two categories, equal accumulated score (both single neighbour,
      // same weight source), but different raw sim -> higher sim wins.
      final CategoryMatch bySim = matchCategory(
        itemEmbedding: _v(1, 0),
        pool: <Neighbor>[
          _n('zzz', _v(0.9, _sqrt1m(0.9)), NeighborSource.categoryName),
          _n('aaa', _v(0.5, _sqrt1m(0.5)), NeighborSource.categoryName),
        ],
        k: 1,
      );
      expect(bySim.categoryId, 'zzz');

      // Exactly equal raw sim and equal score -> categoryId ascending.
      final CategoryMatch byId = matchCategory(
        itemEmbedding: _v(1, 0),
        pool: <Neighbor>[
          _n('zzz', _v(0.9, _sqrt1m(0.9)), NeighborSource.categoryName),
          _n('aaa', _v(0.9, _sqrt1m(0.9)), NeighborSource.categoryName),
        ],
      );
      expect(byId.categoryId, 'aaa');
    });

    test('short/mismatched-length vectors do not throw', () {
      expect(
        () => matchCategory(
          itemEmbedding: <double>[1, 0, 0],
          pool: <Neighbor>[_n('a', <double>[1, 0], NeighborSource.categoryName)],
        ),
        returnsNormally,
      );
    });

    test('k and threshold parameters are honoured explicitly', () {
      final CategoryMatch match = matchCategory(
        itemEmbedding: _v(1, 0),
        pool: <Neighbor>[_n('a', _v(0.5, _sqrt1m(0.5)), NeighborSource.categoryName)],
        threshold: 0.9,
      );
      expect(match.categoryId, kUncategorizedId); // 0.5 < custom threshold 0.9
    });
  });

  // Spec 033 (D-11): what decided the match, for the quality data. Results are unchanged.
  group('match details', () {
    test('winning source is that of the closest neighbour voting for the winner', () {
      final CategoryMatch match = matchCategory(itemEmbedding: _v(1, 0), pool: <Neighbor>[
        _n('a', _v(0.9, _sqrt1m(0.9)), NeighborSource.seed),
        _n('a', _v(0.8, _sqrt1m(0.8)), NeighborSource.correction),
        _n('b', _v(0.95, _sqrt1m(0.95)), NeighborSource.categoryName),
      ]);
      expect(match.categoryId, 'a');
      expect(match.winningSource, NeighborSource.seed);
      expect(match.nearestCategoryId, 'a');
      expect(match.nearestSimilarity, match.topSimilarity);
    });

    test('equally close neighbours credit the more trusted source', () {
      final CategoryMatch match = matchCategory(itemEmbedding: _v(1, 0), pool: <Neighbor>[
        _n('a', _v(1, 0), NeighborSource.categoryName),
        _n('a', _v(1, 0), NeighborSource.seed),
      ]);
      expect(match.winningSource, NeighborSource.seed);
    });

    test('margin is the top-two score gap over the winner score', () {
      final CategoryMatch match = matchCategory(itemEmbedding: _v(1, 0), pool: <Neighbor>[
        _n('a', _v(0.8, 0.6), NeighborSource.correction), // 0.8
        _n('b', _v(0.6, 0.8), NeighborSource.correction), // 0.6
      ]);
      expect(match.margin, closeTo(0.25, 1e-9));
    });

    test('margin is 1 when only one Category voted: there was no runner-up', () {
      final CategoryMatch match = matchCategory(
          itemEmbedding: _v(1, 0), pool: <Neighbor>[_n('a', _v(0.8, 0.6), NeighborSource.seed)]);
      expect(match.margin, 1);
    });

    test('margin is 0 when two Categories tie', () {
      final CategoryMatch match = matchCategory(itemEmbedding: _v(1, 0), pool: <Neighbor>[
        _n('a', _v(0.8, 0.6), NeighborSource.seed),
        _n('b', _v(0.8, 0.6), NeighborSource.seed),
      ]);
      expect(match.margin, 0);
    });

    test('below the threshold the nearest Category is still named', () {
      final CategoryMatch match = matchCategory(
          itemEmbedding: _v(1, 0), pool: <Neighbor>[_n('a', _v(0.4, _sqrt1m(0.4)), NeighborSource.seed)]);
      expect(match.categoryId, kUncategorizedId);
      expect(match.topSimilarity, 0);
      expect(match.nearestCategoryId, 'a');
      expect(match.nearestSimilarity, closeTo(0.4, 1e-6));
      expect(match.winningSource, NeighborSource.seed);
    });

    test('with no candidates there is no source and no nearest Category', () {
      final CategoryMatch match = matchCategory(itemEmbedding: _v(1, 0), pool: <Neighbor>[]);
      expect(match.winningSource, isNull);
      expect(match.nearestCategoryId, isNull);
      expect(match.margin, 0);
    });
  });

  group('Neighbor weight', () {
    test('weight is derived from source, never settable directly', () {
      expect(_n('a', _v(1, 0), NeighborSource.correction).weight, kCorrectionWeight);
      expect(_n('a', _v(1, 0), NeighborSource.seed).weight, kSeedWeight);
      expect(_n('a', _v(1, 0), NeighborSource.categoryName).weight, kCategoryNameWeight);
      expect(kCorrectionWeight, greaterThan(kSeedWeight));
      expect(kSeedWeight, greaterThan(kCategoryNameWeight));
    });
  });
}

double _sqrt1m(double x) {
  // sqrt(1 - x^2), so (x, _sqrt1m(x)) is unit length — makes cosine sim of
  // itemEmbedding=(1,0) against (x, sqrt(1-x^2)) exactly x.
  final double v = 1 - x * x;
  return v <= 0 ? 0 : _sqrtApprox(v);
}

double _sqrtApprox(double v) {
  double guess = v;
  for (int i = 0; i < 30; i++) {
    guess = 0.5 * (guess + v / guess);
  }
  return guess;
}
