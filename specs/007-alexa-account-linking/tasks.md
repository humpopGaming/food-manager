---

description: "Task list for Alexa Account Linking"
---

# Tasks: Alexa Account Linking

**Input**: Design documents from `/specs/007-alexa-account-linking/`

**Prerequisites**: [plan.md](./plan.md), [spec.md](./spec.md), [research.md](./research.md), [data-model.md](./data-model.md), [contracts/oauth-account-linking.md](./contracts/oauth-account-linking.md), [contracts/user-voice-list-api.md](./contracts/user-voice-list-api.md), [contracts/alexa-intents-v2.md](./contracts/alexa-intents-v2.md), [quickstart.md](./quickstart.md)

**Tests**: Included throughout. Per constitution Principle III (Test-First, NON-NEGOTIABLE), every new/changed service, repository, and controller gets a test written before its implementation.

**Organization**: Tasks are grouped by user story (spec.md's five, in priority order P1→P5) to enable independent implementation and testing of each story, after a shared Foundational phase that every story depends on.

**Revision note**: This revision folds in `/speckit.analyze` findings. C1 (critical): FR-008/SC-004 — disconnecting an Alexa link — had zero task coverage; the `DELETE /users/me/alexa-link` endpoint, `household_repository.dart`'s `disconnectAlexa()`, and Settings' "Disconnect Alexa" control are now explicit tasks in US1 (T016, T018, T026, T028, T029). I1 (high): `AlexaOAuthToken`'s model/repository (and its tests) moved from User Story 2 into Foundational — it's genuinely needed by both US1 (`GET /users/me`'s `alexaLinked` status and the new disconnect endpoint) and US2 (token issuance), so US1 no longer has an undeclared dependency on US2-phase work. M1 (medium): T044 now explicitly notes the global `IShoppingListRepository`/`ICategoryRepository` `Program.cs` registrations must remain for `GoogleController`. L3 (low): the old no-op "confirm DI resolves" task was folded into T024.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: Which user story this task belongs to (US1–US5)
- File paths are exact and relative to the repository root

## Path Conventions

- Client: `src/FoodManager.Flutter/lib/...`, tests in `src/FoodManager.Flutter/test/...`
- Server: `src/FoodManager.Api/...`, `src/FoodManager.Shared/...`, tests in `tests/FoodManager.Api.Tests/...`

---

## Phase 1: Setup

**Purpose**: New dependencies and configuration scaffolding this feature needs (plan.md's Complexity Tracking; research.md §1/§5).

- [X] T001 [P] Add the `Google.Apis.Auth` NuGet package reference to `src/FoodManager.Api/FoodManager.Api.csproj` (research.md §1 — ID-token validation + Google authorization-code exchange).
- [X] T002 [P] Add the `google_sign_in` package to `src/FoodManager.Flutter/pubspec.yaml` and run `flutter pub get`.
- [X] T003 [P] Add `GoogleSignIn:ClientId`/`GoogleSignIn:ClientSecret` and `Alexa:OAuthClientId`/`Alexa:OAuthClientSecret` placeholder keys to `src/FoodManager.Api/appsettings.json` (empty/`"change-me-in-production"`, matching the existing `GoogleWebhook:SharedSecret` convention — research.md §5 keeps these config keys clearly distinct from that unrelated integration's config). Real values go in `dotnet user-secrets` locally, not committed.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: The signed-in identity primitive (`UserAccount`) and the Alexa OAuth token store (`AlexaOAuthToken`) are both needed by more than one story — `UserAccount` by every story; `AlexaOAuthToken` by US1 (`GET /users/me`'s link status and the disconnect endpoint) *and* US2 (token issuance) — so both live here rather than in a single story's phase (analysis finding I1). `AuthorizationCode`, used only by US2's OAuth code exchange, stays in US2. Nothing user-facing lands here.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete.

### Tests for Foundational (write first, confirm they fail before implementing)

- [X] T004 [P] Repository tests for `SqliteUserAccountRepository` — `GetOrCreateByGoogleSubjectAsync` creates on first call and updates `Email`/`Name` (not `GoogleSubject`) on a repeat call for the same subject; `SetDesignatedHouseholdAsync` sets/overwrites `DesignatedHouseholdId` — in `tests/FoodManager.Api.Tests/SqliteUserAccountRepositoryTests.cs` (new file, mirrors `SqliteHouseholdRepositoryTests.cs`'s style).
- [X] T005 [P] Unit tests for `GoogleIdentityService` — `ValidateIdTokenAsync` returns `(subject, email, name)` for a valid token and throws/returns null for an invalid one (via an injectable validator seam so the test doesn't hit real Google servers); `ExchangeAuthorizationCodeAsync` delegates to the injected flow and surfaces its result — in `tests/FoodManager.Api.Tests/GoogleIdentityServiceTests.cs` (new file).
- [X] T006 [P] Repository tests for `SqliteAlexaOAuthTokenRepository` — `IssueAsync` stores hashed tokens (assert the stored value isn't the raw token, research.md §4) and revokes any existing active row for the same `UserAccountId` first (FR-005 "replaced, not duplicated"); `FindByAccessTokenAsync` hashes-then-matches, excluding revoked/expired rows; `RotateAccessTokenAsync` updates the access-token hash/expiry in place without touching the refresh-token hash; `RevokeAllForAccountAsync` is idempotent (no error when nothing was linked, per the disconnect contract); `HasActiveTokenAsync` (added during implementation to back `GET /users/me`'s `alexaLinked` status) reflects issued/revoked state — in `tests/FoodManager.Api.Tests/SqliteAlexaOAuthTokenRepositoryTests.cs` (new file).

### Implementation for Foundational

- [X] T007 [P] Create the `UserAccount` model in `src/FoodManager.Shared/Models/UserAccount.cs`: `Id` (PK), `GoogleSubject` (unique-indexed string), `Email`, `Name`, `DesignatedHouseholdId` (`Guid?`), `CreatedAt` — mirrors `Household.cs`'s attribute style (data-model.md).
- [X] T008 Create `IUserAccountRepository`/`SqliteUserAccountRepository` in `src/FoodManager.Api/Services/IUserAccountRepository.cs`/`SqliteUserAccountRepository.cs`: `GetOrCreateByGoogleSubjectAsync(subject, email, name)`, `GetByIdAsync(id)`, `SetDesignatedHouseholdAsync(userAccountId, householdId)` — same `SQLiteAsyncConnection` + lazy `CreateTableAsync<T>()` pattern as `SqliteMembershipRepository`, sharing the existing `households.db` file.
- [X] T009 [P] Create the `AlexaOAuthToken` model in `src/FoodManager.Shared/Models/AlexaOAuthToken.cs` (`Id`, `UserAccountId`, `AccessTokenHash`, `RefreshTokenHash`, `AccessTokenExpiresAt`, `CreatedAt`, `RevokedAt` — unique indexes on both hash columns, data-model.md).
- [X] T010 Create `IAlexaOAuthTokenRepository`/`SqliteAlexaOAuthTokenRepository` in `src/FoodManager.Api/Services/`: `IssueAsync(userAccountId)` (revokes any existing active row for that account first, then inserts a new hashed access+refresh token pair), `FindByAccessTokenAsync(rawToken)` (hash-then-lookup, filters `RevokedAt IS NULL AND AccessTokenExpiresAt > now`), `RotateAccessTokenAsync(rawRefreshToken)` (hash-then-lookup by refresh hash, updates access-token hash/expiry in place), `RevokeAllForAccountAsync(userAccountId)` (idempotent).
- [X] T011 Create `GoogleIdentityService` in `src/FoodManager.Api/Services/GoogleIdentityService.cs`, wrapping `Google.Apis.Auth`: `ValidateIdTokenAsync(idToken)` via `GoogleJsonWebSignature.ValidateAsync`; `ExchangeAuthorizationCodeAsync(code, redirectUri)` via `GoogleAuthorizationCodeFlow` (research.md §1/§2).
- [X] T012 Register `IUserAccountRepository`, `IAlexaOAuthTokenRepository`, and `GoogleIdentityService` in `src/FoodManager.Api/Program.cs` (same `households.db` connection as the existing sharing tables), reading `GoogleSignIn:ClientId`/`ClientSecret` from `builder.Configuration` (same pattern as the existing `ApplicationInsights:ConnectionString` read).

**Checkpoint**: The server can verify a Google ID token, persist/resolve a `UserAccount` by Google subject, and issue/look up/revoke Alexa OAuth tokens. Nothing is reachable from the app or Alexa yet — user story implementation can now begin.

---

## Phase 3: User Story 1 - Sign in and choose a list to voice-enable (Priority: P1) 🎯 MVP

**Goal**: A user signs in to the app with Google, designates exactly one of their own lists — shared or not — as their Alexa voice list, and can disconnect Alexa again — entirely from within the app.

**Independent Test**: Sign in with Google, pick one existing list (local-only or shared), confirm the app records it as the voice list, then disconnect and confirm the status reflects that — no Alexa device involved (spec.md's Independent Test for US1, extended to cover FR-008's disconnect since `AlexaOAuthToken` is now available from Foundational).

### Tests for User Story 1 (write first, confirm they fail before implementing) ⚠️

- [X] T013 [P] [US1] Unit tests for `GoogleSignInService` — `signIn()`/`signOut()`, `currentAccount` reflects sign-in state, `idToken()` returns a fresh token on demand — in `src/FoodManager.Flutter/test/services/google_sign_in_service_test.dart` (new file).
- [X] T014 [P] [US1] Controller tests for `UserAccountsController.POST /users/me/voice-list` — never-shared list creates a new household (mirrors `HouseholdsController.GenerateInvite`'s new-household branch) and ensures a device `Membership`; already-shared `householdId` requires the caller's `deviceId` to be `Household.OwnerDeviceId` (403 otherwise, per spec Edge Case: non-owner cannot designate); either branch ensures a `"google:{sub}"` `Membership` with `Label` = the account's Google name (falling back to email); invalid/expired `googleIdToken` → 401 — in `tests/FoodManager.Api.Tests/UserAccountsControllerTests.cs` (new file).
- [X] T015 [P] [US1] Controller tests for `UserAccountsController.GET /users/me` — returns email/name/designated-list/`alexaLinked` status, reading real `IAlexaOAuthTokenRepository` state (available from Foundational) — `alexaLinked` is `false` before any token is issued and `true` after `IAlexaOAuthTokenRepository.IssueAsync` is called directly in the test setup — in the same `UserAccountsControllerTests.cs`.
- [X] T016 [P] [US1] Controller tests for `UserAccountsController.DELETE /users/me/alexa-link` — idempotent when nothing was ever linked (no error, still 204); when a token exists (issued directly via `IAlexaOAuthTokenRepository.IssueAsync` in test setup), revokes it and leaves `DesignatedHouseholdId` untouched — in the same `UserAccountsControllerTests.cs` (closes analysis finding C1 / FR-008 / SC-004).
- [X] T017 [P] [US1] Unit tests for `household_repository.dart`'s new `designateVoiceList(...)`/`fetchVoiceLinkStatus()`, calling the new endpoints with a fresh Google ID token — in `src/FoodManager.Flutter/test/services/household_repository_test.dart`.
- [X] T018 [P] [US1] Unit tests for `household_repository.dart`'s new `disconnectAlexa()`, calling `DELETE /users/me/alexa-link` with a fresh Google ID token — in the same `household_repository_test.dart` (closes C1).
- [X] T019 [P] [US1] Widget tests for Settings' new "ALEXA" section in `src/FoodManager.Flutter/test/pages/settings_page_test.dart`: signed-out shows a "Sign in with Google" row; signed-in-with-no-list-yet shows a prompt; signed-in-with-a-designated-list shows that list's name and a "Disconnect Alexa" control when `alexaLinked` is true (closes C1).
- [X] T020 [P] [US1] Widget tests for `list_actions_sheet.dart`'s new "Set as Alexa voice list" action in `src/FoodManager.Flutter/test/pages/list_actions_sheet_test.dart`: visible only when owner AND signed in with Google; hidden for a non-owner or when signed out (never-shared lists have no owner distinction, so always eligible when signed in, matching `isOwnedByDevice`'s existing null-means-owned rule).

### Implementation for User Story 1

- [X] T021 [P] [US1] Create the `GoogleAccount` model in `src/FoodManager.Flutter/lib/models/google_account.dart` (`email`, `name` — the cached signed-in identity; the ID token itself stays inside the `google_sign_in` plugin's own managed state).
- [X] T022 [US1] Create `GoogleSignInService` in `src/FoodManager.Flutter/lib/services/google_sign_in_service.dart` wrapping the `google_sign_in` plugin: `currentAccount`, `signIn()`, `signOut()`, `idToken()` (fetches a fresh ID token on demand for API calls).
- [X] T023 [US1] Wire `GoogleSignInService` into `AppServices` in `src/FoodManager.Flutter/lib/services/app_services.dart`, same constructor-injection pattern as the existing services.
- [X] T024 [US1] Implement `UserAccountsController.POST /users/me/voice-list` in `src/FoodManager.Api/Controllers/UserAccountsController.cs` (new file) per contracts/user-voice-list-api.md steps 1-6: validate `googleIdToken` via `GoogleIdentityService`; upsert `UserAccount`; create-or-reuse the household (reusing `IHouseholdRepository.CreateAsync` + `IHouseholdShoppingDataFactory.SeedAsync` for a never-shared list, or verifying `deviceId == Household.OwnerDeviceId` for an already-shared one); ensure device + `"google:{sub}"` `Membership` rows (research.md §6/§7); set `DesignatedHouseholdId`. Confirm the controller's constructor injection (`IUserAccountRepository`, `IHouseholdRepository`, `IMembershipRepository`, `IHouseholdShoppingDataFactory`, `GoogleIdentityService`) resolves cleanly against Foundational's `Program.cs` registrations — no new registrations expected here.
- [X] T025 [US1] Implement `UserAccountsController.GET /users/me` per contract (email/name/designated list/`alexaLinked`, reading `IAlexaOAuthTokenRepository` directly — no placeholder/hardcoded value needed since Foundational already provides it).
- [X] T026 [US1] Implement `UserAccountsController.DELETE /users/me/alexa-link` per contract: validate `googleIdToken`, resolve `UserAccount`, call `IAlexaOAuthTokenRepository.RevokeAllForAccountAsync` — idempotent, does not clear `DesignatedHouseholdId` (closes C1).
- [X] T027 [US1] Add `designateVoiceList({householdId?, listName?, deviceId, items?, categories?})` and `fetchVoiceLinkStatus()` to `household_repository.dart` (`src/FoodManager.Flutter/lib/services/household_repository.dart`), calling the T024/T025 endpoints with `GoogleSignInService.idToken()`.
- [X] T028 [US1] Add `disconnectAlexa()` to `household_repository.dart`, calling the T026 endpoint (closes C1).
- [X] T029 [US1] Add an "ALEXA" section to `settings_page.dart` (`src/FoodManager.Flutter/lib/pages/settings_page.dart`): sign-in/out row (via `GoogleSignInService`), current designated-list display and a "Disconnect Alexa" row when `alexaLinked` is true (via `fetchVoiceLinkStatus()`/`disconnectAlexa()`), matching the existing `_section`/`_Card`/`_Row` styling (closes C1).
- [X] T030 [US1] Add an owner-only "Set as Alexa voice list" action to `list_actions_sheet.dart` (`src/FoodManager.Flutter/lib/pages/list_actions_sheet.dart`), alongside the existing Share/Delete actions, calling `designateVoiceList(...)`; visible only when `GoogleSignInService.currentAccount != null`.

**Checkpoint**: A signed-in user can designate a voice list and disconnect Alexa end-to-end from the app, independently of Alexa/OAuth — matches spec.md's Independent Test for US1 and closes FR-008/SC-004.

---

## Phase 4: User Story 2 - Link an Alexa account using Google sign-in (Priority: P2)

**Goal**: A user completes Amazon's official OAuth account-linking flow, authenticating via the same Google sign-in, so their Alexa account becomes tied to their `UserAccount`.

**Independent Test**: Enable the skill in the Alexa app, complete Google sign-in on Amazon's linking screen, and confirm Alexa reports a successful link — independent of whether any voice command has been spoken yet (spec.md's Independent Test for US2).

### Tests for User Story 2 (write first, confirm they fail before implementing) ⚠️

- [X] T031 [P] [US2] Repository tests for `SqliteAuthorizationCodeRepository` — single-use atomic redemption (mirrors `SqliteInviteRepositoryTests`' race/expiry cases exactly, research.md §1/§3), expired-code rejection, redirect-uri stored and retrievable — in `tests/FoodManager.Api.Tests/SqliteAuthorizationCodeRepositoryTests.cs` (new file).
- [X] T032 [P] [US2] `OAuthControllerTests` in `tests/FoodManager.Api.Tests/OAuthControllerTests.cs` (new file, Moq-mocked repositories/`GoogleIdentityService` matching `AlexaControllerTests`' style): `/oauth/authorize` — unknown `client_id`/`redirect_uri` → 400, no redirect; valid → 302 to Google with correlated `state`. `/oauth/google-callback` — `error` param → redirects to Amazon's original `redirect_uri` with `error=access_denied`; success → upserts `UserAccount`, mints an `AuthorizationCode`, redirects to Amazon's `redirect_uri` with a `code`. `/oauth/token` — `authorization_code` grant: happy path issues tokens (via the Foundational `IAlexaOAuthTokenRepository`) and revokes any prior active token for that account; reused/expired code → `400 {error: "invalid_grant"}`; mismatched `redirect_uri` → `400 {error: "invalid_grant"}`; `refresh_token` grant: valid refresh token rotates the access token; revoked/unknown refresh token → `400 {error: "invalid_grant"}`.

### Implementation for User Story 2

- [X] T033 [US2] Create the `AuthorizationCode` model in `src/FoodManager.Shared/Models/AuthorizationCode.cs` (`Code` PK, `UserAccountId`, `RedirectUri`, `CreatedAt`, `ExpiresAt`, `RedeemedAt` — mirrors `Invite.cs`, data-model.md).
- [X] T034 [US2] Create `IAuthorizationCodeRepository`/`SqliteAuthorizationCodeRepository` in `src/FoodManager.Api/Services/`: `GenerateAsync(userAccountId, redirectUri, validFor?)` (256-bit random code, research.md §3), `RedeemAsync(code)` (atomic conditional `UPDATE`, mirrors `SqliteInviteRepository.RedeemAsync`).
- [X] T035 [US2] Register `IAuthorizationCodeRepository` in `Program.cs` (same `households.db` connection); read `Alexa:OAuthClientId`/`OAuthClientSecret` and the Amazon redirect-uri allow-list from configuration.
- [X] T036 [US2] Implement `OAuthController.GET /oauth/authorize` in `src/FoodManager.Api/Controllers/OAuthController.cs` (new file) per contracts/oauth-account-linking.md: validate `client_id`/`redirect_uri`, redirect to Google's consent screen with a correlated `state` that recovers Amazon's original `redirect_uri`/`state` after the Google hop.
- [X] T037 [US2] Implement `OAuthController.GET /oauth/google-callback` per contract: handle `error` (cancelled sign-in, spec Edge Case) vs. `code` (exchange via `GoogleIdentityService`, upsert `UserAccount`, mint an `AuthorizationCode` bound to Amazon's original `redirect_uri`, redirect back to Amazon).
- [X] T038 [US2] Implement `OAuthController.POST /oauth/token` per contract: `authorization_code` grant (redeem code, verify `redirect_uri` match, issue tokens via the Foundational `IAlexaOAuthTokenRepository.IssueAsync`) and `refresh_token` grant (`RotateAccessTokenAsync`); RFC 6749 §5.2 error-response shape on failure, not this project's usual RFC 7807 problem-details shape (contract note).

**Checkpoint**: Account linking is completable end-to-end against a running server (verified manually per quickstart.md US2 against a real Alexa developer-console skill + Google Cloud OAuth client — no Alexa sandbox exists in this automated test suite).

---

## Phase 5: User Story 3 - Voice add/edit/delete operate on the linked user's list (Priority: P3)

**Goal**: `AlexaController`'s intents resolve to the calling Alexa account's linked `UserAccount` and that account's designated household, instead of the current fixed global list.

**Independent Test**: With two separate users each linked to their own Alexa account, add/edit/delete an item by voice on one and verify it appears only on that user's designated list, never the other's (spec.md's Independent Test for US3).

### Tests for User Story 3 (write first, confirm they fail before implementing) ⚠️

- [X] T039 [P] [US3] Update `AlexaControllerTests` in `tests/FoodManager.Api.Tests/AlexaControllerTests.cs`: a request carrying a valid, linked, list-designated access token now resolves `IShoppingListRepository`/`ICategoryRepository` via a mocked `IHouseholdShoppingDataFactory` for that token's household (replacing the fixed-repository assumptions the existing tests make); asserts the household-scoped `ShoppingHub.NotifyItemAdded/Updated/Deleted(hub, householdId, dto)` overloads are called, not the legacy no-householdId ones.
- [X] T040 [P] [US3] Add a cross-household isolation test to `AlexaControllerTests.cs`: two requests with different valid tokens (different `UserAccount`s, different `DesignatedHouseholdId`s) each resolve to their own household's repositories — asserting the factory is invoked with the correct, distinct household id per request.

### Implementation for User Story 3

- [X] T041 [US3] Add a private `ResolveLinkedUserAccountAsync(IntentRequest)` helper to `src/FoodManager.Api/Controllers/AlexaController.cs`: reads `Session.User.AccessToken`, hashes it, calls `IAlexaOAuthTokenRepository.FindByAccessTokenAsync`, returns the matched `UserAccount` (via `IUserAccountRepository.GetByIdAsync`) or `null` — per contracts/alexa-intents-v2.md.
- [X] T042 [US3] Rewrite `HandleAddItemAsync`/`HandleEditItemAsync`/`HandleDeleteItemAsync` in `AlexaController.cs` to call T041, then resolve `IShoppingListRepository`/`ICategoryRepository` via `IHouseholdShoppingDataFactory.CreateShoppingListRepository(userAccount.DesignatedHouseholdId.Value)`/`CreateCategoryRepository(...)` instead of the constructor-injected fixed repositories, for the case where an account is linked and has a designated list.
- [X] T043 [US3] Swap the `ShoppingHub.NotifyItemAdded/Updated/Deleted` calls in `AlexaController.cs`'s intent handlers to the household-scoped overloads (`NotifyItemAdded(hub, householdId.ToString(), dto)`, etc.), matching `HouseholdItemsController`'s existing usage (FR-013, contracts/alexa-intents-v2.md's Broadcast change).
- [X] T044 [US3] Update `AlexaController`'s constructor to depend on `IHouseholdShoppingDataFactory`, `IUserAccountRepository`, `IAlexaOAuthTokenRepository` (dropping the fixed `IShoppingListRepository`/`ICategoryRepository` injection it uses today); update its `Program.cs` registration accordingly. **The existing global `IShoppingListRepository`/`ICategoryRepository` `Program.cs` registrations (`new JsonShoppingListRepository(dataDir)` / `new JsonCategoryRepository(dataDir)`) MUST remain in place** — only `AlexaController`'s own constructor changes; `GoogleController` still depends on those global registrations unchanged (FR-012, analysis finding M1).

**Checkpoint**: Voice add/edit/delete work end-to-end against the correct household for a linked, list-designated account, verified isolated from other linked accounts.

---

## Phase 6: User Story 4 - Voice commands from an unlinked account are rejected clearly (Priority: P4)

**Goal**: An unlinked Alexa account gets Alexa's standard "link your account" prompt; a linked account with no designated list yet gets a distinct "choose a list in the app" prompt — neither mutates any list.

**Independent Test**: Invoke the skill's intents from an Alexa account that has never completed linking and verify a `LinkAccount`-card response, no item changes made anywhere (spec.md's Independent Test for US4).

### Tests for User Story 4 (write first, confirm they fail before implementing) ⚠️

- [X] T045 [P] [US4] Add three cases to `AlexaControllerTests.cs`: (1) no `Session.User.AccessToken` present → response is `TellWithLinkAccountCard`, no repository method invoked; (2) token present but not found by `FindByAccessTokenAsync` (or found with `RevokedAt` set, or expired) → same `LinkAccount` response, no repository method invoked; (3) token resolves to a `UserAccount` with `DesignatedHouseholdId == null` → a distinct plain-text `Tell` (not a `LinkAccount` card), no repository method invoked.

### Implementation for User Story 4

- [X] T046 [US4] Add the three response branches to `AlexaController.cs`'s intent handlers, using `ResolveLinkedUserAccountAsync` (T041): `null` result → `TellWithLinkAccountCard`; non-null result with `DesignatedHouseholdId == null` → distinct `Tell` directing the user to the app; both return immediately, before T042's repository resolution runs (contracts/alexa-intents-v2.md's response-branch table).

**Checkpoint**: `AlexaController` now fully matches contracts/alexa-intents-v2.md — all three states (unlinked, linked-no-list, linked-with-list) are covered end-to-end (US3 + US4 together).

---

## Phase 7: User Story 5 - Change the designated voice list (Priority: P5)

**Goal**: A signed-in user re-designates a different one of their lists as the voice list, without repeating Amazon's account-linking step.

**Independent Test**: For an already-linked user, change the designated voice list from the app, then verify a subsequent voice add/edit/delete applies to the new list and no longer the old one, without redoing account linking (spec.md's Independent Test for US5).

### Tests for User Story 5 (write first, confirm they fail before implementing) ⚠️

- [X] T047 [P] [US5] Add a test to `UserAccountsControllerTests.cs`: calling `POST /users/me/voice-list` a second time for an already-linked `UserAccount`, targeting a different household, overwrites `DesignatedHouseholdId` and leaves that account's `AlexaOAuthToken` row(s) completely untouched (no re-issue, no revoke) — asserting US5's "no re-link required."
- [X] T048 [P] [US5] Widget test in `list_actions_sheet_test.dart`: designating a second list while one is already designated succeeds, and a subsequent `settings_page_test.dart` read of the Alexa section reflects the new list's name.

### Implementation for User Story 5

- [X] T049 [US5] Verify/finish `settings_page.dart`'s Alexa section (built in US1, T029) reflects whichever list is *currently* designated after a re-designation — no new endpoint needed, since T024's `POST /users/me/voice-list` (US1) already unconditionally overwrites `DesignatedHouseholdId` and T030's list-actions-sheet action (US1) already calls it per-list; this task closes any remaining gap between "designate for the first time" and "change an existing designation" (e.g., confirming the UI doesn't show a stale list name after re-designation without a manual refresh).

**Checkpoint**: All five user stories are independently functional per spec.md.

---

## Phase 8: Polish & Cross-Cutting Concerns

**Purpose**: Verification and hardening that spans multiple stories.

- [X] T050 [P] Security review pass (plan.md's flagged deviation — this is the first real auth surface in `FoodManager.Api`): confirm raw access/refresh tokens and Google ID tokens never appear in `ServerErrorEventLogger`/Application Insights output or in any RFC 7807 problem-details response body.
- [ ] T051 [P] Run quickstart.md end-to-end against a real Alexa developer-console skill and Google Cloud OAuth clients (manual verification — the automated test suite has no Alexa/Google sandbox).

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies — can start immediately.
- **Foundational (Phase 2)**: Depends on Setup — BLOCKS all user stories.
- **User Story 1 (Phase 3)**: Depends on Foundational only (now genuinely self-contained, including disconnect, since `AlexaOAuthToken` lives in Foundational).
- **User Story 2 (Phase 4)**: Depends on Foundational only — **independent of US1** (its `/oauth/google-callback` upserts a `UserAccount` itself; it does not require US1's app-side UI to have run first, per US2 Acceptance Scenario 4/spec Edge Case).
- **User Story 3 (Phase 5)**: Depends on **User Story 2** (needs `OAuthController` to have actually issued a token for there to be anything meaningful to resolve at request time) — not on US1.
- **User Story 4 (Phase 6)**: Depends on **User Story 3** (extends the same `ResolveLinkedUserAccountAsync` helper and intent-handler structure T041/T042 build).
- **User Story 5 (Phase 7)**: Depends on **User Story 1** (reuses its designation endpoint and UI) — independent of US2/US3/US4.
- **Polish (Phase 8)**: Depends on all desired user stories being complete.

### Within Each User Story

- Tests MUST be written and FAIL before implementation.
- Models before repositories; repositories before controllers/services; controllers/services before UI.
- Story complete before moving to the next priority (or run US1/US2 in parallel, per the graph above, if staffed).

### Parallel Opportunities

- All Setup tasks (T001-T003) can run in parallel.
- Foundational tests T004-T006 can run in parallel; T007/T009 (models) can run in parallel with each other and with the tests.
- **US1 and US2 can be implemented in parallel** once Foundational is done (no shared files besides `Program.cs`, which needs a small manual merge either way).
- Within US1: T013-T020 (tests) in parallel; T021 in parallel with the controller-side T024-T026.
- Within US2: T031-T032 (tests) in parallel.
- US3 must wait for US2 (T036-T038); US4 must wait for US3.

---

## Parallel Example: User Story 1

```bash
# Launch all tests for User Story 1 together:
Task: "Unit tests for GoogleSignInService in src/FoodManager.Flutter/test/services/google_sign_in_service_test.dart"
Task: "Controller tests for POST /users/me/voice-list in tests/FoodManager.Api.Tests/UserAccountsControllerTests.cs"
Task: "Controller tests for GET /users/me in tests/FoodManager.Api.Tests/UserAccountsControllerTests.cs"
Task: "Controller tests for DELETE /users/me/alexa-link in tests/FoodManager.Api.Tests/UserAccountsControllerTests.cs"
Task: "Unit tests for household_repository.dart's designateVoiceList()/fetchVoiceLinkStatus()"
Task: "Unit tests for household_repository.dart's disconnectAlexa()"
Task: "Widget tests for Settings' ALEXA section in settings_page_test.dart"
Task: "Widget tests for list_actions_sheet.dart's Set as Alexa voice list action"
```

## Parallel Example: User Story 2

```bash
# Launch all tests for User Story 2 together:
Task: "Repository tests for SqliteAuthorizationCodeRepository (atomic single-use redeem)"
Task: "OAuthControllerTests (authorize/google-callback/token, all branches)"
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Complete Phase 1: Setup.
2. Complete Phase 2: Foundational (CRITICAL — blocks all stories).
3. Complete Phase 3: User Story 1.
4. **STOP and VALIDATE**: a signed-in user can designate a voice list and disconnect Alexa, fully in-app, with no Alexa device involved.

### Incremental Delivery

1. Setup + Foundational → foundation ready.
2. US1 → validate independently (MVP: in-app setup and disconnect both work).
3. US2 → validate independently (account linking works, against a real Alexa skill + Google OAuth client).
4. US3 (needs US2) → validate voice add/edit/delete against the correct list.
5. US4 (needs US3) → validate clean rejection for unlinked/not-yet-configured accounts.
6. US5 (needs US1) → validate changing the designated list without re-linking.
7. Polish → security review + full quickstart.md pass.

### Notes

- [P] tasks = different files, no dependencies.
- [Story] label maps task to specific user story for traceability.
- Verify tests fail before implementing (constitution Principle III).
- This feature is the first to give `FoodManager.Api` a real authentication surface — treat T032/T039/T040/T045 (the security-relevant negative-path tests) as non-negotiable, not nice-to-haves.
- Commit after each task or logical group; stop at any checkpoint to validate a story independently.
