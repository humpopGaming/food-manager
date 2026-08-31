---
description: "Task list for feature implementation"
---

# Tasks: Alexa Connect Experience

**Input**: Design documents from `/specs/012-alexa-connect-experience/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md

**Tests**: Test tasks are **MANDATORY** here — constitution Principle III (Test-First) is
NON-NEGOTIABLE. Every implementation task is preceded by its failing test task; Red-Green-Refactor
strictly. A test task is not "done" until it fails for the right reason.

**Organization**: Grouped by user story so each is independently implementable and testable.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: US1–US6, mapping to spec.md's user stories
- All paths are repo-relative from `C:\repos\food-manager.worktrees\alexa-connect-experience\`

## Path Conventions

- Flutter client: `src/FoodManager.Flutter/lib/`, tests in `src/FoodManager.Flutter/test/` (mirrors `lib/`)
- Server: `src/FoodManager.Api/`, `src/FoodManager.Shared/`, tests in `tests/FoodManager.Api.Tests/`

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Dependencies and platform configuration. Nothing here is testable on its own; it is
what makes the foundational phase compilable.

- [X] T000 Amend `.specify/memory/constitution.md` to **v2.1.0** (Principle IV narrowed to permit anonymous, consent-toggleable product analytics while list/category/item/correction data still never leave the device except via explicit sharing; amendment note + Version/Last-Amended bump; rationale per research.md §11). **This governance change MUST land and be committed before any analytics task (T031+).** Pre-approved by the maintainer in the design grilling.
- [X] T001 [P] Add `flutter_secure_storage`, `url_launcher`, `firebase_core`, `firebase_analytics` to `src/FoodManager.Flutter/pubspec.yaml` and run `flutter pub get` (plan.md §Complexity Tracking justifies each)
- [X] T002 [P] Add the `com.google.gms:google-services` classpath to `src/FoodManager.Flutter/android/build.gradle` and apply the plugin in `src/FoodManager.Flutter/android/app/build.gradle`. **Gate on T003**: only apply the plugin once `google-services.json` exists, otherwise the Android build fails. Committing the classpath line (commented or guarded) is fine ahead of the file.
- [ ] T003 Add `src/FoodManager.Flutter/android/app/google-services.json` from the Firebase console (Firebase app registered against the maintainer's existing Google Cloud project, quickstart.md §1). **MAINTAINER-MANUAL** — an implementation agent cannot generate a valid file. Until it is present, T002's Gradle plugin is left unapplied so `flutter test` and `dotnet test` still run green; the emulator/device run and GA4 DebugView steps (T099, Phase 4) are blocked on this file.
- [X] T004 [P] Add the `autoVerify` App Link `<intent-filter>` for `https://{api-domain}/alexa/linked` **and** the `google_analytics_adid_collection_enabled=false` / `google_analytics_default_allow_ad_personalization_signals=false` meta-data to `src/FoodManager.Flutter/android/app/src/main/AndroidManifest.xml` (contracts/app-to-app-linking.md, contracts/analytics-events.md)
- [X] T005 [P] Add Alexa link build constants (`alexaSkillClientId`, `alexaSkillStage`, `alexaRedirectUri`, `alexaSkillAsin`) to `src/FoodManager.Flutter/lib/services/api_config.dart`
- [ ] T006 Create `src/FoodManager.Api/wwwroot/.well-known/assetlinks.json` with the release signing cert SHA-256 fingerprint, and serve `wwwroot` as static content with `application/json` and no redirect in `src/FoodManager.Api/Program.cs` (quickstart.md §3)
- [ ] T007 [P] Configure the Alexa developer console: register `https://{api-domain}/alexa/linked` as a skill redirect URL and enable App-to-App account linking (manual, quickstart.md §2)

**Checkpoint**: Project builds with the new dependencies; platform config in place.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: The server correlation/session machinery and the client's single-source-of-truth
plumbing. **No user story can begin until this phase is complete** — every story reads
`VoiceLinkStatus` and every connect path needs `/link-status`.

**⚠️ CRITICAL**: Test tasks below MUST be written and MUST fail before their implementation task.

### Server — data layer

