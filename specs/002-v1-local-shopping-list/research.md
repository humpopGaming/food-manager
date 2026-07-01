# Research: Smart Shopping List v1

**Date**: 2026-06-30 | **Feature**: 002-v1-local-shopping-list

## 1. On-device categorisation model

**Decision**: `sentence-transformers/all-MiniLM-L6-v2` (ONNX export)

**Rationale**:
- ~23 MB ONNX export — acceptable APK size increase for Play Store
- 384-dimension embeddings; 6-layer transformer; strong accuracy on short English food-domain strings
- Pre-built ONNX export available from Hugging Face (`optimum` exports) — no manual conversion needed
- Actively maintained as of mid-2026; community standard for on-device sentence similarity
- TinyBERT-4 (original ADR reference) is from 2020 and no longer actively maintained

**Alternatives considered**:
- `paraphrase-MiniLM-L3-v2` (~17 MB): smaller but measurably less accurate on food-category disambiguation
- `BAAI/bge-small-en-v1.5` (~33 MB): strong quality but larger footprint with no meaningful accuracy gain for a constrained category set
- Rule-based keyword lookup: rejected — cannot handle novel, misspelled, or phrased item names (ADR-0002)

**ONNX asset source**: `https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2` → Files → `onnx/model.onnx` + `tokenizer/vocab.txt`

## 2. Inference strategy

**Decision**: Sentence embedding + cosine similarity

**How it works**:
1. At startup, embed each category name (e.g. "Dairy", "Bakery") using the MiniLM model → cache as `Dictionary<Guid, float[]>`
2. When user adds "Milk", embed the item name → `float[]`
3. Compute cosine similarity against every cached category embedding
4. Assign to the category with the highest score
5. If highest score < 0.35 → assign to Uncategorized

**Why this over fixed-label classification**: Categories are user-managed and dynamic. A fixed classification head would require retraining every time the user adds a category. Embedding similarity requires no retraining — a new category is just a new string to embed.

**Cache invalidation**: Re-embed all category names whenever `ICategoryService` signals a category add, rename, or delete.

## 3. ONNX Runtime in .NET MAUI Android

**Decision**: `Microsoft.ML.OnnxRuntime` 1.20.x (CPU-only NuGet)

**Notes**:
- CPU-only variant is correct for Android consumer devices; GPU variant requires NDK linkage and is unnecessary for single-item inference
- MAUI Android target supports ONNX Runtime — no platform-specific wiring needed beyond the NuGet reference
- Model loaded via `FileSystem.OpenAppPackageFileAsync` → written to a temp file → loaded into `InferenceSession` (ONNX Runtime requires a file path, not a stream)

**Tokenizer**: WordPiece tokenizer using the bundled `vocab.txt`. Implement a minimal C# tokenizer (lowercase → strip accents → wordpiece split → pad/truncate to 128 tokens). Using a full tokenizer library is rejected (YAGNI — the vocabulary and algorithm are fixed for this model).

## 4. Uncategorized category

**Decision**: Seed `Uncategorized` with `IsSystemDefault = true` in `categories.json`. Block `DeleteAsync` in `JsonCategoryService` when `IsSystemDefault == true`. Throw `InvalidOperationException` (or return an error result) rather than silently ignoring.

**The `IsSystemDefault` field already exists on the `Category` model** — no model change needed.

## 5. CategoryCorrection persistence

**Decision**: SQLite table via `sqlite-net-pcl`. Single `CategoryCorrection` table with columns: `Id`, `ItemName`, `OriginalCategoryId`, `CorrectedCategoryId`, `Timestamp`.

**Why SQLite for corrections only**: Corrections are append-only and unbounded in count. JSON append is O(n) reads+writes. SQLite insert is O(log n). The existing JSON storage for items/categories is retained unchanged.

## 6. Strike-through state

**Decision**: Map to the existing `IsPurchased` field on `ShoppingItem`.

**Rationale**: The spec says "tap to apply strike-through without removing from list." `IsPurchased` is semantically equivalent in this app — it marks an item as noted. Renaming or adding a new field is unnecessary complexity. The `UpdateAsync` call already persists the toggle.

## 7. Swipe-to-delete with undo

**Decision**: Use MAUI `SwipeView` wrapping each item row. On swipe, call `DeleteItemCommand` which:
1. Removes the item from the observable collection immediately (optimistic UI)
2. Stores the deleted item + original index in a short-lived ViewModel field
3. Shows a temporary snackbar/toast with "Undo" button (CommunityToolkit.Maui `Snackbar`, or a custom overlay)
4. On undo tap: re-inserts the item at its original position and calls `AddAsync`
5. On timeout (3 seconds): calls `DeleteAsync` to commit the deletion permanently

**Edge case from spec**: If the user navigates away during the undo window, the deletion is committed immediately (dispose the undo state on `OnDisappearing`).

## 8. Drag-to-recategorise

**Decision**: Use MAUI drag-and-drop (`DragGestureRecognizer` / `DropGestureRecognizer`) on item rows and category headers. On successful drop onto a category header:
1. Update `ShoppingItem.CategoryId` via `UpdateAsync`
2. Record a `CategoryCorrection` via `ICorrectionService`
3. Refresh the grouped observable collection

**Note**: MAUI drag-and-drop within a `CollectionView` across group boundaries requires the drop target to be the category header element, not another item. This is the standard pattern and does not require a third-party library.

## 9. Settings screen

**Decision**: `SettingsViewModel` exposes a single `string AppVersion` property populated from `AppInfo.VersionString`. All other settings entries are removed. The existing `SettingDetailPage` and `SettingDetailViewModel` are retained but not reachable from the stripped settings screen (unused but not deleted, per FR-015 pattern).

## 10. Empty-state UI

**Decision**: `ShoppingListViewModel` exposes `bool IsListEmpty { get; }` as a computed property derived from the items collection count. In `ShoppingListPage.xaml`, two layouts are stacked: one visible when `IsListEmpty` is true (message + add-item CTA button), one visible when false (the grouped `CollectionView`). A `BoolToVisibilityConverter` (already exists in the project as `InvertedBoolConverter` + `ValueConverters`) handles the binding.
