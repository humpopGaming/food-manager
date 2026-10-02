# Flutter integration tests

Regression coverage for in-app flows, run against a real device/emulator
(unlike `test/`, which uses fakes for platform channels).

## Running

With the `FoodManager_API35` emulator booted (`../../../deploy/run.ps1` or
just start it in Android Studio):

```powershell
cd src/FoodManager.Flutter
flutter test --flavor dev integration_test/shopping_list_crud_test.dart
flutter test --flavor dev integration_test/alexa_voice_list_option_test.dart
```

## What's covered here vs. elsewhere

- `shopping_list_crud_test.dart` — list create/rename/delete, item
  add/edit/check-off/delete, and on-device AI categorization. All local,
  no network.
- `alexa_voice_list_option_test.dart` — the "Sync with Amazon Alexa" switch
  appears in the edit-list sheet once Google sign-in session restore has run.
- **Not covered here**: household sharing/sync (needs a second device/API
  round trip) and real Alexa voice commands (needs the Lambda + a linked
  account). Those are covered by `deploy/alexa-lambda/regression/` instead —
  see that folder's README.

## Note on the finders

Both suites were rewritten 2026-09-25 for the post-redesign UI (spec 014) and
now pass on the `FoodManager_API35` emulator. Each test points `path_provider`
at a fresh directory so persisted lists never leak between cases. The list
page loads asynchronously and runs a periodic sweep timer, so
`shopping_list_crud_test.dart` waits (in real time) for widgets instead of
relying on `pumpAndSettle`. If the UI changes, expect to update finders here
first: item names are capitalised on add, the add bar is keyed
`fm-add-item-bar-*`, and list Delete lives in the edit-list sheet.