- [X] T008 [P] Write failing xUnit tests for `ConnectAttempt` persistence in `tests/FoodManager.Api.Tests/SqliteConnectAttemptRepositoryTests.cs`: atomic single-consumption under a concurrent race (only one caller wins), 15-minute expiry, binding a `UserAccountId`, and refusal to bind an expired attempt (data-model.md §ConnectAttempt)
- [X] T009 [P] Write failing xUnit tests for `AppSessionToken` persistence in `tests/FoodManager.Api.Tests/SqliteAppSessionTokenRepositoryTests.cs`: SHA-256 hash lookup, revoke-this-device-only, no expiry semantics, revoked tokens never authenticate
- [X] T010 [P] Create the `ConnectAttempt` model in `src/FoodManager.Shared/Models/ConnectAttempt.cs` (sqlite-net-pcl attributes, mirroring `AuthorizationCode.cs`)
- [X] T011 [P] Create the `AppSessionToken` model in `src/FoodManager.Shared/Models/AppSessionToken.cs` (mirroring `AlexaOAuthToken.cs`)
- [X] T012 Implement `src/FoodManager.Api/Services/IConnectAttemptRepository.cs` + `SqliteConnectAttemptRepository.cs` using the same atomic conditional-`UPDATE` redemption as `SqliteAuthorizationCodeRepository` (makes T008 pass)
- [X] T013 Implement `src/FoodManager.Api/Services/IAppSessionTokenRepository.cs` + `SqliteAppSessionTokenRepository.cs` with hashed issue/lookup/revoke (makes T009 pass)
- [X] T014 Register both repositories in `src/FoodManager.Api/Program.cs`

### Server — `/link-status` and OAuth binding

- [X] T015 [P] Write failing xUnit tests for redirect-exchange mode in `tests/FoodManager.Api.Tests/LinkStatusControllerTests.cs`: `nonce`+`code`+`code_verifier` → `200 linked` with a session token, email, and `voiceListSet` (contracts/link-status-api.md)
- [X] T016 [P] Write failing xUnit tests for resume-poll mode in `tests/FoodManager.Api.Tests/LinkStatusControllerTests.cs`: unbound attempt → `200 pending`; after `POST /oauth/token` binds it → `200 linked` **without** the app ever presenting a `code`
- [X] T017 [P] Write failing xUnit tests for by-identity mode in `tests/FoodManager.Api.Tests/LinkStatusControllerTests.cs`: valid `googleIdToken` with an existing Alexa link → `linked` + session token; no link → `not_linked`; invalid token → `401`
- [X] T018 [P] Write failing xUnit tests for the failure matrix in `tests/FoodManager.Api.Tests/LinkStatusControllerTests.cs`: unknown nonce `404`, expired nonce `410` (and never produces a connection afterwards), PKCE mismatch `400 invalid_grant`, and a second call with a consumed nonce returning idempotently **without** minting a second token
- [X] T019 [P] Write failing xUnit tests for designation rules in `tests/FoodManager.Api.Tests/LinkStatusControllerTests.cs`: owned originating list → designated + `voiceListSet: "auto"`; non-owned list → linked, **not** designated, `designationSkipped: "not_owner"`; no originating list → `voiceListSet: "prompt"` (FR-008/009/010); and a local-only originating list is **promoted to server-authoritative** as part of designation, exactly as spec 007's existing designate path does (FR-026)
- [X] T020 Implement `src/FoodManager.Api/Controllers/LinkStatusController.cs` with all three modes, the failure matrix, session-token minting and designation rules (makes T015–T019 pass)
- [X] T021 Implement the `GET /alexa/linked` App Link landing page in `src/FoodManager.Api/Controllers/LinkStatusController.cs` — minimal HTML, never 404s, and the `code` query string is excluded from request logging (contracts/link-status-api.md)
- [X] T022 Write failing xUnit tests in `tests/FoodManager.Api.Tests/OAuthControllerTests.cs` for nonce pass-through across the Amazon→Google→Amazon hop and `ConnectAttempt.UserAccountId` binding at `POST /oauth/token`, including refusal to bind an expired attempt
- [X] T023 Extend `src/FoodManager.Api/Controllers/OAuthController.cs` to carry the app nonce through `PendingAuthorizations`, record it on the minted `AuthorizationCode`, and atomically bind the `ConnectAttempt` on token redemption (makes T022 pass — this is what makes the resume-poll work without the redirect)

### Server — session-token auth

- [X] T024 [P] Write failing xUnit tests in `tests/FoodManager.Api.Tests/UserAccountsControllerTests.cs` for the auth precedence (bearer first, then `googleIdToken`), `401` on neither/invalid, `LastSeenAt` touch, and **backwards compatibility**: every existing spec-007 request shape still works verbatim
- [X] T025 [P] Write failing xUnit tests in `tests/FoodManager.Api.Tests/UserAccountsControllerTests.cs` for the extended `GET /users/me` payload gaining `designatedListId` and `signedIn` (contracts/session-token-auth.md)
- [X] T026 Extend `src/FoodManager.Api/Controllers/UserAccountsController.cs` with bearer-token auth precedence and the extended status payload (makes T024, T025 pass)

