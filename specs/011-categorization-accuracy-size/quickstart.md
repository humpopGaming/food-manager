# Quickstart: Categorization Accuracy & Model Size

**Feature**: `011-categorization-accuracy-size`

How to run the one-time Python tooling, regenerate the shipped data assets, and
verify the accuracy / latency / size gates. All paths are relative to the repo root
(`food-manager.worktrees/categorization-accuracy-and-size`).

---

## 1. One-time Python environment

Python 3.10+ required. From the repo root:

```powershell
python -m venv tools/categorization/.venv
tools/categorization/.venv/Scripts/Activate.ps1
pip install -r tools/categorization/requirements.txt
```

`tools/categorization/.venv/` is gitignored. The pinned deps are `onnx`,
`onnxconverter-common`, `onnxruntime`, `numpy` — nothing else.

---

## 2. Convert the model to fp16 (run once)

```powershell
python tools/categorization/convert_model_fp16.py
```

- Reads `src/FoodManager.Flutter/assets/model/model.onnx` (fp32, ~90 MB).
- Writes it back **in place** as fp16 (~45 MB), `keep_io_types=True` so the input /
  output tensor types the Dart embedder uses are unchanged.
- Prints before/after byte sizes. Expect a ≥45 MB reduction.
- Refuses to run if the model is already fp16 (idempotent, so a re-run is safe).

Then verify numerical equivalence:

```powershell
python tools/categorization/verify_fp16.py
```

Compares fp32 (from git) vs fp16 embeddings across ~10 grocery strings and **fails
non-zero** if any cosine similarity < 0.999 (spec Assumptions: "no quality loss"
means the suggestion for a given item does not change).

> **If the latency gate in step 6 fails**, switch `convert_model_fp16.py` to the
> documented int8 fallback (`onnxruntime.quantization.quantize_dynamic`) — see
> `research.md` §6 — then re-run steps 3 and 5–7 from scratch.

---

## 3. Generate the seed embeddings asset

**Must run after step 2** — the vectors have to come from the shipped weights.

```powershell
python tools/categorization/embed_seeds.py
```

- Reads `tools/categorization/seed_grocery_items.json` (hand-authored) and
  `src/FoodManager.Flutter/assets/model/{model.onnx,vocab.txt}`.
- Validates: every item label is a known label, item names unique, 300–500 items.
- Writes `src/FoodManager.Flutter/assets/data/seed_embeddings.json` per
  `contracts/seed-embeddings-asset.md`.
- Also writes `tools/categorization/parity_vectors.json` (the Python↔Dart tokenizer
  parity fixture).

Copy the parity fixture into the Flutter test tree:

```powershell
Copy-Item tools/categorization/parity_vectors.json `
  src/FoodManager.Flutter/test/fixtures/parity_vectors.json
