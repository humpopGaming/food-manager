# Phase 1 Data Model: Shopping-List Interaction Fixes

No domain entity is added, removed, or changed in shape. This document records the two
existing entities this feature reads/writes and the one new **transient result type**
field needed to carry a category selection out of the edit sheet.

## Existing entities (unchanged)

### `ShoppingItem` (`lib/models/shopping_item.dart`)

Fields relevant to this feature — **no change**:

| Field | Type | Note |
|---|---|---|
| `categoryId` | `String` | Set by US1's fixed read path and by US2's dropdown |
| `quantity` | `double?` | US3 always supplies `≥ 1` from the add bar going forward; stays nullable so other producers (existing items, any future null-quantity path) are unaffected |
| `unit` | `String?` | Untouched by this feature |

Server-side (`FoodManager.Shared/Models/ShoppingItem.cs`) already carries the matching
`decimal? Quantity` / `string? Unit` — confirmed unchanged, no sync contract impact.

### `ShoppingList` (`lib/models/shopping_list.dart`)

| Field | Type | Note |
|---|---|---|
| `categoryOrder` | `List<String>` | Read more eagerly by US1's fix (re-read after `CategoryManagementPage` returns); persisted exactly as today via `ListRepository.setCategoryOrder` — no shape change |

### `CategoryCorrection` (`lib/models/category_correction.dart`)

| Field | Type | Note |
|---|---|---|
| `itemName`, `originalCategoryId`, `correctedCategoryId`, `timestamp` | as today | US2 writes a new instance via the existing `CorrectionService.record`, identical shape to the drag-to-recategorise call site — no schema change |

## New: `FmEditItemSheetResult` field addition (component-local, not persisted)

`lib/design/lists/edit_item_sheet.dart`'s `FmEditItemSheetResult` — the sheet's commit
payload — gains one field:

```dart
class FmEditItemSheetResult {
  const FmEditItemSheetResult({
    required this.name,
    required this.categoryId,   // NEW
    this.quantity,
    this.unit,
    this.note,
  });

  final String name;
  final String categoryId;      // NEW — the (possibly unchanged) selected category id
  final double? quantity;
  final String? unit;
  final String? note;
}
```

`FmEditItemSheet` itself gains a required `categories` list (all categories, for the
dropdown) and a required `currentCategoryId` input, mirroring how `name`/`quantity`/`unit`
/`note` are already passed in as the item's current values.

This is a widget-result type, not a persisted model — it exists only to carry the sheet's
selection back to `shopping_list_page.dart`'s existing commit handler, which already knows
how to write `item.categoryId` and call `CorrectionService.record`.

## State transitions

None new. Category reassignment via the dropdown follows the exact same state transition
as drag-to-recategorise: `item.categoryId: A → B` (+ a correction record iff `A != B`).
Quantity transitions: `null|N → M` where `M ≥ 1`, always whole.