### Client — plumbing

- [X] T027 [P] Write failing tests in `src/FoodManager.Flutter/test/services/session_token_store_test.dart` for storing/reading/clearing the session token and the in-flight PKCE verifier against an injected fake, asserting the store is never `JsonStore`
- [X] T028 Implement `src/FoodManager.Flutter/lib/services/session_token_store.dart` wrapping `flutter_secure_storage` behind an injectable seam (makes T027 pass)
- [X] T029 [P] Write failing tests in `src/FoodManager.Flutter/test/services/household_repository_test.dart` for the extended `VoiceLinkStatus` (`signedIn`, `designatedListId`, `lastFetchedAt`, `isStale`), bearer-header auth, a `linkStatus(nonce, code)` call, and a `401` wiping the stored token
- [X] T030 Extend `src/FoodManager.Flutter/lib/services/household_repository.dart` — `VoiceLinkStatus` fields, bearer auth, `linkStatus()`. **Extend in place; do not fork `fetchVoiceLinkStatus`** (research.md §7; makes T029 pass)
- [X] T031 [P] Write failing tests in `src/FoodManager.Flutter/test/services/analytics_service_test.dart`: consent gate short-circuits so no event is constructed while off, all 15 event names are exactly the `snake_case` strings in contracts/analytics-events.md, every parameter value comes from its closed enum, and **no event ever carries an email, name, list name, or user id**
- [X] T032 Implement `src/FoodManager.Flutter/lib/services/analytics_service.dart` with an injectable `AnalyticsSink` seam (same shape as `GoogleAuthClient`) and the consent gate; `setUserId` is never called (makes T031 pass)
- [X] T033 [P] Write failing tests in `src/FoodManager.Flutter/test/services/settings_service_test.dart` for `analyticsEnabled` (default **true**) and `analyticsDisclosureSeen` (default false)
- [X] T034 Add `analyticsEnabled` / `analyticsDisclosureSeen` to `src/FoodManager.Flutter/lib/services/settings_service.dart` (makes T033 pass)
- [X] T035 Initialise Firebase (`Firebase.initializeApp`) and register `FirebaseAnalyticsObserver` on the navigator for automatic `screen_view` in `src/FoodManager.Flutter/lib/main.dart` (FR-036)
- [X] T036 Wire `SessionTokenStore`, `AnalyticsService`, `AlexaLinkService` and `AlexaConnectionService` into `src/FoodManager.Flutter/lib/services/app_services.dart` as test-overridable constructor parameters, matching the existing `googleSignInService`/`embedder` override pattern

**Checkpoint**: Server can correlate an attempt and mint a session; client can store one, read a
unified status, and record a gated event. User story work can begin.

---

## Phase 3: User Story 1 — Connect a list to Alexa from that list (Priority: P1) 🎯 MVP

**Goal**: From a list's menu, tap "Connect to Alexa", complete Amazon's combined flow, and return
signed in with that list designated — with no separate in-app sign-in, and surviving an
interrupted return.

**Independent Test**: On a device with the Alexa app and a test Amazon account, tap "Connect to
Alexa" from a list's menu, complete the Amazon flow, and confirm (a) the list is the Alexa voice
list, (b) the app shows "connected as \<email\>", (c) no in-app sign-in screen appeared. Then repeat
killing the Alexa app before the redirect and confirm the app connects within 30 s of reopening.

### Tests for User Story 1 ⚠️ WRITE FIRST, MUST FAIL

