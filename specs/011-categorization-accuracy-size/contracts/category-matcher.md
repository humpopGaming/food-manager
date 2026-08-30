# Contract: `matchCategory` (k-NN scoring core)

**Feature**: `011-categorization-accuracy-size`
**File**: `src/FoodManager.Flutter/lib/services/category_matcher.dart`

The app-internal interface that `AiCategorizationService` depends on. Pure,
synchronous, dependency-free — no IO, no `async`, no Flutter imports — so it is
directly unit-testable with hand-built vectors.

---

## Signature

```dart
const int kNeighborCount = 5;
const double kConfidenceThreshold = 0.35;

const double kCorrectionWeight = 1.0;
const double kSeedWeight = 0.7;
const double kCategoryNameWeight = 0.5;

CategoryMatch matchCategory({
  required List<double> itemEmbedding,   // L2-normalized, non-empty
  required List<Neighbor> pool,
  int k = kNeighborCount,
  double threshold = kConfidenceThreshold,
});
```

`k` and `threshold` are parameters purely so tests can pin them explicitly; all
production call sites use the defaults.

## Behaviour (normative)

Given an L2-normalized `itemEmbedding` and a pool of L2-normalized `Neighbor`s:

1. **Empty input** — if `itemEmbedding` is empty or `pool` is empty, return
   `CategoryMatch(kUncategorizedId, 0, 0)`.
2. **Similarity** — for each neighbour, `sim = dot(itemEmbedding, n.embedding)`,
   summing over `min(length)` (defensive against a short/corrupt vector).
3. **Prune** — discard neighbours with `sim <= 0`.
4. **Select** — sort the survivors by `sim` descending and keep the top `k`. Ties in
   `sim` are broken by `categoryId` ascending, so the selection is stable and
   deterministic regardless of pool ordering.
5. **Accumulate** — `score[n.categoryId] += sim * n.weight` over the selected
   neighbours only.
6. **Rank** — winner is the highest `score`; ties broken by (a) highest single raw
   `sim` backing that category, then (b) `categoryId` ascending.
7. **Gate** — return the winner only if the **best raw `sim` backing it** is
   `>= threshold`. Otherwise return `CategoryMatch(kUncategorizedId, 0, 0)`.

> The gate deliberately applies to the **raw cosine**, not the weighted sum, so 0.35
> keeps exactly the meaning it has in today's service. See `research.md` §2.

## Invariants callers must uphold

- `itemEmbedding` and every `Neighbor.embedding` are **already L2-normalized**.
  `matchCategory` does not normalize.
- No `Neighbor` carries `categoryId == kUncategorizedId`. Uncategorized is only ever
  a *fallback result*, never a candidate.
- Every `Neighbor.categoryId` refers to a category that currently exists. Filtering
  orphaned corrections is the caller's job (`AiCategorizationService`).

## Guarantees to callers

- **Pure**: same inputs → same output, always. No global state, no clock, no RNG.
- **Total**: never throws for any input, including empty, mismatched-length, or
  NaN-free degenerate vectors.
- **Bounded**: O(P·D + P·log P) for pool size P and dimension D. At the expected
  P ≈ 420, D = 384 this is well under 1 ms on device — the ONNX embed call
  dominates the 300 ms SC-004 budget, as it does today.

---

# Contract: `AiCategorizationService.suggestCategory` (UNCHANGED signature)

```dart
Future<String> suggestCategory(String itemName, List<Category> categories);
```

**The public signature does not change** — `shopping_list_page.dart` and every
existing call site are untouched. Only the internals are replaced.

Preserved behaviours (existing tests must continue to pass):
- Blank/whitespace `itemName` → `kUncategorizedId`, without embedding anything.
- Embedder unavailable (empty vector) → `kUncategorizedId`.
- Nothing clears 0.35 → `kUncategorizedId`.
- `kUncategorizedId` is excluded from the candidate categories.

New internal behaviours:
- Reads corrections via `CorrectionService.getAll()` on each call (in-memory cached,
  no disk IO after the first call — `research.md` §9).
- Loads `SeedDictionary` lazily once; a load failure degrades silently to
  corrections + category names.
- Caches category-name embeddings **and** the label→category resolution, keyed on the
  set of `(category.id, category.name)` pairs — so a **rename** now invalidates the
  cache (it does not today).

---

# Contract: `CorrectionService` (MODIFIED)

```dart
class CorrectionService {
  CorrectionService(Embedder embedder);          // NEW required dependency

  Future<void> record(CategoryCorrection correction);
  Future<List<CategoryCorrection>> getAll();
}
```

- `record()` MUST populate `correction.embedding` (L2-normalized, from `itemName`)
  when the incoming record has none, before persisting.
- If embedding fails (model unavailable), the correction is **still persisted**, with
  a null `embedding`. Losing a user's explicit correction is never acceptable; losing
  its k-NN contribution is.
- `getAll()` is served from an in-memory cache after the first call, and `record()`
  keeps that cache coherent — so `AiCategorizationService` may call it freely.
- `AppServices` construction order becomes: `_embedder` → `correctionService` →
  `aiCategorizationService`.
