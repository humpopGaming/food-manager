# Implementation Plan: Shopping-List Interaction Fixes

**Branch**: `015-shopping-list-interaction` (working on `main` per program decision — see
[../PROGRAM-mvp-testability.md](../PROGRAM-mvp-testability.md) "sequential on `main`, one
spec at a time") | **Date**: 2026-09-11 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/015-shopping-list-interaction/spec.md`

## Summary

Three shopping-list interaction fixes, Flutter-only, no server/model changes: (1) fix a
stale-state bug where a category reorder made in Manage Categories doesn't reflect on the
shopping list until restart; (3) add a category dropdown to the existing `FmEditItemSheet`
(`[category ▾] [name]` on one row, existing categories only, records a `CategoryCorrection`
on change); (4) add a whole-number quantity stepper to the add bar (min 1, default 1,
always shown), reworking `FmAddItemBar` to the owner's Add Bar spec and wiring it into
`shopping_list_page.dart` in place of the current ad-hoc add row. `ShoppingItem.quantity`/
`unit` already exist on both client and server — this is UI + a category-order read fix +
one new correction-recording call site, not a data-model change.

## Technical Context

**Language/Version**: Dart (SDK ^3.3.0), Flutter

**Primary Dependencies**: Flutter SDK, `flutter_lints`; no new package dependencies

**Storage**: JSON files via `json_store.dart` (`categories.json`, `lists.json` embedding
`categoryOrder`, `corrections.json`) — unchanged shapes, no new storage

**Testing**: `flutter_test` (widget tests under `src/FoodManager.Flutter/test/`, mirroring
`lib/`); `integration_test/` on the `FoodManager_API35` emulator for the categorisation
pipeline (item 3 adds a new call site into `CorrectionService`, which the accuracy/parity
gates already cover — no new integration suite needed, but the existing ones MUST be run
per CLAUDE.md's definition-of-done since this touches the categorisation pipeline)

**Target Platform**: Android (Flutter, Android-only for v1)

**Project Type**: mobile-app (Flutter client only; no `FoodManager.Api`/`.Shared` changes)

**Performance Goals**: Category-order read must not add a perceptible delay to returning
to the shopping list (single JSON re-read, same cost class as today's one-time load).
Add-bar state transitions at 150ms per FR-010, matching the house motion standard.

**Constraints**: Offline-only feature — no network dependency introduced or assumed
(constitution IV: local-first). Must not overflow at `textScaler` 2.0 on a 360dp-wide
device (FR-006). Sub-48dp stepper tap targets are an accepted, owner-approved deviation
(spec Clarifications) — use a larger hit-test area than the visual where cheap.

**Scale/Scope**: 3 user stories, ~4 files touched in `lib/design/lists/` and `lib/pages/`,
1 new field on `FmEditItemSheetResult`/`FmEditItemSheet`, `FmAddItemBar` reworked +
wired in, `shopping_list_page.dart`'s category-order load path fixed. No new page.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Flutter, Android-First** — PASS. All changes in `src/FoodManager.Flutter`; no
  `FoodManager.Api` change.
- **II. Repository/Service Separation** — PASS. `shopping_list_page.dart` (a page) keeps
  owning only widget state; the category-order fix reads through the existing
  `ListRepository`/`orderCategoriesForList`, and correction recording goes through the
  existing `CorrectionService` — no new service, no state-management/DI package.
- **III. Test-First (NON-NEGOTIABLE)** — PASS, planned: each acceptance scenario in
  spec.md gets a failing widget test before its implementation (Phase 2/tasks). The
  categorisation-pipeline `integration_test/` suites are re-run (not rewritten) on the
  emulator per CLAUDE.md definition-of-done since item 3 adds a correction call site.
- **IV. Local-First by Default, Opt-In Server Sync** — PASS. No network path touched;
  quantity/category changes stay in local JSON exactly like every other item edit today.
- **V. Simplicity and YAGNI** — PASS. No new dependency. `FmAddItemBar` and
  `FmEditItemSheet` already exist and are extended, not replaced; the category-order fix
  is a reload, not a new observable/store.

No violations. Complexity Tracking table not needed.

**Post-Phase-1 re-check**: The only design-time additions (a `categoryId` field + a
`categories`/`currentCategoryId` input on `FmEditItemSheet`'s existing widget-local result
type, documented in [data-model.md](data-model.md)) are widget-local, not a new persisted
entity or service — gates I–V still PASS unchanged.

## Project Structure

### Documentation (this feature)

```text
specs/015-shopping-list-interaction/
├── plan.md              # This file
├── research.md          # Phase 0 output
├── data-model.md         # Phase 1 output (no new entities — documents the unchanged fields used)
├── quickstart.md        # Phase 1 output
└── tasks.md              # Phase 2 output (/speckit.tasks — not created here)
```

No `contracts/` — this feature exposes no new API surface (purely client-internal).

### Source Code (repository root)

```text
src/FoodManager.Flutter/
├── lib/
│   ├── pages/
│   │   └── shopping_list_page.dart        # category-order reload fix; wire FmAddItemBar
│   │                                       # in place of the ad-hoc add row; pass through
│   │                                       # quantity on add; category-change → correction
│   ├── design/
│   │   └── lists/
│   │       ├── edit_item_sheet.dart        # FmEditItemSheet: add category dropdown row
│   │       └── add_item_bar.dart           # FmAddItemBar: rework to owner's Add Bar spec
│   └── services/
│       └── category_repository.dart        # read-only use; no change expected
├── test/
│   ├── pages/
│   │   └── shopping_list_page_*_test.dart  # new: category-reorder-reflects test;
│   │                                       # quantity-on-add test; recategorise-records-
│   │                                       # correction test
│   └── design/lists/
│       ├── edit_item_sheet_test.dart       # extend: dropdown presence/selection/overflow
│       └── add_item_bar_test.dart          # extend: quantity min/default/display, states
└── integration_test/                       # re-run existing categorisation suites (no
                                             # new suite required by this feature)
```

**Structure Decision**: Single Flutter project (mobile-app), matching every existing
Food Manager Flutter feature — pages bind, `lib/design` holds the presentational
component library, `lib/services` holds domain/persistence. No new top-level directory.

## Complexity Tracking

*No Constitution Check violations — table not applicable.*
