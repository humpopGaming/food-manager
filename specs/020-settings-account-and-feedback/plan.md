# Plan — 020 Settings: account deletion, About page, Send feedback

## Server (`FoodManager.Api`)
- `IUserAccountRepository.DeleteAsync(Guid)`, `IAppSessionTokenRepository.DeleteAllForAccountAsync(Guid)`,
  `IAlexaOAuthTokenRepository.DeleteAllForAccountAsync(Guid)` — Sqlite + DynamoDB each.
  DynamoDB: all three live under PK `USER#{id}` (`META`, `ALEXATOKEN#*`, `SESSIONTOKEN#*`), so each
  method queries its SK prefix and batch-deletes; the META delete also removes the GSI3 entry.
- `UserAccountsController.DeleteAccount` (`DELETE /users/me`), auth as the others
  (bearer, else `googleIdToken` in the JSON body).
- Contract tests run against both backends (existing pattern); controller tests with Moq.

## Client (`FoodManager.Flutter`)
- `pubspec.yaml`: add `url_launcher` (mail composer + privacy link).
- `services/account_deletion_service.dart` — orchestrates: detach/delete/leave shared lists,
  `DELETE /users/me`, local cleanup. Injectable seams; tests use fakes (no network).
- `HouseholdRepository.deleteAccount(...)`, `HouseholdRepository.deleteHousehold(...)` if missing.
- `services/feedback_service.dart` — builds the mailto URI + body from `package_info_plus` /
  `device_info_plus`; `UrlLauncher` seam so tests never launch.
- `pages/about_page.dart` (new) — privacy link, analytics toggle (moved), licences, delete account.
- `pages/settings_page.dart` — Send feedback row on top; remove Data & Privacy card; the About
  card becomes a tappable row (version visible) that pushes `AboutPage`.
- Android manifest: `<queries>` entries for `mailto` and `https` (package visibility, API 30+).

## Verification
`dotnet test` (both backends), `flutter test`, `flutter analyze`, emulator/device: send feedback
opens the composer; delete account against the **dev** API only.
