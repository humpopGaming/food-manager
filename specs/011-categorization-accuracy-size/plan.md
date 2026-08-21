# Implementation Plan: Categorization Accuracy & Model Size

**Branch**: `worktree-categorization-accuracy-and-size` (spec-kit feature `011-categorization-accuracy-size`) | **Date**: 2026-08-21 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/011-categorization-accuracy-size/spec.md`

> **Branch-name note**: this feature is developed in the git worktree
> `food-manager.worktrees/categorization-accuracy-and-size` on branch
> `worktree-categorization-accuracy-and-size`, which does not match spec-kit's
> `NNN-feature-name` pattern. `.specify/feature.json` pins the feature directory to
> `specs/011-categorization-accuracy-size`; set `SPECIFY_FEATURE=011-categorization-accuracy-size`
> (or read/write the feature directory directly) when a spec-kit script validates the
> branch name. `.specify/scripts/powershell/check-prerequisites.ps1` does **not**
> honour the `feature.json` override and will hard-fail on this branch.

## Summary

*Terminology note: this plan and `tasks.md` say "seed dictionary" / "seed grocery items" for what `spec.md` calls the "Seed Grocery Reference" / "built-in reference set" — same concept, implementation-level naming.*

`AiCategorizationService` today embeds an item's name and compares it against one
vector per category — the bare category **name** — taking the best cosine above 0.35.
That single, thin signal is the accuracy problem: "cheddar" is only ever compared to
the word "Dairy", and the user's own corrections, which the app has been dutifully
recording to `corrections.json` since day one, are **never read back**.

This feature replaces that single comparison with a **weighted k-NN vote (k=5)** over
one unified pool of evidence, assembled from three sources with descending trust
(FR-003):

| Source | Weight | Where it comes from |
|---|---|---|
| The user's own past corrections | **1.0** | `corrections.json`, now storing each item's embedding at write time |
| A curated seed grocery dictionary | **0.7** | new shipped asset, ~400 items → ~19 generic labels, embeddings precomputed offline |
| The category's own name | **0.5** | today's behaviour, retained as a permanent floor |

Each seed item is attached to whichever user category its generic label matches best,
resolved once at 0.35 cosine and cached (FR-005). The 0.35 confidence gate stays a
**raw cosine** test — the weighting decides *which* qualifying category wins, it never
lowers the bar for qualifying at all. That keeps FR-006's fallback semantics
bit-identical to today.

Separately and independently, `assets/model/model.onnx` is converted **in place** from
fp32 to fp16 (~90 MB → ~45 MB) by a checked-in Python script, satisfying SC-003 with no
change to `embedder.dart` whatsoever.

The work splits cleanly into **two halves that share exactly one artifact contract**:

1. **Python tooling (`tools/categorization/`, one-time, developer-machine)** — fp16
   conversion + verification, the hand-authored seed dictionary, and offline
   precomputation of seed embeddings. Its *outputs* are checked-in data assets; none
   of it ships or is importable from Dart.
2. **Dart/Flutter app code** — `CategoryCorrection` gains an embedding field,
   `CorrectionService` writes it, a new pure `category_matcher.dart` holds the k-NN
   arithmetic, `seed_dictionary.dart` loads the asset, and `AiCategorizationService`
   is reimplemented around them behind an **unchanged public signature**.

The seam between the two halves is `contracts/seed-embeddings-asset.md`, plus a
tokenizer-parity test that proves the Python and Dart embedding paths agree.

## Technical Context

**Language/Version**: Dart (Flutter SDK ^3.3.0) for app code; Python 3.10+ for the
one-time offline tooling.

**Primary Dependencies**: **No new pub packages.** Existing `onnxruntime` (vendored
override), `path_provider`, `path`; `integration_test` is already a dev_dependency.
Python side (dev-machine only, `tools/categorization/requirements.txt`): `onnx`,
`onnxconverter-common`, `onnxruntime`, `numpy`.

**Storage**: JSON files, unchanged in mechanism. `corrections.json` (app documents
directory) gains an optional `embedding` array per record. One new **read-only**
bundled asset, `assets/data/seed_embeddings.json`. No SQLite, no server storage, no
schema migration (the app is unreleased — spec Assumptions).

**Testing**: `flutter_test` unit tests in `src/FoodManager.Flutter/test` (mirroring
`lib/`) for the pure matcher, the seed loader, and correction persistence;
`integration_test` on the `FoodManager_API35` AVD for the two gates that require the
real ONNX model — the hand-labeled accuracy fixture (SC-001) and the Python↔Dart
embedder parity fixture. Python scripts self-verify and exit non-zero on failure
(no pytest suite — YAGNI for four one-shot scripts).

**Target Platform**: Android (Flutter). Categorization is fully on-device; no network
call is added (FR-008, Principle IV).

**Project Type**: Mobile app (Flutter), single project, plus a new non-shipping
`tools/` directory. `FoodManager.Api` / `FoodManager.Shared` are **untouched** — the
.NET `EmbeddingCategorizationService` is not part of this feature.

**Performance Goals**: Category suggestion completes within **~300 ms** of item entry
(SC-004), measured warm (excluding the pre-existing one-off ~5–6 s cold model load).
Budget analysis: the k-NN pass is ~420 neighbours × 384 dims ≈ 160 k multiply-adds,
well under 1 ms — the ONNX `embed()` call remains the entire cost, exactly as today.
The one genuine threat to this budget is fp16 inference on the ORT **CPU** execution
provider (see Risks), which is why a measured latency gate sits immediately after the
conversion task and blocks everything downstream.

**Constraints**: Offline/local-first, no new network dependency. Corrections and seed
data stay **global per device** — no household/list scoping is introduced (FR-009).
Categorization must never throw into the add-item path: a missing or corrupt seed
asset degrades silently to today's behaviour. Installed size must drop ≥35 MB from
~96.9 MB (SC-003).

**Scale/Scope**: ~400 seed items across ~19 labels; up to a few hundred corrections
per device; ~10 categories. 2 files modified in `lib/models`+`lib/pages`-adjacent
wiring, 3 service files created/rewritten, 1 asset added, 1 asset replaced, 4 Python
scripts + 1 hand-authored JSON, ~6 new/updated test files.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-checked after Phase 1 design — still passing.*

- **I. Flutter, Android-First**: **Pass.** All runtime change is Flutter/Dart client
  code. `FoodManager.Api` and `FoodManager.Shared` are untouched — notably, the .NET
  `EmbeddingCategorizationService` is deliberately *not* kept in step, consistent with
  the standing decision that the Flutter client reimplements the domain independently
  rather than sharing code across the language boundary.
- **II. Repository/Service Separation**: **Pass, and improved.** Every new type lives
  in `lib/services` or `lib/models`. `shopping_list_page.dart` is **not modified** —
  its `correctionService.record(...)` call site is unchanged, and the embedding work
  happens inside the service, so no domain logic leaks into the widget layer.
  `AppServices` keeps plain constructor injection; no state-management or DI package
  is introduced.
- **III. Test-First (NON-NEGOTIABLE)**: **Gate applies and structures the whole task
  list.** `tasks.md` is ordered so that every behaviour has a failing test first:
  matcher scoring rules, weight ordering, k=5 cutoff, threshold-on-raw-cosine,
  orphaned-correction exclusion, seed-asset fail-closed paths, embedding-on-record,
  cache invalidation on rename. The two model-dependent gates (accuracy fixture,
  tokenizer parity) are likewise written as failing integration tests before the
  assets they measure are generated.
- **IV. Local-First by Default, Opt-In Server Sync**: **Pass, strengthened.** Zero
  network calls added. Categorization stays entirely on-device, and the seed
  dictionary ships in the bundle rather than being fetched — a fresh install is
  smarter offline than the current build is online. Corrections remain local files.
- **V. Simplicity and YAGNI**: **Pass, with two judgement calls recorded below.**
  Zero new pub dependencies. No caching framework, no vector index (a linear scan of
  420 vectors is faster than any index at this size), no quantization scheme beyond
  the plain float32 base64 the asset already needs.

**Judgement call 1 — three service files instead of one.** `category_matcher.dart`
(pure scoring), `seed_dictionary.dart` (asset IO), and `ai_categorization_service.dart`
(orchestration) are separate. This is not layering for its own sake: keeping the k-NN
arithmetic pure and synchronous is precisely what lets Principle III's tests run on the
host with hand-built vectors and no ONNX model, no asset bundle, and no `await`. The
one-file alternative would force every scoring test to stand up a fake embedder and a
fake asset bundle to assert a dot product. See `research.md` §1.

**Judgement call 2 — a new top-level `tools/` directory with Python in a Flutter/.NET
repo.** Justified by a concrete present need: the fp16 conversion and the seed
embedding precomputation cannot be done in Dart (the ONNX graph-rewriting toolchain is
Python-only), and doing them at runtime would violate both the size goal and the
latency goal. They are one-time developer scripts whose *outputs* are reviewed as
checked-in data; they never ship, are never imported by Dart, and are not wired into
CI. See `research.md` §10.

No violations. **Complexity Tracking table not required.**

## Project Structure

### Documentation (this feature)

```text
specs/011-categorization-accuracy-size/
├── spec.md                          # input (already clarified)
├── plan.md                          # this file
├── research.md                      # Phase 0 — 11 resolved decisions incl. the fp16/CPU risk
├── data-model.md                    # Phase 1 — CategoryCorrection change + 6 new shapes
├── quickstart.md                    # Phase 1 — how to run the tooling and every gate
├── contracts/
│   ├── seed-embeddings-asset.md     # producer/consumer contract for the shipped asset
│   └── category-matcher.md          # matchCategory + the two modified service contracts
├── checklists/                      # pre-existing
└── tasks.md                         # Phase 2 output (/speckit.tasks — NOT created here)
```

### Source Code (repository root)

```text
tools/categorization/                          # NEW — one-time, non-shipping, Python
├── README.md
├── requirements.txt                           # onnx, onnxconverter-common, onnxruntime, numpy
├── tokenizer.py                               # behavioural port of embedder.dart's tokenizer
├── convert_model_fp16.py                      # fp32 -> fp16 in place (int8 fallback documented)
├── verify_fp16.py                             # fp32 vs fp16 cosine >= 0.999 over ~10 strings
├── embed_seeds.py                             # seed dict -> seed_embeddings.json + parity fixture
├── seed_grocery_items.json                    # HAND-AUTHORED source of truth (~400 items)
└── parity_vectors.json                        # GENERATED

