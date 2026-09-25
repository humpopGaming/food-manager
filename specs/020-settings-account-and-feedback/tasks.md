# Tasks — 020 Settings: account deletion, About page, Send feedback

Test-first: each test is written and seen failing before its implementation.

## Server
- [x] T001 Contract tests: `UserAccountRepository.DeleteAsync`, `AppSessionTokenRepository.DeleteAllForAccountAsync`, `AlexaOAuthTokenRepository.DeleteAllForAccountAsync` (Sqlite + DynamoDB)
- [x] T002 Implement the three repository methods (both backends)
- [x] T003 Controller tests for `DELETE /users/me` (bearer, google token, unauthorized, designated household membership removed, order)
- [x] T004 Implement `UserAccountsController.DeleteAccount`

## Client
- [ ] T005 Add `url_launcher`; Android `<queries>` for `mailto`/`https`
- [ ] T006 `FeedbackService` tests + implementation
- [ ] T007 `AccountDeletionService` tests (owned/non-owned/none shared, offline abort + retry, 401-as-done, error reporting) + implementation
- [ ] T008 `HouseholdRepository.deleteAccount`/`deleteHousehold` (tests with a local HttpServer, matching existing tests)
- [ ] T009 `AboutPage` widget tests + implementation
- [ ] T010 `SettingsPage`: Send feedback first; remove Data & Privacy + licence rows; About card opens `AboutPage`; update `settings_page_test.dart`

## Gates
- [ ] T011 `dotnet test`, `flutter test`, `flutter analyze` green
- [ ] T012 Device check on the Pixel against the **dev** API: send feedback opens the composer; delete account end to end
- [ ] T013 Update `RELEASE-CHECKLIST.md` §3 (account deletion, in-app privacy link), §2 (014 P1-6), and the Play Data safety follow-up
