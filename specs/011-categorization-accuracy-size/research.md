# Phase 0 Research: Categorization Accuracy & Model Size

**Feature**: `011-categorization-accuracy-size` | **Date**: 2026-08-21

This document resolves every open technical question behind `plan.md`. Each entry
records the **Decision**, the **Rationale**, and the **Alternatives rejected**.

---

## 1. Where does the k-NN scoring logic live?

**Decision**: Three files under `lib/services`, with one seam each:

| File | Role | Depends on |
|---|---|---|
| `lib/services/category_matcher.dart` | **Pure, synchronous** k-NN scoring. Top-level `CategoryMatch matchCategory({required List<double> itemEmbedding, required List<Neighbor> pool, ...})` plus the `Neighbor` / `CategoryMatch` value types. No IO, no async, no Flutter imports. | nothing |
| `lib/services/seed_dictionary.dart` | Loads + decodes `assets/data/seed_embeddings.json` once, exposes generic labels, seed items, and their (already L2-normalized) vectors. | `rootBundle` |
| `lib/services/ai_categorization_service.dart` | Orchestrator (unchanged public signature). Embeds the item, assembles the pool from corrections + seed dictionary + category names, caches the label→category resolution, delegates the arithmetic to `matchCategory`. | `Embedder`, `CorrectionService`, `SeedDictionary`, `category_matcher.dart` |

**Rationale**: `matchCategory` being pure and synchronous is what makes the k-NN
rules unit-testable with hand-written vectors — no ONNX model, no asset bundle, no
`await`. That is a direct enabler for Principle III (test-first), not speculative
layering. `SeedDictionary` is separated because asset decoding is IO with a
completely different failure mode (missing/corrupt asset) than scoring.

**Alternatives rejected**:
- *All of it inside `AiCategorizationService`* — every k-NN unit test would then
  need a `FakeEmbedder` and a fake asset bundle just to exercise a dot product.
- *A `lib/services/categorization/` sub-package* — three files do not warrant a
  directory; the existing `lib/services` is flat and stays flat (YAGNI).

---

## 2. The exact scoring function

**Decision**: `matchCategory` runs the following, deterministically:

1. Build the candidate pool. Every entry is a `Neighbor(categoryId, embedding, weight)`
   where `embedding` is L2-normalized and `weight` is the source weight:
   - **Corrections** → `weight 1.0`. One neighbour per stored correction that has an
     embedding *and* whose `correctedCategoryId` still exists in the passed-in
     categories (orphaned corrections are dropped — spec Edge Cases).
   - **Seed items** → `weight 0.7`. One neighbour per seed item whose generic label
     resolved to a user category (see §3). A seed item contributes **at most one**
     neighbour, for its single best-matching category.
   - **Category names** → `weight 0.5`. Exactly one neighbour per non-Uncategorized
     category, holding that category's own name embedding. Always present, so the
     current behaviour survives as a permanent floor (FR-001, FR-003).
2. `sim = dot(itemEmbedding, neighbor.embedding)` for every neighbour (both vectors
   L2-normalized, so this is cosine similarity — same maths as today).
3. Discard neighbours with `sim <= 0`.
4. Take the **top k = 5** by `sim`, across the whole pool regardless of source.
5. Accumulate `score[categoryId] += sim * weight` over those 5.
6. Winner = highest `score`. Tie-break, in order: (a) highest single raw `sim`
   among the winner's contributing neighbours, (b) lexicographic `categoryId`.
   This makes the result fully deterministic, which SC-002 demands.
7. **Threshold check uses the raw similarity, not the weighted score**: the winning
   category is returned only if its best contributing neighbour's raw `sim >= 0.35`.
   Otherwise → `kUncategorizedId`.

**Rationale for step 7**: 0.35 is a *cosine* threshold today (FR-005/FR-006 pin the
same number). A weighted sum of up to five terms is on a different scale entirely —
comparing it to 0.35 would silently change what "minimum confidence" means and would
make the threshold trivially easy to clear. Keeping the gate on raw cosine means the
threshold retains exactly its current semantics, and the weighting only decides
*which* category wins among those that already clear the bar.

**Why k=5 with sum rather than argmax-of-1**: a single nearest neighbour is brittle
against one noisy seed entry. Summing five similarity-weighted votes lets a cluster
of moderately-similar dairy seeds beat one accidental high-similarity outlier, which
is the actual accuracy failure mode this feature exists to fix.

