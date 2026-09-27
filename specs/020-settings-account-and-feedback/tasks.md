# Tasks — 020 Settings: account deletion, About page, Send feedback

Test-first: each test is written and seen failing before its implementation.

## Server
- [x] T001 Contract tests: `UserAccountRepository.DeleteAsync`, `AppSessionTokenRepository.DeleteAllForAccountAsync`, `AlexaOAuthTokenRepository.DeleteAllForAccountAsync` (Sqlite + DynamoDB)
- [x] T002 Implement the three repository methods (both backends)
- [x] T003 Controller tests for `DELETE /users/me` (bearer, google token, unauthorized, designated household membership removed, order)
- [x] T004 Implement `UserAccountsController.DeleteAccount`

## Client
- [x] T005 Add `url_launcher`; Android `<queries>` for `mailto`/`https`
- [x] T006 `FeedbackService` tests + implementation
- [x] T007 `AccountDeletionService` tests (owned/non-owned/none shared, offline abort + retry, 401-as-done, error reporting) + implementation
- [x] T008 `HouseholdRepository.deleteAccount`/`deleteHousehold` (tests with a local HttpServer, matching existing tests); plus `HouseholdSyncService.discardPendingFor` so detached lists' queued sync records do not retry forever
- [x] T009 `AboutPage` widget tests + implementation
- [x] T010 `SettingsPage`: Send feedback first; remove Data & Privacy + licence rows; About card opens `AboutPage`; update `settings_page_test.dart`

## Gates
- [x] T011 `dotnet test` 371/371, `flutter test` 589/589; `flutter analyze` has no findings in changed files (pre-existing infos elsewhere)
- [ ] T012 Device check on the Pixel against the **dev** API: send feedback opens the composer (emulator: hands off to Gmail — verified); delete account end to end. **2026-09-27:** the dev API deploy is done (`deploy-aws.yml` env=dev triggered and completed; `curl -X DELETE .../users/me` now returns 401, not 405) — the on-device tap-through (Settings → About → Delete account, confirm, verify the account/session/shared-list side effects) still needs a signed-in device against dev; not run in this session (no emulator/device available)
- [ ] T013 Update `RELEASE-CHECKLIST.md` §3 (account deletion, in-app privacy link), §2 (014 P1-6), and the Play Data safety follow-up