- [X] T037 [P] [US1] Write failing tests in `src/FoodManager.Flutter/test/services/alexa_link_service_test.dart` for authorize-URL construction: exact base URL and parameter set, 256-bit base64url nonce, `code_challenge == S256(code_verifier)` with `code_challenge_method=S256`, `skill_stage` from config, and `login_hint` **omitted when anonymous / present when signed in** (contracts/app-to-app-linking.md, FR-015)
- [X] T038 [P] [US1] Write failing tests in `src/FoodManager.Flutter/test/services/alexa_link_service_test.dart` for launch behaviour against a fake launcher: `canLaunchUrl == false` and a launch exception each signal "primary path unavailable" rather than throwing to the UI (FR-017 — never dead-end)
- [X] T039 [P] [US1] Write failing tests in `src/FoodManager.Flutter/test/services/alexa_connection_service_test.dart` for the single source of truth: one `ValueNotifier`, multiple listeners always observe the identical `VoiceLinkStatus`, and a refresh notifies all of them once (SC-002)
- [X] T040 [P] [US1] Write failing tests in `src/FoodManager.Flutter/test/services/alexa_connection_service_test.dart` for the resume-poll: polls on `AppLifecycleState.resumed` while an attempt is pending, resolves a completed link, stops after the **1-hour** window and emits abandonment, and never polls when no attempt is pending (FR-013, SC-003)
- [X] T041 [P] [US1] Write failing tests in `src/FoodManager.Flutter/test/services/alexa_connection_service_test.dart` for the redirect path: an incoming App Link with `code`+`state` exchanges via `linkStatus()` and updates the notifier
- [X] T042 [P] [US1] Write failing widget tests in `src/FoodManager.Flutter/test/pages/alexa_connect_flow_test.dart` for the four flow states — intro, in-progress, success, and "didn't finish" with retry/help — asserting the didn't-finish state leaves **nothing** connected or designated (FR-014)
- [ ] T043 [P] [US1] Write failing widget tests in `src/FoodManager.Flutter/test/pages/list_actions_sheet_test.dart` asserting a not-connected list menu shows a "Connect to Alexa" entry that starts the flow carrying that list's id
- [X] T044 [P] [US1] Write failing tests in `src/FoodManager.Flutter/test/services/alexa_connection_service_test.dart` for designation on success: owned originating list is auto-designated with no further prompt; a **non-owned** list links but is not designated and surfaces the "list was not set" explanation (FR-008/FR-010, US1 scenario 5)

### Implementation for User Story 1

- [X] T045 [US1] Implement `src/FoodManager.Flutter/lib/services/alexa_link_service.dart` — nonce + PKCE generation, authorize-URL construction, `login_hint` pass-through, and an injectable `UrlLauncher` seam (makes T037, T038 pass)
- [X] T046 [US1] Implement `src/FoodManager.Flutter/lib/services/alexa_connection_service.dart` — the single `ValueNotifier<VoiceLinkStatus?>`, refresh, pending-attempt persistence via `SessionTokenStore`, foreground resume-poll with the 1-hour window, and designation-on-success (makes T039, T040, T041, T044 pass)
- [X] T047 [US1] Handle the incoming App Link (`https://{api-domain}/alexa/linked?code=…&state=…`) and app-lifecycle resume hook in `src/FoodManager.Flutter/lib/main.dart`, dispatching both to `AlexaConnectionService` — page code holds no linking logic (Principle II)
- [X] T048 [US1] Implement the connect-flow pages in `src/FoodManager.Flutter/lib/pages/alexa_connect_flow.dart` — intro, in-progress, success, didn't-finish with retry/help (makes T042 pass)
- [ ] T049 [US1] Add the "Connect to Alexa" entry point to `src/FoodManager.Flutter/lib/pages/list_actions_sheet.dart` and wire it from `src/FoodManager.Flutter/lib/pages/lists_home_page.dart` and `shopping_list_page.dart`, carrying the originating list id (makes T043 pass)
- [X] T050 [US1] Emit the connect-journey events for this path from `AlexaConnectionService`/`AlexaLinkService`: `alexa_connect_started{entry_point}`, `alexa_connect_intro_continued`, `alexa_a2a_launched`, `alexa_a2a_returned{result}`, `alexa_link_confirmed{via}`, `alexa_voice_list_set{mode}`, `alexa_connect_completed{entry_point,used_fallback}`, `alexa_connect_failed{stage,reason}`, `alexa_connect_abandoned{last_stage}` — via `AnalyticsService` only, never `FirebaseAnalytics` directly
- [ ] T051 [US1] Run `dotnet test FoodManager.slnx` and `flutter test`, then validate US1 end-to-end on a real device per quickstart.md §7 steps 1–3 (including the killed-Alexa-app resume case)

**Checkpoint**: 🎯 **MVP.** A user can connect a list to Alexa from that list, is signed in as a
byproduct, and recovers from an interrupted return. Independently shippable.

---

## Phase 4: User Story 2 — Connect and manage Alexa from Settings (Priority: P2)

**Goal**: Settings is the home for connecting, seeing status, changing the voice list, and
disconnecting — with the sign-out rules enforced.

**Independent Test**: Open Settings → Alexa with no connection and connect; reopen and confirm the
connected email, the designated list with a Change control, and Disconnect; confirm a separate
ACCOUNT section shows sign-in state.

### Tests for User Story 2 ⚠️ WRITE FIRST, MUST FAIL

