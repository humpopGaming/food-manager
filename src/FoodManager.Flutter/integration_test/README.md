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
- `multi_provider_sign_in_and_identity_test.dart` (spec 030) - five scenarios: email-code
  sign-in, Linked sign-in methods (list/add/remove/refuse last), merge after proof of both,
  offline sign-in message + Retry with the list still usable, and Alexa connect by account.
  Needs the branch API running locally in Development (email codes come from its dev sink
  `GET /dev/email-codes/latest`): `dotnet run --project src/FoodManager.Api` with
  `ASPNETCORE_ENVIRONMENT=Development`, then
  `flutter test --flavor dev integration_test/multi_provider_sign_in_and_identity_test.dart --dart-define=API_BASE_URL=https://10.0.2.2:5001`.
  Never point it at the dev or prod AWS API.
- `household_sync_test.dart` - a shared list stays in step with another phone in both directions:
  joins with an invite code, the other phone's item arrives after a pull-to-refresh, a voice item is
  categorised on this phone and sent back, an item added here reaches the server. The "other phone" is played over HTTP by the test. Needs the branch API running
  locally in Development (`dotnet run --project src/FoodManager.Api --urls https://0.0.0.0:5001`), then
  `flutter test --flavor dev integration_test/household_sync_test.dart --dart-define=API_BASE_URL=https://10.0.2.2:5001`.
  Never point it at the dev or prod AWS API.
- `categorisation_quality_data_richer_test.dart` (spec 033) - eight scenarios for the categorisation
  outcome data and opt-in Item-name sharing. Needs the branch API running locally in Development, then
  `flutter test --flavor dev integration_test/categorisation_quality_data_richer_test.dart --dart-define=API_BASE_URL=https://10.0.2.2:5001`.
  Never point it at the dev or prod AWS API. Scenario 8's host half is the report's "local server"
  Pester case, run by `deploy/test-all.ps1`.
- `categorisation_telemetry_accepted_test.dart` (issue #156) - the app's own categorisation outcome and
  opt-in Item name are accepted by whichever API `API_BASE_URL` names. The only spec 033 suite that
  runs against the deployed **dev** API; it leaves one test record of each kind there. Never prod.
- **Not covered here**: real Alexa voice commands (needs the Lambda + a linked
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

## Paywall screenshots (not a regression test)

`paywall_screenshots_test.dart` captures the eight pictures on the paywall carousel
(`assets/paywall/*.png`, listed in `lib/pages/paywall_slides.dart`). It runs the real app on the emulator with
invented demo data (in-memory recipes and meal plan, a signed-in demo account, premium switched on), calls no
server, and is deliberately not part of `deploy/test-all.ps1` or CI. Re-capture whenever a premium screen
changes visibly:

```powershell
cd src/FoodManager.Flutter
# emulator FoodManager_API35 booted; --no-uninstall keeps the app so its files can be copied out
flutter test --flavor dev --no-uninstall integration_test/paywall_screenshots_test.dart
./integration_test/pull_paywall_shots.ps1
adb uninstall com.humpopgaming.foodmanager   # optional: the dev and prod builds share this package
```

Each PNG is scaled to 600 px wide (about 120 KB). Look at them before committing: demo data only, no keyboard,
no error toast, nothing cut off.

## Store screenshots (not a regression test)

`store_screenshots_test.dart` captures the Google Play phone screenshots from the real app on the emulator, with
invented demo data (a "Weekly shop" list, recipes, a meal plan) and premium switched on. Like the paywall capture it
calls no server and is not part of `deploy/test-all.ps1` or CI. Re-capture whenever the UI changes visibly:

```powershell
cd src/FoodManager.Flutter
# emulator FoodManager_API35 booted
flutter test --flavor dev --no-uninstall integration_test/store_screenshots_test.dart
./integration_test/pull_store_shots.ps1
```

The pull script writes the PNGs (1080x2400, full size) into
`android/fastlane/metadata/android/en-GB/images/phoneScreenshots/`; copy them to `deploy/store-listing/` as
`screenshot-<name>.png` too. Look at each before committing: demo data only, no keyboard, no toast. Avoid demo
categories with exactly one item (the app words that "1 items"). The Play listing picks them up with **Play
Store: Update Listing**.
