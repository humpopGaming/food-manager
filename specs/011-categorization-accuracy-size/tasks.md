---

description: "Task list for Categorization Accuracy & Model Size"
---

# Tasks: Categorization Accuracy & Model Size

> **Status (2026-08-30)**: All tasks complete except **T040** (release AAB size
> gate — no `android/key.properties` on this machine, per its own note; the
> model-size delta alone, ~90.4 MB → ~22.9 MB, already clears SC-003's 35 MB
> bar with wide margin and is the accepted fallback evidence). Two gate
> fixtures committed alongside the original implementation were stale
> (dumped from a pre-final-conversion model.onnx) and were regenerated:
> `parity_vectors.json` (T012/T013 now passes at cosine >0.999999) and
> `seed_embeddings.json`, which additionally needed `seed_grocery_items.json`
> enriched via the already-authored-but-unrun `_enrich_dict.py` to take
> SC-001 accuracy from 54.7% to 90.6% (T029). See commit history for the
> full trail.

**Input**: Design documents from `/specs/011-categorization-accuracy-size/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: Test tasks ARE included and are **mandatory**. Constitution Principle III
(Test-First, NON-NEGOTIABLE) requires tests written → observed failing → then
implemented. Every `[TEST]` task below must be red before the task that follows it.

**Organization**: Tasks are grouped by user story so each story is an independently
testable increment.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependency on an incomplete task)
- **[TEST]**: A test that MUST be written and observed failing before its implementation task
- **[Story]**: US1 / US2 / US3, mapping to the user stories in spec.md

## Path Conventions

Repo root is the worktree `food-manager.worktrees/categorization-accuracy-and-size`.
- Flutter app: `src/FoodManager.Flutter/` (`lib/`, `test/`, `integration_test/`, `assets/`)
- Offline tooling: `tools/categorization/` (NEW, Python, non-shipping)

> **Story-ordering deviation, stated up front**: the fp16 model conversion (nominally
> US3 work) sits in **Phase 2 Foundational**, not in the US3 phase. `research.md` §6
> makes this unavoidable — the seed embeddings US1 depends on must be produced by the
> exact weights that ship, so the model must be final before US1 can generate its
> asset. The US3 phase retains the *user-visible verification* of size and latency.

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Create the new tooling directory and test-fixture locations. No app behaviour changes.

- [x] T001 Create the `tools/categorization/` directory with a placeholder `tools/categorization/README.md` describing it as one-time, non-shipping, developer-machine Python tooling whose outputs are checked-in data assets
- [x] T002 [P] Create `tools/categorization/requirements.txt` pinning `onnx`, `onnxconverter-common`, `onnxruntime`, `numpy` (no other dependencies — YAGNI per research.md §10)
- [x] T003 [P] Add `tools/categorization/.venv/` and `tools/categorization/__pycache__/` to the repo root `.gitignore`
- [x] T004 [P] Create the fixture directories `src/FoodManager.Flutter/test/fixtures/` and `src/FoodManager.Flutter/integration_test/fixtures/` (each with a `.gitkeep` until its fixture lands)
- [x] T005 Record the **baseline** measurements for later comparison in `specs/011-categorization-accuracy-size/quickstart.md` notes: current `src/FoodManager.Flutter/assets/model/model.onnx` byte size, and the release AAB size built from `main` via `./deploy/deploy-all.ps1 -SkipApiDeploy`

**Checkpoint**: Tooling directory exists; baselines for SC-003 are captured.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: The fp16 model, the Python↔Dart tokenizer parity proof, and the pure k-NN matcher — all three user stories depend on these.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete.

### Python: model conversion and parity (critical path)

- [x] T006 [P] Implement `tools/categorization/tokenizer.py` as a **behavioural port of `src/FoodManager.Flutter/lib/services/embedder.dart`**: lowercase → split on `' '` only → greedy longest-match WordPiece against `assets/model/vocab.txt` with `##` continuations → `[UNK]`=100 on failure → `[CLS]`=101 / `[SEP]`=102 → pad to 128 → `token_type_ids` all zero → mean-pool `last_hidden_state` over the attention mask → L2-normalize. It MUST NOT use HuggingFace `AutoTokenizer` (research.md §7)
- [x] T007 [P] Implement `tools/categorization/convert_model_fp16.py`: convert `src/FoodManager.Flutter/assets/model/model.onnx` fp32→fp16 in place via `onnxconverter_common.float16.convert_float_to_float16(..., keep_io_types=True)`, print before/after byte sizes, and no-op idempotently if the model is already fp16. Include the int8 `quantize_dynamic` fallback path as a commented, documented branch per research.md §6
- [x] T008 [P] Implement `tools/categorization/verify_fp16.py`: embed ~10 grocery strings with both the pre-conversion fp32 model (from git) and the converted model, assert every pairwise cosine ≥ 0.999, and exit non-zero otherwise
- [x] T009 Run `python tools/categorization/convert_model_fp16.py` to replace `src/FoodManager.Flutter/assets/model/model.onnx` with the fp16 graph; record the size delta (expect ~90 MB → ~45 MB) (depends on T007)
- [x] T010 Run `python tools/categorization/verify_fp16.py` and confirm the ≥0.999 gate passes; do not proceed if it fails (depends on T008, T009)
- [x] T011 Implement `tools/categorization/dump_parity_vectors.py` and run it to produce `tools/categorization/parity_vectors.json` — ~8 strings (including one with punctuation, one with an out-of-vocab word) plus their base64 LE float32 embeddings — then copy it to `src/FoodManager.Flutter/test/fixtures/parity_vectors.json` (depends on T006, T009)
- [x] T012 [TEST] Write `src/FoodManager.Flutter/integration_test/embedder_parity_test.dart` asserting the Dart `Embedder` reproduces every vector in `test/fixtures/parity_vectors.json` to cosine ≥ 0.999; observe it fail (or pass) on the `FoodManager_API35` AVD (depends on T011)
- [x] T013 **PARITY GATE** — run T012 on the emulator. If it fails, fix `tools/categorization/tokenizer.py` and re-run T011–T012. **Nothing downstream may be trusted until this is green** (research.md §7)
- [x] T014 **LATENCY GATE (SC-004)** — on the `FoodManager_API35` AVD, measure warm `Embedder.embed()` + `suggestCategory()` wall time over ~20 items with the fp16 model. If the median exceeds ~300 ms, switch `convert_model_fp16.py` to the documented int8 `quantize_dynamic` fallback and re-run T009–T013 before continuing (research.md §6, plan.md Risks)