- [ ] T052 [P] [US2] Write failing widget tests in `src/FoodManager.Flutter/test/pages/settings_page_test.dart` for the connected Alexa section: "Connected · \<email\>", the designated list name with a Change control, and a Disconnect control (FR-027)
- [ ] T053 [P] [US2] Write failing widget tests in `src/FoodManager.Flutter/test/pages/settings_page_test.dart` for connecting from Settings: the same flow as US1 runs with **no originating list**, and on success the user is prompted to choose a voice list (FR-009)
- [ ] T054 [P] [US2] Write failing widget tests in `src/FoodManager.Flutter/test/pages/settings_page_test.dart` for Change: picking a different owned list re-points the designation **with no re-linking** and Settings reflects it (FR-025)
- [ ] T055 [P] [US2] Write failing widget tests in `src/FoodManager.Flutter/test/pages/settings_page_test.dart` for Disconnect: confirmation is required, then the link is invalidated, the designation cleared, and **the user remains signed in** (FR-029, SC-006)
- [ ] T056 [P] [US2] Write failing widget tests in `src/FoodManager.Flutter/test/pages/settings_page_test.dart` for the sign-out block: a bare "Sign out" while connected is refused and offers "Disconnect Alexa & sign out" instead (FR-030)
- [ ] T057 [P] [US2] Write failing xUnit tests in `tests/FoodManager.Api.Tests/UserAccountsControllerTests.cs` for `POST /users/me/sign-out`: `409 alexa_connected` while linked without the flag; with `?disconnectAlexa=true` it revokes the link, clears the designation and revokes **only this device's** session token; the `UserAccount` and preferences are retained (FR-031, contracts/session-token-auth.md)

### Implementation for User Story 2

- [ ] T058 [US2] Implement `POST /users/me/sign-out` with the `alexa_connected` guard and the combined-disconnect flag in `src/FoodManager.Api/Controllers/UserAccountsController.cs` (makes T057 pass)
- [ ] T059 [US2] Add the sign-out / combined-disconnect calls to `src/FoodManager.Flutter/lib/services/household_repository.dart` and the local token wipe to `session_token_store.dart`
- [ ] T060 [US2] Rework the Alexa section of `src/FoodManager.Flutter/lib/pages/settings_page.dart` to bind to `AlexaConnectionService` — connected email, voice list + Change, Disconnect (makes T052, T054, T055 pass)
- [ ] T061 [US2] Add the separate ACCOUNT section (signed-in state + Sign out) with the blocked-bare-sign-out behaviour to `src/FoodManager.Flutter/lib/pages/settings_page.dart` (makes T056 pass)
- [ ] T062 [US2] Add the Settings connect entry point and the post-connect "choose a voice list" prompt in `src/FoodManager.Flutter/lib/pages/settings_page.dart` (makes T053 pass)
- [ ] T063 [US2] Update `src/FoodManager.Flutter/lib/design/settings/voice_assistant_detail.dart` (and its Widgetbook use-case) so its status/toggle state is driven by `VoiceLinkStatus` rather than a caller-invented boolean
- [ ] T064 [US2] Emit `alexa_disconnected{from}` and `alexa_voice_list_changed{from}` with `from: settings`

**Checkpoint**: Settings fully manages the integration; disconnect and sign-out semantics hold.

---

## Phase 5: User Story 3 — See connection status accurately from any list (Priority: P2)

**Goal**: Every list menu renders the truthful, identical connection state, with a one-tap
re-point, and degrades gracefully offline.

**Independent Test**: With list A designated, open list B's menu → "Alexa is using \"A\"" +
"Use this list instead"; tap it → re-points to B with no re-link and every view updates.

### Tests for User Story 3 ⚠️ WRITE FIRST, MUST FAIL

- [ ] T065 [P] [US3] Write failing tests in `src/FoodManager.Flutter/test/services/alexa_connection_service_test.dart` for the pure `drawerAlexaState(status, listId, isOwner)` function covering **all four** states — `notConnected`, `thisList`, `otherList`, `noListChosen` — asserting exhaustiveness with no fifth/unknown branch (FR-024, data-model.md)
- [ ] T066 [P] [US3] Write failing widget tests in `src/FoodManager.Flutter/test/pages/list_actions_sheet_test.dart` rendering each of the four states with its exact copy and action ("using this list" + stop; "Alexa is using \"B\"" + use this list instead; "no list chosen yet" + use this list; "Connect to Alexa")
- [ ] T067 [P] [US3] Write failing tests asserting "Use this list instead" re-points the designation **without re-linking** and that `lists_home_page`, `shopping_list_page` and `settings_page` all reflect it from the same notifier with no stale value (FR-023/FR-025, SC-002) in `src/FoodManager.Flutter/test/pages/lists_home_page_test.dart`
- [ ] T068 [P] [US3] Write failing tests in `src/FoodManager.Flutter/test/services/alexa_connection_service_test.dart` for the offline posture: a failed refresh keeps the last-known status, sets `isStale`, and **never** flips to "not connected" (FR-028, spec 009 posture)
- [ ] T069 [P] [US3] Write failing widget tests in `src/FoodManager.Flutter/test/pages/list_actions_sheet_test.dart` asserting that while `isStale` the menu shows an unobtrusive "couldn't refresh" affordance and keeps rename/share/delete enabled
- [ ] T070 [P] [US3] Write a failing test for the deleted-voice-list edge case (designated list deleted while connected → every view shows "no list chosen yet", no error) in `src/FoodManager.Flutter/test/services/alexa_connection_service_test.dart`