**Alternatives rejected**:
- *Per-source top-k then combine* — more knobs, no evidence it helps, and it can
  starve a category that legitimately owns all five nearest neighbours.
- *Softmax / normalized vote share* — obscures the relationship to the existing 0.35
  cosine threshold for no measurable gain.

---

## 3. Resolving generic seed labels to a user's categories

**Decision**: For each generic label in the seed dictionary, embed nothing at
runtime — the label vectors ship precomputed. At runtime, compute
`cosine(categoryNameEmbedding, labelEmbedding)` for every (category, label) pair,
and assign each **label** to the single category with the highest similarity, if and
only if that similarity `>= 0.35` (the clarified threshold, FR-005). A label with no
category at or above 0.35 contributes nothing. A category that wins no label gets no
seed boost and is scored on corrections + its own name only (spec Edge Cases).

The resulting `Map<String label, String categoryId>` is **cached**, and the cache is
invalidated whenever the set of `(category.id, category.name)` pairs changes.

**Note — an existing bug this fixes**: `_ensureCategoryEmbeddings` today keys its
cache on category **ids only**, so renaming a category leaves a stale embedding
cached forever. The new cache key includes the name.

**Cost**: ~19 labels × ~10 categories = ~190 dot products of 384 floats, once per
category-set change. Negligible.

**Alternatives rejected**:
- *Assign a label to every category above 0.35* — "Dairy" and "Frozen" both clearing
  0.35 against the `dairy` label would double-count ~40 seed items into two
  categories and inflate the pool, which is exactly the noise k-NN is meant to resist.
- *Mapping each seed **item** to a category directly* — 400 items × 10 categories of
  cosines per category change instead of 190, for a fuzzier signal (item names are
  much noisier against a category name than a curated label is).

---

## 4. Seed dictionary: authoring source vs. shipped asset

**Decision**: Two distinct files, one hand-edited and one generated.

- **Source of truth (hand-authored, checked in, human-diffable)**:
  `tools/categorization/seed_grocery_items.json`
  ```json
  {
    "labels": ["dairy", "fruit and vegetables", "bakery", "..."],
    "items": [ { "name": "cheddar", "label": "dairy" }, ... ]
  }
  ```
  ~300–500 items across ~19 labels (spec Assumptions).

- **Shipped runtime asset (generated, checked in, never hand-edited)**:
  `src/FoodManager.Flutter/assets/data/seed_embeddings.json` — see
  `contracts/seed-embeddings-asset.md`.

**Rationale**: A reviewer must be able to read and argue about the curated grocery
knowledge in a PR diff. A 150k-float embedding blob is unreviewable. Splitting them
keeps the human artifact human and the machine artifact regenerable.

**Label set (19)**: dairy; fruit and vegetables; bakery; meat; fish and seafood;
tinned and jarred food; frozen food; soft drinks and juice; alcohol; snacks and
sweets; household cleaning; toiletries and personal care; baby products; pet food;
pasta rice and dry goods; sauces and condiments; herbs and spices; breakfast cereal;
baking ingredients.

These are deliberately worded as short natural-language phrases (not single tokens),
because they are matched by sentence-embedding cosine against user category names
like "Meat & Fish" or "Tinned & Jarred".

---

## 5. Embedding serialization format for the shipped asset

**Decision**: One contiguous **base64-encoded little-endian float32 matrix** per
group (labels, items), stored as a single JSON string field alongside a parallel
plain-JSON list of names. Vectors are stored **already L2-normalized**.

Dart decode is a two-liner with zero custom float parsing:
```dart
final Uint8List bytes = base64Decode(json['itemEmbeddings'] as String);
final Float32List flat = bytes.buffer.asFloat32List(bytes.offsetInBytes);
```

**Size**: 400 items × 384 dims × 4 bytes ≈ 614 KB raw ≈ 820 KB base64. Against the
~45 MB the fp16 conversion removes, this is noise.

**Alternatives rejected**:
- *JSON array of numbers* — ~3.5 MB of text and a slow `jsonDecode` on every cold
  start; also loses exact float round-tripping.
- *fp16 or int8 quantized* — saves ~400–600 KB but requires hand-written half-float
  or dequantization code in Dart, plus a precision argument nobody asked for. YAGNI.
- *A separate `.bin` asset* — two assets to keep in sync for no benefit; a single
  self-describing JSON file with `version` and `dim` fields is easier to validate.

---

