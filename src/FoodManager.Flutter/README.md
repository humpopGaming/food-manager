# FoodManager Flutter POC

A Flutter proof-of-concept of the MAUI app's Shopping List page (`src/FoodManager.Mobile/Views/ShoppingListPage.xaml`).

Data is hardcoded in-memory (`lib/models.dart`) — there is no backend/service layer, category
suggestion is a keyword lookup instead of the real `IAiCategorizationService`.

## Functionality ported

- Grouped-by-category list with progress bar (checked / total) that animates.
- Checkbox tap toggles purchased; item then moves into the collapsible "checked items" section.
- Single tap on a name toggles a strike-through (undo by tapping again); double tap opens an
  edit sheet (name, quantity +/-, unit chips, note) mirroring `Popups/EditItemPopup.xaml`.
- Swipe right on a row to check it off, swipe left to delete it.
- Deleting shows a 4-second "removed" snackbar with UNDO.
- Drag the grip handle (⠿) onto another row to reorder/recategorize, or onto a category header
  to recategorize directly.
- Add-item bar at the bottom with a circular submit button; adding shows a "Sorted into
  {category}" toast for 2.5s.
- Empty state ("Nothing to grab.") and all-done state ("Everything's grabbed.").

## Run

Requires the Flutter SDK (not installed in this environment — this POC was written but not
compiled/run here).

```
cd flutter_poc
flutter pub get
flutter run --flavor dev
```