### Implementation for User Story 3

- [ ] T071 [US3] Implement the pure `drawerAlexaState` function in `src/FoodManager.Flutter/lib/services/alexa_connection_service.dart` (makes T065 pass)
- [ ] T072 [US3] Render the four-state matrix and its actions in `src/FoodManager.Flutter/lib/pages/list_actions_sheet.dart` (makes T066 pass)
- [ ] T073 [US3] Remove the independent `fetchVoiceLinkStatus` calls from `src/FoodManager.Flutter/lib/pages/lists_home_page.dart`, `shopping_list_page.dart` and `settings_page.dart` and bind all three to the single `AlexaConnectionService` notifier (makes T067 pass — this is the structural fix for SC-002)
- [ ] T074 [US3] Implement the stale/offline handling in `alexa_connection_service.dart` and the "couldn't refresh" affordance in `list_actions_sheet.dart` (makes T068, T069, T070 pass)
- [ ] T075 [US3] Emit `alexa_voice_list_changed{from: list_drawer}` and `alexa_disconnected{from: list_drawer}`, asserting a list-menu disconnect and a Settings disconnect have identical effects (FR-032)

**Checkpoint**: One source of truth, visibly. Zero contradictions across views.

---

## Phase 6: User Story 4 — Recover when App-to-App linking is unavailable (Priority: P3)

**Goal**: A device that cannot complete the primary flow is guided to the same outcome, then to
troubleshooting — never a dead end.

**Independent Test**: On a device without the Alexa app, tap "Connect to Alexa" → the fallback
wizard starts, has the user sign in first, directs them to the skill store, then confirms via the
server. Force a still-failed state → troubleshooting screen appears.

### Tests for User Story 4 ⚠️ WRITE FIRST, MUST FAIL

- [ ] T076 [P] [US4] Write failing tests in `src/FoodManager.Flutter/test/pages/alexa_fallback_wizard_test.dart` asserting the wizard is entered **only** after a failed/unavailable primary attempt and is never reachable on the normal path (FR-018, US4 scenario 5)
- [ ] T077 [P] [US4] Write failing tests in `src/FoodManager.Flutter/test/pages/alexa_fallback_wizard_test.dart` asserting the step order is **sign in with Google first**, then the skill-store deep link (FR-019, research.md §6)
- [ ] T078 [P] [US4] Write failing tests asserting "I've enabled it" polls `/link-status` **by identity** and, when the link is present, applies the same designation rules as the primary flow (FR-020) in `src/FoodManager.Flutter/test/pages/alexa_fallback_wizard_test.dart`
- [ ] T079 [P] [US4] Write failing widget tests in `src/FoodManager.Flutter/test/pages/alexa_troubleshooting_test.dart` asserting the troubleshooting screen covers the exact skill name, same-Amazon-account-as-your-Echo, supported region and contact support (FR-021), and is reachable from Settings whether connected or not (FR-022)

### Implementation for User Story 4

- [ ] T080 [US4] Implement `src/FoodManager.Flutter/lib/pages/alexa_fallback_wizard_page.dart` — sign-in-first wizard with the skill-store deep link `https://skills-store.amazon.co.uk/deeplink/dp/{ASIN}` (makes T076, T077 pass)
- [ ] T081 [US4] Add the by-identity poll to `src/FoodManager.Flutter/lib/services/alexa_connection_service.dart` and route the wizard's confirmation through it (makes T078 pass)
- [ ] T082 [US4] Implement `src/FoodManager.Flutter/lib/pages/alexa_troubleshooting_page.dart` and add its Settings → Help entry point in `settings_page.dart` (makes T079 pass)
- [ ] T083 [US4] Emit `alexa_fallback_shown{reason}` and `alexa_fallback_signin_done`, and set `used_fallback: true` on the resulting `alexa_connect_completed`

**Checkpoint**: No device dead-ends (SC-004).

---

## Phase 7: User Story 5 — Reconcile a mismatched identity (Priority: P3)

**Goal**: Linking as a different Google account than the app is signed in as produces an explicit
choice, never a silent switch or a silent mismatch.

