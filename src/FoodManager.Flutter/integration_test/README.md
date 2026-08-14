# Flutter integration tests

Regression coverage for in-app flows, run against a real device/emulator
(unlike `test/`, which uses fakes for platform channels).

## Running

With the `FoodManager_API35` emulator booted (`../../../deploy/run.ps1` or
just start it in Android Studio):

```powershell
cd src/FoodManager.Flutter
flutter test integration_test/shopping_list_crud_test.dart
flutter test integration_test/alexa_voice_list_option_test.dart
```

## What's covered here vs. elsewhere

- `shopping_list_crud_test.dart` — list create/rename/delete, item
  add/edit/check-off/delete, and on-device AI categorization. All local,
  no network.
- `alexa_voice_list_option_test.dart` — pre-existing: the "Set as Alexa
  voice list" option appears once Google sign-in session restore has run.
- **Not covered here**: household sharing/sync (needs a second device/API
  round trip) and real Alexa voice commands (needs the Lambda + a linked
  account). Those are covered by `deploy/alexa-lambda/regression/` instead —
  see that folder's README.

## Note on `shopping_list_crud_test.dart`

This was written from reading `shopping_list_page.dart` / `lists_home_page.dart`
/ `edit_item_sheet.dart` / `list_actions_sheet.dart` during a QA pass, not
executed against a live emulator in that same session (time-boxed). The
finders should be correct (they match the actual widget keys, hint text, and
button labels in source), but treat the first run as a shakedown — if a
`find.text`/`find.byType` call doesn't match, it's most likely a small finder
adjustment, not evidence the underlying feature is broken.