```

**Rule**: any edit to `seed_grocery_items.json` requires re-running this step and
committing the regenerated asset in the same commit.

---

## 4. Fast unit tests (host, no model)

```powershell
cd src/FoodManager.Flutter
flutter test
```

Covers `category_matcher_test.dart` (all k-NN scoring rules with synthetic vectors),
`correction_service_test.dart` (embedding written on record, cache coherence),
`seed_dictionary_test.dart` (decode + fail-closed paths), and the existing
`ai_categorization_service_test.dart` behaviours, which must all still pass.

These run on the host Dart VM and **cannot** exercise the real ONNX model.

---

## 5. Accuracy + parity gates (emulator required)

Boot the `FoodManager_API35` AVD (`./deploy/run.ps1` does this), then:

```powershell
cd src/FoodManager.Flutter
flutter test integration_test/categorization_accuracy_test.dart
flutter test integration_test/embedder_parity_test.dart
```

- **Accuracy** (SC-001): asserts `passed / total >= 0.80` over the ~50 hand-labeled
  pairs in `integration_test/fixtures/categorization_accuracy.json`. Mismatches are
  printed individually for diagnosis but only the aggregate fails the test.
- **Parity** (`research.md` §7): asserts the Dart embedder reproduces each
  Python-computed vector in `test/fixtures/parity_vectors.json` to cosine ≥ 0.999.
  **If this fails, the seed asset is worthless** — fix `tools/categorization/tokenizer.py`
  and regenerate before trusting any accuracy number.

> Known gap: CI (`pr-check.yml`) runs neither of these. They are local / pre-release
> gates. Wiring an emulator into CI is out of scope for this feature.

---

## 6. Latency gate (SC-004, ~300 ms)

The accuracy integration test records per-suggestion wall time and prints
min/median/p95. The gate is **median ≤ 300 ms** on the emulator for a warm embedder
(i.e. excluding the one-off ~5–6 s cold model load, which is pre-existing behaviour).

This is the gate that catches the fp16-on-CPU risk in `research.md` §6. Run it
immediately after step 2 and **before** building anything on top of the new model.

---

## 7. Size gate (SC-003, ≥35 MB reduction)

Measure against the AAB, not the APK — the Play Store's reported size derives from
the bundle:

```powershell
./deploy/deploy-all.ps1 -SkipApiDeploy
(Get-Item src/FoodManager.Flutter/build/app/outputs/bundle/release/app-release.aab).Length / 1MB
```

Compare against the same measurement taken on `main` before the change. The model
conversion should account for ~45 MB, comfortably clearing the 35 MB requirement even
after the ~0.8 MB seed asset is added back.

---

## 8. Manual smoke check on device

```powershell
./deploy/run.ps1
```

1. Fresh install (or clear app data) → add "cheddar", "spinach", "paper towels".
   Each should land in Dairy / Produce / Household, not Uncategorized (User Story 1).
2. Drag an item to a different category, delete it, re-add the same name → it should
   now land in the corrected category (User Story 2 / SC-002).
3. Create a category named "Party Supplies", add an unrelated item → it must **not**
   be force-matched there (spec Acceptance Scenario 1.2).
4. Rename a category and confirm suggestions adapt to the new name (the cache-key fix).

---

## Baseline measurements (T005, recorded 2026-08-21)

- `src/FoodManager.Flutter/assets/model/model.onnx` (fp32, pre-conversion):
  **90,405,214 bytes** (≈86.2 MiB / 90.4 MB).
- Release AAB baseline (`./deploy/deploy-all.ps1 -SkipApiDeploy`): **not captured**.
  `src/FoodManager.Flutter/android/key.properties` does not exist in this worktree
  (it's gitignored and machine-local for signing), so the release build cannot run
  here. Per the task brief's documented fallback, SC-003 evidence in this pass is
  the `model.onnx` byte-size delta directly (fp32 baseline above vs. the converted
  size recorded after T009). This is a known gap for the human reviewer: the
  AAB-based size gate (T040) should be re-run on a machine with signing configured
  before release, though the model-size delta alone already clears the 35 MB
  SC-003 bar with wide margin.

## Final measurements (T009-T029, recorded 2026-08-30)

- `model.onnx` after conversion: **int8 dynamic quantization** (not fp16 — the
  planned fp32→fp16 path produces a graph ONNX Runtime refuses to load on this
  MiniLM export; see `tools/categorization/convert_model_fp16.py`'s module
  docstring and `research.md` §6's documented fallback), **22,903,734 bytes**
  (≈21.8 MiB / 22.9 MB) — a ~67.5 MB reduction, well clear of the 35 MB bar.
- T013 parity gate: cosine > 0.999999 across all 8 fixture strings, on-device
  (`FoodManager_API35`).
- T029 accuracy gate: **90.6%** (48/53) on-device, after enriching
  `seed_grocery_items.json` (>= 80% required).
- T014/T041 latency gate: **13-14 ms median** on-device, both with the seed-only
  pool and the full corrections+seed+category-name pool (<= 300 ms required).
- T039 SC-002 determinism: a real recorded correction for "oat milk" was
  suggested 10/10 times, on-device.