src/FoodManager.Flutter/
├── assets/
│   ├── model/model.onnx                       # REPLACED in place (fp32 ~90MB -> fp16 ~45MB)
│   └── data/seed_embeddings.json              # NEW generated asset (~0.8MB)
├── pubspec.yaml                               # MODIFIED — register the new data asset
├── lib/
│   ├── models/category_correction.dart        # MODIFIED — + List<double>? embedding
│   └── services/
│       ├── category_matcher.dart              # NEW — pure k-NN scoring, no IO, no async
│       ├── seed_dictionary.dart               # NEW — asset load/decode, fails closed
│       ├── ai_categorization_service.dart     # REWRITTEN internals, signature unchanged
│       ├── correction_service.dart            # MODIFIED — embeds on record, in-memory cache
│       └── app_services.dart                  # MODIFIED — construction order + new wiring
├── test/
│   ├── fixtures/parity_vectors.json           # NEW — copied from tools/
│   ├── models/category_correction_test.dart   # NEW/UPDATED — embedding round-trip
│   ├── services/category_matcher_test.dart    # NEW — the bulk of the TDD surface
│   ├── services/seed_dictionary_test.dart     # NEW — decode + every fail-closed path
│   ├── services/correction_service_test.dart  # NEW — embedding written, cache coherent
│   └── ai_categorization_service_test.dart    # UPDATED — existing behaviours must survive
└── integration_test/
    ├── fixtures/categorization_accuracy.json  # NEW — 40-60 hand-labeled pairs
    ├── categorization_accuracy_test.dart      # NEW — SC-001 (>=80%) + SC-004 latency
    └── embedder_parity_test.dart              # NEW — Python/Dart tokenizer agreement
