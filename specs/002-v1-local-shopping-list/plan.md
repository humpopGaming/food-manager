# Implementation Plan: Smart Shopping List v1 (Local-Only)

**Branch**: `002-v1-local-shopping-list` | **Date**: 2026-06-30 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/002-v1-local-shopping-list/spec.md`

## Summary

Replace the mock keyword-based categorisation with a real on-device sentence-embedding model (`all-MiniLM-L6-v2` via ONNX Runtime), wire up the remaining shopping list interactions (strike-through on tap, swipe-delete with undo, drag-to-recategorise), add empty-state UI, lock Settings to version-only, seed an undeletable Uncategorized category, and persist category corrections locally. No backend, no auth, no voice integration is introduced or modified.

## Technical Context

**Language/Version**: C# 12 / .NET 10

**Primary Dependencies**:
- `Microsoft.Maui.Controls` 10.0.20 (existing)
- `CommunityToolkit.Mvvm` 8.4.0 (existing)
- `Microsoft.ML.OnnxRuntime` 1.20.x — **NEW** (on-device inference, CPU-only)
- `sqlite-net-pcl` — **NEW** (CategoryCorrection persistence only)

**Storage**:
- Shopping items and categories: existing JSON file approach (retained — full SQLite migration is out of scope for v1; see Complexity Tracking)
- CategoryCorrection records: SQLite via `sqlite-net-pcl` (new, isolated table)

**Testing**: xUnit + Moq (existing `FoodManager.Api.Tests` project; Mobile-specific tests added to new `FoodManager.Mobile.Tests` project which already exists in the solution)

**Target Platform**: Android 10+ (API 24+) only for v1 Play Store release

**Project Type**: .NET MAUI mobile app (single project)

**Performance Goals**:
- SC-001: Item categorised within 1 second of being added (on-device, no network)
- Model loaded once at startup and cached; category embeddings recomputed only when the category list changes

**Constraints**:
- Fully offline — FR-013 forbids any network call in any v1 code path
- ONNX model bundled as MauiAsset (~23 MB added to APK)
- No user authentication (FR-014)

## Constitution Check

| Gate | Status | Notes |
|------|--------|-------|
| I. Cross-Platform First | ⚠️ SCOPED | iOS target removed from csproj (Android-only for v1). All shared code remains cross-platform compatible; restoration deferred to a future spec. |
| II. MVVM Architecture | ✅ PASS | Existing MVVM structure retained; all new UI features follow the same pattern |
| III. Test-First (TDD) | ✅ PASS | Tests written before each implementation task per constitution workflow |
| IV. Shell Navigation | ✅ PASS | No new routes required; existing Shell navigation unchanged |
| V. Local-First Processing | ✅ PASS | ONNX runs entirely on-device; no network calls in any v1 path |
| VI. Simplicity / YAGNI | ✅ PASS | Only spec-required features; existing voice/SignalR code untouched but unused |

## Project Structure

### Documentation (this feature)

```text
specs/002-v1-local-shopping-list/
├── plan.md              ← this file
├── research.md          ← Phase 0 output
├── data-model.md        ← Phase 1 output
├── contracts/
│   └── ui-contracts.md  ← Phase 1 output
└── tasks.md             ← Phase 2 output (via /speckit.tasks)
```

### Source Code

```text
src/FoodManager.Shared/
└── Models/
    └── CategoryCorrection.cs          ← NEW entity

src/FoodManager.Mobile/
├── FoodManager.Mobile.csproj          ← add OnnxRuntime + sqlite-net-pcl NuGet refs;
│                                         add model ONNX assets
├── MauiProgram.cs                     ← swap Mock → OnnxCategorizationService;
│                                         register ICorrectionService
├── Resources/
│   └── Data/
│       ├── categories.json            ← seed Uncategorized with IsSystemDefault=true
│       └── model/                     ← NEW: bundled ONNX model assets
│           ├── model.onnx
│           └── vocab.txt
├── Services/
│   ├── IAiCategorizationService.cs    ← update: accept IReadOnlyList<Category> param
│   ├── OnnxCategorizationService.cs   ← NEW: MiniLM embedding + cosine similarity
│   ├── MockAiCategorizationService.cs ← update: match new interface signature (kept unused)
│   ├── ICorrectionService.cs          ← NEW
│   ├── SqliteCorrectionService.cs     ← NEW
│   ├── ICategoryService.cs            ← add: CanDelete(Category) or guard in DeleteAsync
│   └── JsonCategoryService.cs        ← enforce: reject DeleteAsync on IsSystemDefault
├── ViewModels/
│   ├── ShoppingListViewModel.cs       ← add: ToggleStrikeThroughCommand, DeleteItemCommand,
│   │                                      UndoDeleteCommand, MoveItemToCategoryCommand,
│   │                                      IsListEmpty observable property
│   └── SettingsViewModel.cs           ← strip to AppVersion string only (FR-012)
└── Views/
    ├── ShoppingListPage.xaml          ← add: empty-state layout, SwipeView per item,
    │                                      drag-drop gesture for recategorise
    └── SettingsPage.xaml              ← strip to single version label

tests/FoodManager.Mobile.Tests/
└── (existing project — add test classes):
    ├── OnnxCategorizationServiceTests.cs
    ├── SqliteCorrectionServiceTests.cs
    └── ShoppingListViewModelTests.cs

tests/FoodManager.Api.Tests/           ← existing; no changes needed for v1
```

**Structure Decision**: Single MAUI project with shared models library. No new projects. Test classes added to the existing `FoodManager.Mobile.Tests` project.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|--------------------------------------|
| Storage split (JSON for items/categories + SQLite for corrections) | Migrating the existing JSON storage to SQLite is a large refactor outside this spec's scope and risk budget. Corrections are a new append-only table that fits SQLite naturally. | Full SQLite migration would double scope and risk breaking the already-working list and category storage. |
| ONNX model bundled in APK (+23 MB) | On-device inference required by FR-002, FR-013, SC-003. No network alternative is allowed. | Downloading the model at first launch adds a network dependency that directly violates FR-013. |