**Independent Test**: Sign in as A, link deliberately as B → a reconciliation card names both and
offers "use B on this device" / "re-link as A"; both leave a consistent state.

### Tests for User Story 5 ⚠️ WRITE FIRST, MUST FAIL

- [ ] T084 [P] [US5] Write failing tests in `src/FoodManager.Flutter/test/services/alexa_connection_service_test.dart` asserting a completing identity ≠ current identity raises the reconciliation state and **never** silently adopts or silently keeps it (FR-033/FR-034, SC-005)
- [ ] T085 [P] [US5] Write failing tests asserting the matching-identity case shows **no** reconciliation (FR-035) in `src/FoodManager.Flutter/test/services/alexa_connection_service_test.dart`
- [ ] T086 [P] [US5] Write failing widget tests in `src/FoodManager.Flutter/test/pages/alexa_reconciliation_card_test.dart` for both branches: "use B on this device" adopts B's session and leaves the connection consistent; "re-link as A" discards B's token and restarts the flow with `login_hint=A`, retaining no B link for this device
- [ ] T087 [P] [US5] Write failing xUnit tests in `tests/FoodManager.Api.Tests/LinkStatusControllerTests.cs` asserting `identityChanged`/`previousGoogleSubject` are reported when the completing subject differs from `ConnectAttempt.InitiatingGoogleSubject`

### Implementation for User Story 5

- [ ] T088 [US5] Report `identityChanged`/`previousGoogleSubject` from `src/FoodManager.Api/Controllers/LinkStatusController.cs` (makes T087 pass)
- [ ] T089 [US5] Add the client-side identity comparison and reconciliation state to `src/FoodManager.Flutter/lib/services/alexa_connection_service.dart` — compared locally as well as server-reported, so a server bug cannot skip it (makes T084, T085 pass)
- [ ] T090 [US5] Implement `src/FoodManager.Flutter/lib/pages/alexa_reconciliation_card.dart` with both branches (makes T086 pass)
- [ ] T091 [US5] Emit `alexa_reconciliation_shown` and `alexa_reconciliation_resolved{choice}`

**Checkpoint**: The "one account, never silently wrong" promise holds.

---

## Phase 8: User Story 6 — Understand and control usage analytics (Priority: P3)

**Goal**: Transparency and control ship alongside the analytics they describe.

**⚠️ Release constraint**: FR-038 requires the disclosure and toggle to ship **in the same release
as any analytics collection**. This phase is P3 by user-journey priority but must not be deferred
past a release that includes Phase 2's `AnalyticsService`.

**Independent Test**: Fresh install shows a one-line disclosure with a single acknowledgement;
Settings has a "Share anonymous usage data" toggle defaulting on; turning it off stops collection;
no event contains an email or other personal identifier.

### Tests for User Story 6 ⚠️ WRITE FIRST, MUST FAIL

- [ ] T092 [P] [US6] Write failing widget tests in `src/FoodManager.Flutter/test/pages/analytics_disclosure_test.dart` asserting the first-run notice appears once, is dismissed by a single "Got it" (**not** a blocking accept/reject), points to the Settings toggle, and never reappears once acknowledged (FR-038)
- [ ] T093 [P] [US6] Write failing widget tests in `src/FoodManager.Flutter/test/pages/settings_page_test.dart` for the Privacy section: a "Share anonymous usage data" toggle **on by default**, and turning it off calls `setAnalyticsCollectionEnabled(false)` and persists via `SettingsService` (FR-039, SC-009)
- [ ] T094 [P] [US6] Write a failing test asserting turning analytics off **mid-connect-journey** stops further events while leaving the connect flow itself unaffected (spec Edge Cases) in `src/FoodManager.Flutter/test/services/analytics_service_test.dart`
- [ ] T095 [P] [US6] Write a failing schema-audit test in `src/FoodManager.Flutter/test/services/analytics_service_test.dart` enumerating all 15 events and asserting every emitted parameter is a member of its closed enum and no free-text value is ever accepted (SC-007)

### Implementation for User Story 6

- [ ] T096 [US6] Implement the first-run disclosure in `src/FoodManager.Flutter/lib/pages/analytics_disclosure.dart` and show it from `src/FoodManager.Flutter/lib/main.dart` gated on `analyticsDisclosureSeen` (makes T092 pass)
- [ ] T097 [US6] Add the Privacy section with the toggle to `src/FoodManager.Flutter/lib/pages/settings_page.dart`, wired to `SettingsService` and `setAnalyticsCollectionEnabled` (makes T093 pass)
- [ ] T098 [US6] Enforce the closed-enum parameter contract in `src/FoodManager.Flutter/lib/services/analytics_service.dart` (makes T094, T095 pass)
- [ ] T099 [US6] Verify in GA4 DebugView per quickstart.md §1 that events flow, contain no PII, and stop when the toggle is off; capture the sample that evidences SC-007