## 6. fp16 model conversion — approach and the one real risk

**Decision**: Convert with `onnxconverter_common.float16.convert_float_to_float16`,
**`keep_io_types=True`**, writing the result **in place over
`assets/model/model.onnx`** (same filename, same asset registration), so
`embedder.dart` needs no change at all. Expected ~90 MB → ~45 MB.

`keep_io_types=True` keeps the graph's inputs/outputs fp32 and inserts Cast nodes at
the boundary, so the Dart side's `Int64List` inputs and `last_hidden_state` fp32
output are byte-for-byte the same contract as today.

**RISK (must be measured, not assumed)**: ONNX Runtime's **CPU execution provider has
no native fp16 MatMul kernel**. It handles fp16 weights by inserting casts, which can
make an fp16 graph *slower* than the fp32 original on CPU — the opposite of what
SC-004 (300 ms) needs. This is the single largest technical risk in the feature, and
it is why the plan carries an explicit **measured latency gate task** on the Android
emulator immediately after conversion, before any dependent work.

**Documented fallback if the fp16 model misses the 300 ms gate**: switch the
conversion script to `onnxruntime.quantization.quantize_dynamic` (int8, ~23 MB, and
CPU EP *does* have native int8 kernels, so it is typically faster than fp32). Int8
does perturb embeddings more than fp16, so taking this branch requires re-running the
§8 accuracy fixture and re-generating the seed embeddings — hence it is a documented
branch, not a silent substitution. SC-003 (≥35 MB reduction) is satisfied either way.

**Alternatives rejected**:
- *A different, smaller model architecture* — explicitly excluded by spec Assumptions.
- *Downloading the model on first run* — violates Principle IV (local-first, no
  network dependency in the categorization path) and FR-008.

---

## 7. Tokenizer parity between the Python tooling and `embedder.dart`

**Decision**: `tools/categorization/embed_seeds.py` **must reimplement the exact
tokenization in `embedder.dart`** — lowercase, split on single spaces only, greedy
longest-match WordPiece against the shipped `assets/model/vocab.txt` with `##`
continuations, `[UNK]`=100 on failure, `[CLS]`=101 / `[SEP]`=102, pad to 128,
`token_type_ids` all zero, mean-pool `last_hidden_state` over the attention mask,
then L2-normalize. It must **not** use HuggingFace `AutoTokenizer`.

**Rationale**: This is the sharpest correctness trap in the whole feature. The Dart
tokenizer is a simplified port: it splits on `' '` only and does no punctuation
splitting or accent stripping, so HF's tokenizer produces *different token ids* for
inputs like `"ben & jerry's"`. Precomputing seed vectors with HF and then comparing
them at runtime against Dart-produced item vectors would put the two sides in subtly
different embedding neighbourhoods, silently degrading accuracy in a way no unit test
would catch.

**Enforcement**: a dedicated **parity task** — the tooling writes
`tools/categorization/parity_vectors.json` (a handful of strings + their
Python-computed vectors), and a Dart test asserts the Dart embedder reproduces each
to cosine `>= 0.999`. This test is the contract between the two halves of the feature.

---

## 8. Where the accuracy fixture test runs

**Decision**: **Split into two tests at two levels.**

1. **`src/FoodManager.Flutter/test/services/category_matcher_test.dart`** — pure unit
   tests of the scoring rules using synthetic hand-built vectors. Runs under
   `flutter test` on the host, fast, no model. Covers weighting order, k=5 cutoff,
   threshold behaviour, orphaned-correction exclusion, tie-breaks.
2. **`src/FoodManager.Flutter/integration_test/categorization_accuracy_test.dart`** —
   the ~50-pair hand-labeled accuracy fixture (`integration_test/fixtures/
   categorization_accuracy.json`), asserting **overall accuracy ≥ 80 %** (SC-001) and
   recording per-item latency to check SC-004. Runs on the Android emulator.

**Rationale**: The accuracy fixture is only meaningful against the **real ONNX model
and the real seed asset**. `flutter test` runs on the host Dart VM, where the
`onnxruntime` plugin's native library is not available — so a host-side accuracy test
would either be impossible or would fake the very component under measurement.
`integration_test` is already a dev_dependency in `pubspec.yaml`, so this costs no
new dependency.