```

**Structure Decision**: Single Flutter project (`src/FoodManager.Flutter`) as the only
shipping surface, following the existing flat `lib/services` convention — no
sub-package is introduced for three files. The Python tooling is deliberately placed
**outside** `src/` in a new top-level `tools/` directory, as a sibling to `deploy/`,
to make its non-shipping, run-by-hand nature structurally obvious. `pages/` is not
touched at all; the entire change is behind existing service boundaries.

## Phase ordering and the critical path

The two halves are largely parallel, but three hard dependencies fix the order:

1. **fp16 conversion must precede seed-embedding generation** — the seed vectors must
   be produced by the exact weights that ship, or every runtime comparison is against
   a slightly different embedding space.
2. **The latency gate must immediately follow the fp16 conversion** — if fp16 on the
   ORT CPU provider misses 300 ms, the int8 fallback branch changes the model *again*,
   invalidating any seed asset generated in between.
3. **Tokenizer parity must be proven before the accuracy fixture is trusted** — a
   parity failure makes any accuracy number meaningless (see Risks).

The Dart-side matcher, model change, and correction-service work have **no dependency
on the Python half** and can be built and unit-tested against synthetic vectors from
day one.

## Risks

| Risk | Impact | Mitigation |
|---|---|---|
| **ORT CPU has no native fp16 MatMul kernel**; the converted graph may be *slower* than fp32, breaking SC-004 | High — the headline size win could cost the latency budget | Explicit measured latency gate task on the emulator immediately after conversion, before dependent work. Pre-agreed fallback: int8 `quantize_dynamic` (~23 MB, native CPU kernels, typically *faster* than fp32), which still clears SC-003. `research.md` §6 |
| **Python/Dart tokenizer divergence** — `embedder.dart` splits on `' '` only and does no punctuation handling, unlike HF `AutoTokenizer` | High and *silent* — seed vectors would sit in a subtly different neighbourhood, degrading accuracy with all tests green | `tools/categorization/tokenizer.py` is a deliberate port of the Dart logic, never HF. Enforced by a dedicated parity integration test at cosine ≥ 0.999. `research.md` §7 |
| Seed dictionary quality is hand-authored and unmeasured until the end | Medium — SC-001's 80 % may not be met on the first pass | Accuracy fixture is built from items *deliberately absent* from the seed dictionary, so it measures generalisation; the fixture task lands before the dictionary is finalised, making dictionary authoring an iterate-against-a-number activity rather than a guess |
| Accuracy/latency gates run only on an emulator, never in CI | Medium — regressions can merge unnoticed | Stated explicitly as a known gap in `research.md` §8 and `quickstart.md` §5, consistent with the constitution's existing note that Flutter is not wired into `pr-check.yml`. Out of scope here |
| The 0.35 threshold does double duty (seed→category mapping *and* final confidence) | Low | Clarified in spec; applied to raw cosine in both places so the number keeps one consistent meaning. `research.md` §2/§3 |

## Complexity Tracking

> Not required — Constitution Check passes with no violations. The two judgement calls
> above are recorded for review, not as deviations.