**Checkpoint**: Analytics are transparent, controllable and demonstrably PII-free.

---

## Phase 9: Polish & Cross-Cutting Concerns

- [ ] T100 Verify the constitution **v2.1.0** amendment (T000) is committed, its Principle IV wording matches the narrowed scope actually implemented, and the Sync Impact / amendment note and Version/Last-Amended metadata are correct
- [ ] T101 [P] Create `deploy/store-listing/data_safety_export.csv` declaring analytics collection (app interactions, diagnostics), no advertising id, no PII, and data-not-linked-to-identity (FR-042)
- [ ] T102 [P] Update `deploy/store-listing/descriptions.md` with the analytics disclosure line (FR-042)
- [ ] T103 [P] Update `CLAUDE.md` — the new services, the `/link-status` endpoint, the two new tables, and the four new dependencies
- [ ] T104 Security review pass on the nonce consumption atomicity, PKCE/redirect-URI binding, and session-token invalidation paths (plan.md flags this as non-routine)
- [ ] T105 Run the full gate: `dotnet test FoodManager.slnx` and `flutter test`, then the quickstart.md §7 manual checklist end-to-end on a real device
- [ ] T106 [P] Confirm no regression in spec 007's voice behaviour — `AlexaController` and its tests are untouched (FR-043)

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: no dependencies
- **Foundational (Phase 2)**: depends on Setup — **blocks every user story**
- **US1 (Phase 3)**: depends on Foundational only → the MVP
- **US2 (Phase 4)**, **US3 (Phase 5)**: depend on Foundational; both are far easier after US1 exists (they reuse its connect flow and notifier) and are sequenced after it
- **US4 (Phase 6)**, **US5 (Phase 7)**: depend on US1's connect flow (they are branches off it)
- **US6 (Phase 8)**: depends only on Foundational's `AnalyticsService` — genuinely independent of every Alexa story, but release-coupled to any phase that ships analytics
- **Polish (Phase 9)**: after the desired stories

### Within Each Story

Tests first and failing → services (`lib/services`) → pages (bind only) → analytics emission →
validation. Never a page before its service; never an implementation before its red test.

### Parallel Opportunities

- T001, T002, T004, T005, T007 (Setup, different files)
- T008–T011 (server tests + models), then T012/T013 in parallel
- T015–T019 (all `LinkStatusControllerTests` cases — same file, so parallel authoring but a single
  merge point; treat as one unit if that is awkward)
- T027, T029, T031, T033 (independent client service tests)
- All four `[P]` test blocks at the head of each user-story phase
- **US6 (Phase 8) can be built entirely in parallel with US1–US5** by a second developer — it
  shares only `SettingsService` and `AnalyticsService`

---

## Parallel Example: User Story 1

```bash
# All US1 tests together (they must all fail first):
Task: "Authorize-URL + PKCE tests in test/services/alexa_link_service_test.dart"
Task: "Launch-unavailable tests in test/services/alexa_link_service_test.dart"
Task: "Single-notifier tests in test/services/alexa_connection_service_test.dart"
Task: "Resume-poll window tests in test/services/alexa_connection_service_test.dart"
Task: "Connect-flow state widget tests in test/pages/alexa_connect_flow_test.dart"
Task: "List-menu entry-point tests in test/pages/list_actions_sheet_test.dart"
```

---

## Implementation Strategy

### MVP First (User Story 1 only)

1. Phase 1 Setup (T001–T007)
2. Phase 2 Foundational (T008–T036) — **critical, blocks everything**
3. Phase 3 US1 (T037–T051)
4. **STOP and VALIDATE**: connect from a list, on a real device, including the interrupted-return case
5. Shippable: the core journey the feature exists to fix

**MVP task range: T001–T051.**

### Incremental Delivery

1. MVP (US1) → validate → demo
2. + US2 (Settings management) and US3 (single source of truth everywhere) → the feature feels complete
3. + US4 (fallback) and US5 (reconciliation) → the safety nets
4. + US6 (analytics consent) → must accompany any release carrying analytics
5. Polish: constitution v2.1.0, store artifacts, security review

### Notes

- Verify every test fails before implementing it — a test that passes on arrival is testing nothing.
- `AlexaController` and spec 007's voice behaviour are **out of scope** and must not change (FR-043).
- No migration code anywhere (FR-045) — there are no active users.
- Analytics must never block, delay, or fail a connect attempt.