**Known gap, stated explicitly**: CI (`pr-check.yml`) runs neither Flutter unit tests
nor emulator integration tests today. The accuracy gate is therefore a **local /
pre-release** gate run via `flutter test integration_test/...` against the
`FoodManager_API35` AVD, documented in `quickstart.md`. Wiring it into CI is out of
scope for this feature (and would require an emulator runner).

**Assertion style**: threshold on aggregate accuracy, never per-item exactness — a
per-item assertion would make the fixture a brittle change-detector, which the spec
explicitly rejects.

---

## 9. Who computes and writes a correction's embedding?

**Decision**: `CorrectionService` gains an `Embedder` constructor dependency and
computes the embedding inside `record()` when the incoming `CategoryCorrection` has
none. `shopping_list_page.dart`'s call site is unchanged.

**Rationale**: Principle II — pages bind only. Having `shopping_list_page.dart` call
`embed()` before constructing the `CategoryCorrection` would push domain work into
the widget layer. Keeping it inside `record()` means "a correction is persisted with
its meaning" is an invariant of the service, not a discipline the caller must
remember.

`AiCategorizationService` in turn gains a `CorrectionService` dependency so it can
*read* corrections back (the gap FR-002/User Story 2 exists to close).

**Correction cache**: `CorrectionService` keeps its already-loaded list in memory
(loaded lazily on first `getAll()`, appended to on `record()`), so
`AiCategorizationService` can call `getAll()` on every suggestion without a disk read
per item, and no cross-service invalidation signal is needed. This is strictly
simpler than a version counter or a change stream.

**Ordering constraint in `AppServices`**: `_embedder` must be constructed before
`correctionService` in the initializer list, and `AiCategorizationService` after both.

**Alternatives rejected**:
- *`AiCategorizationService.recordCorrection(...)` as the single entry point* —
  defensible, but it makes the categorizer responsible for persistence, blurring the
  service boundary that Principle II draws.
- *Backfilling embeddings for existing correction records* — spec Assumptions state
  the app is unreleased, so no back-compat is required. Records without an embedding
  are simply skipped by the matcher (the field stays nullable, which costs one `if`).

---

## 10. Python tooling layout and invocation

**Decision**: A new top-level `tools/categorization/` directory (the repo has no
Python today), containing:

```text
tools/categorization/
├── README.md                    # what each script does, in what order, and why
├── requirements.txt             # onnx, onnxconverter-common, onnxruntime, numpy
├── tokenizer.py                 # the embedder.dart-parity tokenizer + mean pooling
├── convert_model_fp16.py        # fp32 -> fp16 in place, prints before/after size
├── verify_fp16.py               # fp32 vs fp16 cosine >= 0.999 over ~10 strings
├── embed_seeds.py               # seed_grocery_items.json -> seed_embeddings.json
├── seed_grocery_items.json      # HAND-AUTHORED source of truth
└── parity_vectors.json          # GENERATED — fixture for the Dart parity test
```

**Rationale**: These are **one-time, developer-machine** scripts whose *outputs* are
checked-in data assets. They are not app code, are not shipped, and must never be
importable from Dart. A sibling top-level `tools/` directory (alongside `deploy/`,
`src/`, `tests/`) states that clearly. `requirements.txt` rather than a Poetry/uv
project, because it is four pinned libraries for four scripts (YAGNI).

`tokenizer.py` is shared by `verify_fp16.py` and `embed_seeds.py` so the parity
guarantee from §7 is written exactly once.

**No CI wiring**: these scripts are run by hand when the model or seed dictionary
changes. Their outputs are reviewed as diffs like any other checked-in asset.

---

## 11. Model size, `.gitattributes`, and the repo

**Decision**: The fp16 `model.onnx` replaces the fp32 one in a normal git commit.
No Git LFS is introduced.

**Rationale**: The 90 MB fp32 blob is already committed to this repo's history; LFS
would not shrink history and would add a clone-time dependency for every contributor.
The new blob is ~45 MB — smaller than what is already there. YAGNI.

**Note for the release task**: SC-003 is measured on the **Play Store-reported
installed size**, which is computed from the AAB. Verify against
`build/app/outputs/bundle/release/app-release.aab` size delta, since the local APK is
not what the store reports.

---

## Unresolved items

None. All `NEEDS CLARIFICATION` markers from Technical Context are resolved above.
The one *measured* unknown — whether the fp16 graph meets the 300 ms latency gate on
CPU (§6) — is not a specification gap; it is a build-time measurement with a
pre-agreed fallback branch, and is represented as an explicit gate task in `tasks.md`.