### Dart: the pure k-NN core

- [x] T015 [TEST] [P] Write `src/FoodManager.Flutter/test/services/category_matcher_test.dart` covering every normative rule in `contracts/category-matcher.md`, using synthetic hand-built vectors and no model: empty item embedding → Uncategorized; empty pool → Uncategorized; `sim <= 0` neighbours pruned; only the top **k=5** contribute; `score += sim * weight` accumulation; weight ordering (a 1.0 correction beats a 0.7 seed beats a 0.5 name at equal similarity); **threshold gates on the winner's best raw cosine, not the weighted sum**; sub-0.35 winner → Uncategorized; determinism under pool reordering; both tie-breaks (highest raw sim, then `categoryId` ascending); short/mismatched-length vector does not throw. Observe all failing
- [x] T016 Implement `src/FoodManager.Flutter/lib/services/category_matcher.dart` — `NeighborSource`, `Neighbor` (with `weight` **derived** from source, never stored, so FR-003's 1.0 > 0.7 > 0.5 ordering is structural), `CategoryMatch`, the `kNeighborCount`/`kConfidenceThreshold`/`kCorrectionWeight`/`kSeedWeight`/`kCategoryNameWeight` constants, and the pure synchronous `matchCategory(...)`. No `dart:io`, no Flutter imports, no `async` (depends on T015)
- [x] T017 [TEST] Update `src/FoodManager.Flutter/test/ai_categorization_service_test.dart` so its three existing behaviours (closest category above threshold, fallback to Uncategorized below threshold, blank name short-circuit) are expressed against the new pool-based service with a `FakeEmbedder` and an empty seed dictionary; add a case asserting that **renaming a category invalidates the cached name embedding** (the current id-only cache key does not). Observe the rename case failing
- [x] T018 Rewrite the internals of `src/FoodManager.Flutter/lib/services/ai_categorization_service.dart` to assemble a `Neighbor` pool and delegate to `matchCategory`. In this phase the pool contains **category-name neighbours only** (weight 0.5), so today's behaviour is exactly preserved. Change the embedding cache key from the set of category ids to the set of `(id, name)` pairs. Keep `Future<String> suggestCategory(String, List<Category>)` **unchanged**. Remove the per-comparison `debugPrint('DragDebug categorize ...')` calls — at ~420 neighbours per suggestion they would be a real performance and log-spam problem (depends on T016, T017)

**Checkpoint**: The model is ~45 MB, Python and Dart embed identically, the k-NN core is tested and live, and the app behaves exactly as it did before. Safe to stop here and ship a pure size reduction.

---

## Phase 3: User Story 1 - Adding an item picks a sensibly correct category more often (Priority: P1) 🎯 MVP

**Goal**: A fresh install with no correction history categorizes common grocery items correctly, using shipped seed grocery knowledge mapped onto the user's own categories.

**Independent Test**: On a fresh list with the nine default categories and zero corrections, add the ~50 fixture items — at least 80 % land in the human-expected category (SC-001). Verified by `integration_test/categorization_accuracy_test.dart`.

### Tests for User Story 1 ⚠️

- [x] T019 [TEST] [P] [US1] Write `src/FoodManager.Flutter/test/services/seed_dictionary_test.dart` against a fake `AssetBundle`: happy-path decode of a small hand-built asset (labels, items, base64 matrices, row↔name pairing); and every **fail-closed** path from `contracts/seed-embeddings-asset.md` — missing asset, malformed JSON, `version != 1`, `dim` mismatch, `labelEmbeddings`/`itemEmbeddings` byte length ≠ `count * dim * 4` — each returning `SeedDictionary.empty()` and **never throwing**. Observe all failing
- [x] T020 [TEST] [P] [US1] Add cases to `src/FoodManager.Flutter/test/ai_categorization_service_test.dart` for seed integration with a fake `SeedDictionary`: a label resolves to the single **best** category and only if cosine ≥ 0.35; a label below 0.35 for every category contributes nothing; a category matching no label gets no seed boost and is scored on its name alone (spec Acceptance Scenario 1.2, "Party Supplies"); the label→category map is computed once and reused, and is recomputed when the `(id, name)` category set changes. Observe all failing
- [x] T021 [TEST] [P] [US1] Author `src/FoodManager.Flutter/integration_test/fixtures/categorization_accuracy.json` — 40–60 hand-labeled `{item, expected}` pairs over the nine default categories from `assets/data/categories.json`. **At least half the items must be absent from `seed_grocery_items.json`** (e.g. "gouda" where the seed has "cheddar") so the fixture measures generalisation, not lookup (data-model.md §6)
- [x] T022 [TEST] [US1] Write `src/FoodManager.Flutter/integration_test/categorization_accuracy_test.dart`: run every fixture case through the real `AiCategorizationService` with zero corrections, print each mismatch individually for diagnosis, assert only the **aggregate** `passed / total >= 0.80`, and record min/median/p95 per-suggestion latency. Observe it failing (depends on T021)

### Implementation for User Story 1

- [x] T023 [US1] Implement `src/FoodManager.Flutter/lib/services/seed_dictionary.dart` — `SeedEntry`, `SeedDictionary.load([AssetBundle])`, `SeedDictionary.empty()`, decoding the base64 matrices via `bytes.buffer.asFloat32List(...)`, validating `version`/`dim`/byte lengths, and logging-and-degrading rather than throwing (depends on T019)
- [x] T024 [US1] Extend `src/FoodManager.Flutter/lib/services/ai_categorization_service.dart`: lazily load `SeedDictionary` once; resolve each generic label to its single best category at cosine ≥ 0.35 (`kConfidenceThreshold`); cache that map keyed on the `(id, name)` category set; emit one `NeighborSource.seed` neighbour (weight 0.7) per seed item whose label resolved. A seed item contributes **at most one** neighbour (research.md §3) (depends on T020, T023)
- [x] T025 [P] [US1] Author `tools/categorization/seed_grocery_items.json` — ~300–500 unique lowercase item names across the 19 generic labels fixed in research.md §4, in the schema from data-model.md §2
- [x] T026 [US1] Implement `tools/categorization/embed_seeds.py`: validate the source (every `items[].label` is a known label, names unique, 300–500 items), embed labels and items using `tokenizer.py` and the shipped `model.onnx`, L2-normalize, and write `src/FoodManager.Flutter/assets/data/seed_embeddings.json` exactly per `contracts/seed-embeddings-asset.md` (base64 little-endian float32, row-major, explicit endianness assertion) (depends on T006, T009)
- [x] T027 [US1] Run `python tools/categorization/embed_seeds.py` to generate `src/FoodManager.Flutter/assets/data/seed_embeddings.json` (depends on T025, T026)
- [x] T028 [US1] Register `assets/data/seed_embeddings.json` under `flutter: assets:` in `src/FoodManager.Flutter/pubspec.yaml`, alongside the existing `assets/data/*.json` entries (depends on T027)
- [x] T029 [US1] **ACCURACY GATE (SC-001)** — run `flutter test integration_test/categorization_accuracy_test.dart` on the `FoodManager_API35` AVD. Iterate the loop T025 → T027 → T029, using the printed mismatches to extend or reword `seed_grocery_items.json`, until aggregate accuracy ≥ 80 %. Do **not** tune the fixture to fit the dictionary (depends on T022, T028)
- [x] T030 [US1] Verify spec Acceptance Scenario 1.2 manually on the emulator via `./deploy/run.ps1`: create a category named "Party Supplies", add an item unrelated to any grocery grouping, and confirm it is **not** force-matched there (depends on T029)

**Checkpoint**: A fresh install categorizes common groceries correctly with no correction history. This is the MVP and is independently shippable.

---

## Phase 4: User Story 2 - The app learns from a user's own corrections over time (Priority: P2)

**Goal**: Corrections recorded to `corrections.json` are finally *read back* and dominate the vote, so the same mistake never repeats.

**Independent Test**: Correct one item's category, re-add that same item name, and confirm the corrected category is suggested — deterministically, every time (SC-002).

### Tests for User Story 2 ⚠️

- [x] T031 [TEST] [P] [US2] Write `src/FoodManager.Flutter/test/models/category_correction_test.dart`: `embedding` round-trips through `toJson`/`fromJson`; the key is **omitted entirely** from `toJson()` when null; `fromJson` tolerates a missing or null `embedding`; all four existing fields are unaffected. Observe failing
- [x] T032 [TEST] [P] [US2] Write `src/FoodManager.Flutter/test/services/correction_service_test.dart` with a `FakeEmbedder` and a temp documents directory: `record()` populates a **L2-normalized** `embedding` from `itemName` when the incoming record has none; an incoming record that already has one is left alone; when the embedder returns an empty vector the correction is **still persisted** with a null embedding (never lose a user's correction); `getAll()` is served from an in-memory cache after the first call and `record()` keeps that cache coherent without a re-read. Observe all failing
- [x] T033 [TEST] [P] [US2] Add cases to `src/FoodManager.Flutter/test/ai_categorization_service_test.dart`: a correction neighbour (weight 1.0) beats an equally-similar seed (0.7) and category-name (0.5) neighbour; an **exact** item-name re-add after a correction is suggested into the corrected category deterministically (SC-002); a correction whose `correctedCategoryId` is absent from the passed-in categories is **excluded** (orphaned, spec Edge Cases); a correction with a null or wrong-length embedding is skipped without throwing. Observe all failing

### Implementation for User Story 2

- [x] T034 [US2] Add `final List<double>? embedding` to `src/FoodManager.Flutter/lib/models/category_correction.dart` with the `toJson`/`fromJson` handling from data-model.md §1 (depends on T031)
- [x] T035 [US2] Modify `src/FoodManager.Flutter/lib/services/correction_service.dart` per `contracts/category-matcher.md`: take an `Embedder` in the constructor, embed + L2-normalize `itemName` inside `record()` when the record has no embedding, persist regardless of embedding success, and serve `getAll()` from an in-memory cache that `record()` appends to (depends on T032, T034)
- [x] T036 [US2] Update `src/FoodManager.Flutter/lib/services/app_services.dart` construction order to `_embedder` → `correctionService` → `aiCategorizationService`, and pass `correctionService` into `AiCategorizationService` (depends on T035)
- [x] T037 [US2] Extend `src/FoodManager.Flutter/lib/services/ai_categorization_service.dart` to read `CorrectionService.getAll()` on each suggestion and emit one `NeighborSource.correction` neighbour (weight 1.0) per correction that has a valid embedding **and** whose `correctedCategoryId` still exists in the passed-in categories (depends on T033, T036)
- [x] T038 [US2] Confirm `src/FoodManager.Flutter/lib/pages/shopping_list_page.dart` is **unmodified** — its existing `correctionService.record(CategoryCorrection(...))` call site must still compile and behave identically, with no embedding logic in the widget layer (Constitution Principle II)
- [x] T039 [TEST] [US2] Add an SC-002 determinism case to `src/FoodManager.Flutter/integration_test/categorization_accuracy_test.dart` (or a sibling integration test): record a real correction for "oat milk" → a "Fridge" category, then suggest "oat milk" 10 times and assert the corrected category **100 %** of the time (depends on T037)

**Checkpoint**: US1 and US2 both work. Corrections now compound in value over time.

---

## Phase 5: User Story 3 - The app stays small to install and fast to respond (Priority: P3)

**Goal**: Confirm and record the user-visible size and responsiveness outcomes of the fp16 conversion done in Phase 2, now measured against the **complete** categorization pipeline.

**Independent Test**: Compare release AAB size against the Phase-1 baseline (≥35 MB smaller) and confirm median suggestion latency ≤ ~300 ms with the full corrections + seed + category-name pool active.

- [ ] T040 [US3] **SIZE GATE (SC-003)** — build the release bundle with `./deploy/deploy-all.ps1 -SkipApiDeploy` and compare `src/FoodManager.Flutter/build/app/outputs/bundle/release/app-release.aab` against the T005 baseline; assert a ≥35 MB reduction, accounting for the ~0.8 MB `seed_embeddings.json` added back (quickstart.md §7)
- [x] T041 [US3] **LATENCY GATE (SC-004), full pool** — re-run `integration_test/categorization_accuracy_test.dart` on the emulator with seed data and a populated corrections file and confirm median per-suggestion latency ≤ ~300 ms warm. This re-validates T014 against the final ~420-neighbour pool rather than the category-names-only pool (depends on T029, T039)
- [x] T042 [US3] **SC-005 regression check** — confirm no new crashes and no increase in "Uncategorized" fallbacks versus the pre-feature baseline: run the full accuracy fixture, plus the manual smoke sequence in quickstart.md §8 (fresh install → "cheddar"/"spinach"/"paper towels"; correct-and-re-add; "Party Supplies"; category rename)
- [x] T043 [P] [US3] Bump `version:` in `src/FoodManager.Flutter/pubspec.yaml` (pubspec is the single source of truth for the release tag, per CLAUDE.md)

**Checkpoint**: All three user stories are complete and every success criterion in spec.md is measured.

---

## Phase 6: Polish & Cross-Cutting Concerns

- [x] T044 [P] Finalise `tools/categorization/README.md`: the mandatory order of operations (convert → verify → parity → embed seeds), the rule that **any edit to `seed_grocery_items.json` requires re-running `embed_seeds.py` and committing the regenerated asset in the same commit**, and the rule that **any model change requires regenerating the seed asset**
- [x] T045 [P] Update the repo root `CLAUDE.md`: the new non-shipping `tools/categorization/` directory, the new `lib/services/category_matcher.dart` + `seed_dictionary.dart`, the `assets/data/seed_embeddings.json` asset, and the fact that the accuracy/parity gates live in `integration_test/` and run on the emulator, not in CI
- [x] T046 [P] Sweep the remaining `DragDebug` `debugPrint` calls in `ai_categorization_service.dart` and `embedder.dart` — keep at most one per suggestion, never one per neighbour
- [x] T047 [P] Run `flutter analyze` in `src/FoodManager.Flutter` and resolve every new warning
- [x] T048 Run the full `flutter test` suite and confirm all pre-existing tests still pass (no regressions in `embedder_test.dart`, `category_repository_test.dart`, page tests, etc.)
- [x] T049 Walk `specs/011-categorization-accuracy-size/quickstart.md` end-to-end on a clean checkout to confirm every documented step and gate is reproducible

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: no dependencies — start immediately
- **Foundational (Phase 2)**: depends on Setup — **BLOCKS all user stories**
- **US1 (Phase 3)**: depends on Phase 2 (needs both the final model and `matchCategory`)
- **US2 (Phase 4)**: depends on Phase 2 only — **independent of US1**, can run in parallel with it
- **US3 (Phase 5)**: verification only; depends on US1 and US2 being complete for the *full-pool* measurements (T041, T042). The size gate T040 depends only on Phase 2
- **Polish (Phase 6)**: depends on all desired stories

### Critical path (research.md §6/§7, plan.md "Phase ordering")

```text
T009 convert fp16  →  T010 verify  →  T011 parity vectors  →  T013 PARITY GATE
                                                                    ↓
                   T014 LATENCY GATE ──(fail ⇒ int8 fallback, redo T009–T013)
                                                                    ↓
                                              T026/T027 embed seeds  →  T029 ACCURACY GATE
```

The model must be final before seed embeddings are generated; parity must be green
before any accuracy number means anything.

### Within each user story

- Every `[TEST]` task is written and observed **failing** before the implementation task that references it (Constitution III)
- Models before services; services before wiring; wiring before integration tests

### Parallel Opportunities

- **Phase 1**: T002, T003, T004 in parallel
- **Phase 2**: the Python track (T006–T014) and the Dart track (T015–T018) are fully
  independent and can be worked simultaneously. T006, T007, T008 are parallel with
  each other; T015 is parallel with all of them
- **Phase 3**: T019, T020, T021 in parallel; T025 (dictionary authoring) is parallel
  with T019–T024 (Dart-side seed integration)
- **Phase 4**: T031, T032, T033 in parallel
- **Cross-story**: US1 (Phase 3) and US2 (Phase 4) touch disjoint code paths inside
  `ai_categorization_service.dart` — with two developers, one takes seeds and one
  takes corrections; only T024/T037 need coordination on that one file
- **Phase 6**: T044–T047 all in parallel

## Parallel Example: Phase 2

```bash
# Python track and Dart track together:
Task: "Implement tools/categorization/tokenizer.py"           # T006
Task: "Implement tools/categorization/convert_model_fp16.py"  # T007
Task: "Implement tools/categorization/verify_fp16.py"         # T008
Task: "Write test/services/category_matcher_test.dart"        # T015
```

## Parallel Example: User Story 1 tests

```bash
Task: "Write test/services/seed_dictionary_test.dart"                        # T019
Task: "Add seed-integration cases to test/ai_categorization_service_test.dart"# T020
Task: "Author integration_test/fixtures/categorization_accuracy.json"        # T021
```

---

## Implementation Strategy

### MVP First (Phase 2 + User Story 1)

1. Phase 1 Setup — capture baselines
2. Phase 2 Foundational — **stop-and-validate**: the app is ~45 MB smaller and behaves
   identically. This alone is a shippable increment (it satisfies SC-003 and FR-007)
3. Phase 3 US1 — seed grocery knowledge; **stop and validate** the ≥80 % accuracy gate
4. Deploy/demo: the headline accuracy and size wins are both in hand

### Incremental Delivery

1. Phase 2 → smaller app, zero behaviour change → demoable
2. + US1 → correct suggestions on a fresh install → demoable (MVP)
3. + US2 → suggestions that learn from the user → demoable
4. + US3 → the measurements that close out SC-003/SC-004/SC-005

### Task counts

| Phase | Tasks | Of which tests |
|---|---|---|
| 1 — Setup | 5 | 0 |
| 2 — Foundational | 13 (T006–T018) | 2 |
| 3 — US1 (P1) | 12 (T019–T030) | 4 |
| 4 — US2 (P2) | 9 (T031–T039) | 4 |
| 5 — US3 (P3) | 4 (T040–T043) | 0 (gates) |
| 6 — Polish | 6 (T044–T049) | 0 |
| **Total** | **49** | **10 test tasks + 5 explicit gates** |

---

## Notes

- `[P]` = different files, no dependency on an incomplete task
- The five **GATE** tasks (T013 parity, T014 latency, T029 accuracy, T040 size,
  T041 full-pool latency) are hard stops, not checkboxes — a failing gate sends work
  back up the critical path, and T014 in particular can trigger the int8 fallback
  branch documented in research.md §6
- `FoodManager.Api`, `FoodManager.Shared`, and `tests/FoodManager.Api.Tests` are
  **not touched** by any task in this feature
- `lib/pages/` is **not touched** by any task — verified explicitly by T038
- Commit after each task or logical group; regenerate-and-commit-together applies to
  `seed_grocery_items.json` ↔ `seed_embeddings.json` and to `model.onnx` ↔ `seed_embeddings.json`
