# UI Contracts: Smart Shopping List v1

**Date**: 2026-06-30 | **Feature**: 002-v1-local-shopping-list

These contracts define what each screen exposes to the ViewModel layer and what gestures/commands must be supported. They are the boundary between View and ViewModel and drive the TDD test cases.

---

## ShoppingListPage

### ViewModel bindings (ShoppingListViewModel)

| Property | Type | Description |
|----------|------|-------------|
| `GroupedItems` | `ObservableCollection<ShoppingItemGroup>` | Items grouped by category, in user-defined category order |
| `IsListEmpty` | `bool` | True when `GroupedItems` contains no items across all groups |
| `PendingUndoItem` | `ShoppingItem?` | Non-null during the 3-second undo window after a swipe-delete |
| `UndoMessage` | `string` | e.g. "Milk deleted" — shown in the undo snackbar |

### Commands (ShoppingListViewModel)

| Command | Parameter | Effect |
|---------|-----------|--------|
| `ToggleStrikeThroughCommand` | `ShoppingItem` | Flips `IsPurchased`; calls `UpdateAsync`; updates observable collection |
| `DeleteItemCommand` | `ShoppingItem` | Removes from collection immediately; starts 3s undo window; commits delete on timeout |
| `UndoDeleteCommand` | — | Re-inserts `PendingUndoItem` at its original position; cancels timeout |
| `MoveItemToCategoryCommand` | `(ShoppingItem item, Category target)` | Updates `CategoryId`; calls `UpdateAsync`; records `CategoryCorrection`; refreshes groups |
| `NavigateToAddItemCommand` | — | `Shell.Current.GoToAsync("AddItemPage")` |

### Gestures (View responsibility)

| Gesture | Target | Wires to |
|---------|--------|----------|
| Tap | Item row | `ToggleStrikeThroughCommand` |
| Swipe left or right | Item row (`SwipeView`) | `DeleteItemCommand` |
| Drag start | Item row | Carries `ShoppingItem` as drag data |
| Drop | Category header | `MoveItemToCategoryCommand` with dropped item + target category |

### Empty state (US5)

When `IsListEmpty` is true:
- Show: a centred message ("Your shopping list is empty") and a button ("Add your first item")
- Hide: the grouped `CollectionView`
- The button wires to `NavigateToAddItemCommand`

---

## AddItemPage / AddItemViewModel

*(Existing — no changes required for v1 beyond ensuring `IAiCategorizationService.SuggestCategoryAsync` is called with the current category list and returns a `Guid`.)*

### Existing flow (verify still correct after interface change)

1. User types item name → taps "Add"
2. `AddItemViewModel` calls `IAiCategorizationService.SuggestCategoryAsync(name, categories)`
3. Receives `Guid categoryId`
4. Creates `ShoppingItem` with that `CategoryId`
5. Calls `IShoppingListService.AddAsync`
6. Navigates back to `ShoppingListPage`

---

## CategoriesPage / CategoryManagementPage

*(Existing — one behavioural change: delete must be blocked for system categories)*

### Changed behaviour

| Scenario | Old | New |
|----------|-----|-----|
| User taps Delete on "Uncategorized" | Allowed | Blocked — show alert "This category cannot be deleted." |

The block is enforced at the service layer (`JsonCategoryService.DeleteAsync`) and surfaced to the user via the ViewModel catching the `InvalidOperationException` and showing a UI alert.

---

## SettingsPage / SettingsViewModel

*(Simplified — version display only per FR-012)*

### ViewModel bindings

| Property | Type | Description |
|----------|------|-------------|
| `AppVersion` | `string` | `AppInfo.VersionString` — e.g. "1.0" |

All other settings entries and navigation to `SettingDetailPage` are removed from this screen. `SettingDetailPage` and `SettingDetailViewModel` files are retained in the project but are no longer reachable.

---

## Acceptance criteria traceability

| User Story | Contract element |
|------------|-----------------|
| US1 — Add & auto-categorise | `AddItemViewModel` → `SuggestCategoryAsync(name, categories)` → `GroupedItems` refresh |
| US2 — Correct category by drag | `MoveItemToCategoryCommand`; `ICorrectionService.RecordAsync` |
| US3 — Tick off or remove | `ToggleStrikeThroughCommand`; `DeleteItemCommand` + `UndoDeleteCommand` |
| US4 — Manage categories | `CategoryManagementPage` delete guard on `IsSystemDefault` |
| US5 — Empty state | `IsListEmpty` binding + empty-state layout |
