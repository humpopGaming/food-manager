---

description: "Task list for Guided Alexa Connection Help"
---

# Tasks: Guided Alexa Connection Help

**Input**: Design documents from `/specs/031-guided-alexa-connection-help/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/help-page-ui.md, quickstart.md

**Tests**: Required. The constitution makes test-first non-negotiable, so every story writes failing tests before implementation.

**Organization**: grouped by user story. All paths are relative to `src/FoodManager.Flutter/` unless they start with `docs/`, `specs/` or `RELEASE-CHECKLIST.md` (repo root).

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (different files, no dependency on an unfinished task)
- **[Story]**: US1–US4 from spec.md

---

## Phase 1: Setup

- [X] T001 Run `flutter test test/pages/alexa_troubleshooting_page_test.dart test/pages/alexa_connect_flow_test.dart test/services/alexa_connection_service_test.dart` in `src/FoodManager.Flutter` and record that they pass on the unmodified branch (baseline for the refactor in Phase 2)

---

## Phase 2: Foundational (blocks US1–US3)

- [X] T002 Extract the linked-success path from `confirmLink()` (store session token, `lastDesignationSkipped`, `linkConfirmed` analytics, `refresh()`, `_applyLocalListDesignation`, `voiceListSet` analytics, `needsVoiceListPrompt`, `_setState(succeeded)`, `connectCompleted` analytics) into a private `_completeLink(LinkStatusResult)` in `lib/services/alexa_connection_service.dart`; `confirmLink()` calls it. No behaviour change: the T001 tests must still pass.
- [X] T003 [P] Add an `AlexaDiagnosisKind` enum (`howItWorks`, `notLinked`, `relinkInAlexa`, `signInFailed`, `network`, `server`) and the immutable `AlexaDiagnosis` class (kind, headline, steps, primaryAction, secondaryAction, codeLetter) as empty-bodied declarations in `lib/services/alexa_diagnosis.dart`, so tests in US1 and US3 compile.

**Checkpoint**: refactor green; types compile.

---

## Phase 3: User Story 1 - See the one thing to do next (P1) 🎯 MVP

**Goal**: opening the help page after a failed check shows exactly one diagnosis card for the reason, with steps and one primary action.

**Independent Test**: for each `ConnectFailureReason` put the service in that failed state, open the page, and see one matching card and no expanded generic tips.

### Tests (write first, see them fail)

- [X] T004 [P] [US1] Unit tests for `AlexaDiagnosis.forReason(reason, methodNames, isOffline)` in `test/services/alexa_diagnosis_test.dart`: one case per reason (headline, step count 2–4 for Alexa cards and 0 for `network`/`server`); `isOffline` overrides to `network`; null reason gives `howItWorks`; method names ("Amazon or Google") appear in the sign-in step and the empty list falls back to "the method you use in Food Manager"; `network`/`server` copy has no Alexa or sign-in instruction; `notLinked` has the `addSignInMethod` secondary action and others do not.
- [X] T005 [US1] Rewrite `test/pages/alexa_troubleshooting_page_test.dart` for the card layout: exactly one card per failed reason (find by keys `diagnosis-card-<kind>`); offline (a `ValueNotifier<bool>` passed in) shows the network card; primary "Check again" runs `confirmLink` and is disabled while checking; `notLinked` shows "Add a sign-in method" and it opens the add flow (keep the existing add-flow and no-auth-service cases); relink card names the user's method; card is a live region; accessibility guideline checks (`meetsGuideline` tap target + labeled tap target) pass; standalone page (no service) shows the `howItWorks` card with no Check again button.

### Implementation

- [X] T006 [US1] Implement `AlexaDiagnosis.forReason` and all card copy from `specs/031-guided-alexa-connection-help/contracts/help-page-ui.md` in `lib/services/alexa_diagnosis.dart` (single file holds every Alexa-app step string; keep "Disable Skill, then Enable to Use" wording).
- [X] T007 [US1] Rework `lib/pages/alexa_troubleshooting_page.dart`: add an optional `ValueListenable<bool>? isOffline` constructor param; build the one card from `AlexaDiagnosis.forReason` (numbered steps, primary `Check again` button keeping key `troubleshooting-try-again`, secondary `Add a sign-in method` keeping key `troubleshooting-add-sign-in-method`); remove the three old hint builders; keep the success-pop listener; styling from DESIGN.md tokens (`FmColorScheme`, `FmRadius`, `FmShadow`).
- [X] T008 [US1] Pass `isOffline` from `widget.services.connectivityService.isOffline` where the page is pushed in `lib/pages/alexa_connect_flow.dart` (around line 102) and from `lib/pages/settings_page.dart` (line ~940, no service, `howItWorks` card). Run T004/T005 to green.

**Checkpoint**: US1 delivers the diagnosis cards on its own.

---

## Phase 4: User Story 2 - Connected is detected for me (P1)

**Goal**: after relinking in Alexa and returning, the help page detects the link, shows Connected and closes with no tap, quietly on slow or no connection.

**Independent Test**: with the page open on a failed check, make the next link check return linked, resume the app, and see the page pop to the Connected screen.

### Tests (write first)

- [X] T009 [P] [US2] Service tests in `test/services/alexa_connection_service_test.dart` for `recheckQuietly()` using the existing fake household repository: linked result runs the success path (token stored, `status` refreshed, flow `succeeded`, `connectCompleted` fired once); not-linked, `relinkInAlexa`-style revoked, 401 and server-error results leave `flow` unchanged and fire no analytics; connectivity exception is swallowed and not reported; other exception calls `onError` with `alexa.recheck`; no session token and no Google id token returns false without prompting sign-in; returns false and makes no second call while a check is in flight or the flow is `confirming`.
- [X] T010 [P] [US2] `test/services/link_recheck_session_test.dart` with a fake timer factory and fake check function: `start()` schedules ticks every 5 s; 24th tick is the last (then no more scheduled); `resume()` resets the count and checks immediately; `stop()` cancels and later ticks do nothing; no check runs while `isOffline` is true (and it resumes when it flips false); stops after the first `true` result; never two checks in flight.
- [X] T011 [US2] Add page tests to `test/pages/alexa_troubleshooting_page_test.dart`: session is started only when a service is present and flow is `failed`; a lifecycle `resumed` event triggers a check (`tester.binding.handleAppLifecycleStateChanged`); when the fake check turns the flow `succeeded` the page pops and "Connected" is announced; unsuccessful checks add no snackbar, dialog or progress indicator; disposing the page stops the session; standalone page never starts one.

### Implementation

- [X] T012 [US2] Add `Future<bool> recheckQuietly()` to `lib/services/alexa_connection_service.dart` per plan design note 2 (reuses `_household.linkStatusByAccount` / `linkStatus` with the stored originating list, `_completeLink` on linked, in-flight guard, `_isConnectivityError` ignored, other errors to `_onError` with `'alexa.recheck'`).
- [X] T013 [US2] Create `lib/services/link_recheck_session.dart`: `LinkRecheckSession({required Future<bool> Function() check, required ValueListenable<bool> isOffline, RetryTimerFactory? timer, Duration interval = const Duration(seconds: 5), int maxChecks = 24})` with `start()`, `resume()`, `stop()`, `dispose()`.
- [X] T014 [US2] In `lib/pages/alexa_troubleshooting_page.dart` mix in `WidgetsBindingObserver`: create the session in `initState` when `connectionService != null` and the flow is `failed`, call `resume()` on `AppLifecycleState.resumed`, `stop()`/`dispose()` and observer removal in `dispose`; announce "Connected" through `SemanticsService.announce` before the existing pop. Run T009–T011 to green.

**Checkpoint**: US1 + US2 together fix the reported pain; can ship without US3.

---

## Phase 5: User Story 3 - Still stuck? with a code (P2)

**Goal**: the old tips live in a collapsed "Still stuck?" section with a copy-able, PII-free diagnostics code.

**Independent Test**: expand "Still stuck?", see the old tips, tap Copy code, clipboard holds `FM-…` with no personal data.

### Tests (write first)

- [X] T015 [P] [US3] Unit tests for `DiagnosticsCode.build(letter, version, build, now)` in `test/services/alexa_diagnosis_test.dart`: exact format `FM-RL-0.1.023-9-2610191530`; UTC conversion; each reason maps to its letter; with a signed-in fake account the code contains none of its email, name, token, list or item names.
- [X] T016 [US3] Page tests in `test/pages/alexa_troubleshooting_page_test.dart`: "Still stuck?" is collapsed on first render and the old tip titles are not visible; expanding shows the tips (skill name, already-enabled, same sign-in, region, contact support); "Copy code" writes the code to the clipboard (mock `SystemChannels.platform` `Clipboard.setData`) and shows "Code copied"; a throwing clipboard shows the code text and "Couldn't copy"; section is reachable by screen reader (semantics) and 48 dp targets.

### Implementation

- [X] T017 [US3] Add `DiagnosticsCode.build` to `lib/services/alexa_diagnosis.dart`, and a small version/build loader using `PackageInfo.fromPlatform()` with a safe `unknown` fallback (follow `lib/services/feedback_service.dart`).
- [X] T018 [US3] Add the collapsed "Still stuck?" section to `lib/pages/alexa_troubleshooting_page.dart`: move the existing `_tips` list inside it, add the Copy code control and confirmation, and shorten the in-card duplication of the "already enabled" tip. Run T015/T016 to green.

---

## Phase 6: User Story 4 - Spike: link-account prompt (P3)

**Goal**: record what the already-existing link-account prompt does when Alexa still shows the skill as Linked. No code change.

**Independent Test**: the findings table in `research.md` §6 is filled in from a real device run.

- [ ] T019 [US4] Follow the protocol in `specs/031-guided-alexa-connection-help/research.md` §6 on the Pixel 8 Pro against the dev skill (dev only; never prod) and fill in the "Findings" entry: Alexa app version, date, spoken reply, whether a card/notification appears, what tapping it does, whether a repeat request then works.
- [ ] T020 [US4] Record the ship-or-not decision in `research.md` §6 and, if the prompt does not help, add one line to `docs/ALEXA-TROUBLESHOOTING.md` §4 "Known limits".

---

## Phase 6b: User Story 5 - Bring my Alexa list back on a new or reinstalled phone (P1)

**Goal**: when the account's voice list is not on this phone the app says so and offers "Bring it here" / "Use a list on this phone instead"; bringing it here restores the list with its items and categories and makes Alexa's next item visible.

**Independent Test**: on a phone with no list matching the account's voice list (fresh install), with Alexa linked and items on the server list, the notice shows; "Bring it here" shows the list and its items; a new spoken item then appears.

Paths: server `src/FoodManager.Api/`, server tests `tests/FoodManager.Api.Tests/`.

### Tests first

- [X] T028 [P] [US5] Add contract tests for `IHouseholdRepository.SetOwnerAsync` (changes only the owner and nothing else on the household; an unknown household is a no-op, like `UpdateNameAsync`; repeat is a no-op) in `tests/FoodManager.Api.Tests/HouseholdRepositoryContractTests.cs` (runs for the Sqlite and DynamoDB implementations).
- [X] T029 [P] [US5] Add API tests for `POST /users/me/voice-list/claim` in `tests/FoodManager.Api.Tests/UserAccountsControllerTests.cs`: 200 with the household's items and categories; device becomes a member and the owner; repeat call is identical and adds no second membership; 401 without credential; 400 without `deviceId`; 404 `no_voice_list` when none designated; 404 when the household is gone; another account's designated household is never reachable; designation and Alexa tokens are unchanged.
- [ ] T030 [P] [US5] Unit tests for `VoiceListGap.of(status, lists)` in `test/services/voice_list_gap_test.dart`: null when not linked, not signed in, no voice list, or a local list has that household id; non-null (with name) otherwise; a local-only list never matches.
- [ ] T031 [P] [US5] Tests for `HouseholdRepository.claimVoiceList` (request shape, bearer vs Google credential, 404/401 mapping, connectivity exception propagates) in `test/services/household_repository_claim_voice_list_test.dart`.
- [ ] T032 [P] [US5] Tests for `VoiceListRestoreService.bringHere()` in `test/services/voice_list_restore_service_test.dart`: creates exactly one local list bound to the household with the server's items; categories merged by name; marks it as the Alexa list via `refresh()`; second call returns the existing list and creates no duplicate; connectivity failure returns a "try again" result, is not reported, leaves lists unchanged; other errors are reported once as `alexa.restore_voice_list`.
- [ ] T033 [US5] Widget tests in `test/pages/voice_list_gap_notice_test.dart`: notice appears in Settings' Alexa card and on Lists Home when the gap exists and not otherwise; names the list; "Bring it here" shows progress then removes the notice and shows the list; failure shows the retry message and keeps the notice; "Use a list on this phone instead" opens the existing picker; the Connected screen shows the notice instead of an all-set state; accessibility guidelines pass.

### Implementation

- [X] T034 [US5] Add `Task SetOwnerAsync(Guid id, string ownerDeviceId)` (idempotent, like `UpdateNameAsync`) to `src/FoodManager.Api/Services/IHouseholdRepository.cs` and implement it in `SqliteHouseholdRepository.cs` and `DynamoDbHouseholdRepository.cs` (the only two implementations).
- [X] T035 [US5] Add `ClaimVoiceList` (`POST /users/me/voice-list/claim`) to `src/FoodManager.Api/Controllers/UserAccountsController.cs` per `contracts/voice-list-claim.md`, reusing `ResolveAccountAsync`, `EnsureAccountMembershipAsync` and the redeem response builder (extract the snapshot-building code from `HouseholdsController.RedeemInvite` into a shared helper rather than copying it). Run T028/T029 to green and `dotnet test FoodManager.slnx`.
- [ ] T036 [P] [US5] Add `VoiceListGap` (`lib/services/voice_list_gap.dart`).
- [ ] T037 [US5] Add `claimVoiceList()` to `lib/services/household_repository.dart`.
- [ ] T038 [US5] Extract the snapshot-adoption part of `InviteService.redeemInvite` into `adoptHouseholdSnapshot(RedeemResponse-shaped map)` in `lib/services/invite_service.dart` (existing invite tests must stay green), then add `lib/services/voice_list_restore_service.dart` and wire it into `AppServices` in `lib/services/app_services.dart`.
- [ ] T039 [US5] Add the shared notice widget and show it in `lib/pages/settings_page.dart` (Alexa card), `lib/pages/lists_home_page.dart`, and the Connected screen in `lib/pages/alexa_connect_flow.dart`; the "Use a list on this phone instead" action opens the existing voice-list picker. Style per DESIGN.md; offline from `connectivityService.isOffline`. Run T030–T033 to green.
- [ ] T040 [US5] Extend the device suite: new scenario 7 in `integration_test/multi_provider_sign_in_and_identity_test.dart` (account with a server-side voice list owned by another device id, fresh app: notice, Bring it here, items present, owner is this device). Needs the branch API run locally in Development.

**Checkpoint**: a phone with a missing voice list recovers it in two taps; no state shows Connected with an absent list and no explanation.

---

## Phase 7: Polish and cross-cutting

- [ ] T021 [P] Update the connect scenario (scenario 5) in `integration_test/multi_provider_sign_in_and_identity_test.dart` for the new card wording and add the auto-detect assertion (relink on the server side while the help page is open; expect the Connected screen with no tap).
- [X] T022 [P] Update `docs/ALEXA-TROUBLESHOOTING.md` §4: replace the `_relinkSteps`/hint-card rows with `alexa_diagnosis.dart` and `link_recheck_session.dart`, and note the cap/interval.
- [X] T023 [P] Add to `RELEASE-CHECKLIST.md`: "Re-verify every Alexa-app step in `lib/services/alexa_diagnosis.dart` against the live Alexa app on a real phone on release day" (spec SC-007).
- [X] T024 Search remaining references: `grep -rn "_relinkSteps\|troubleshooting-relink-hint\|troubleshooting-different-sign-in-hint\|troubleshooting-service-problem-hint" lib test integration_test` and fix or remove stale ones.
- [ ] T025 Run `flutter analyze`, `flutter test`, and `./deploy/test-all.ps1` (starts its own dependencies); then run the emulator suite from quickstart.md against the branch API in Development. If the emulator suite cannot be run, state so in the PR; do not call the work PR-ready.
- [ ] T026 By hand on the Pixel 8 Pro run quickstart.md "By hand" steps 1–4 (wording, auto-detect within ~10 s, airplane mode, copy code), and fix any wording that does not match the live Alexa app.
- [ ] T027 Add `specs/031-guided-alexa-connection-help` status entry to the vault `projects/food-manager.md` status log and a lesson note if the spike finds something reusable (generic wording only, no client data).

---

## Dependencies and order

- Phase 1 → Phase 2 → US1 → US2 → US3 → Polish. US4 is independent and can run any time after T007 (needs a dev build with the new page only for convenience, not for the spike itself).
- US2 needs T002 (shared success path) and the US1 page rewrite (T007) for the page wiring; the service half (T009, T012) and session half (T010, T013) can be done in parallel with US1's page work.
- US3 edits the same page file as US1 and US2, so T018 follows T014.

### Parallel examples

- After Phase 2: T004, T009, T010 and T015 (different test files) can be written together.
- T012 (service) and T013 (session) in parallel; T014 after both.
- Polish: T021, T022, T023 in parallel.

## Implementation strategy

- **MVP** = US1 + US2 (they address the actual complaint); stop and demo on the phone after US2.
- Then US3 for the support safety net; US4 whenever the phone is free.
- One PR for the branch; commit and push per task group (T002, US1, US2, US3, polish) per the repo workflow. This is a PR that changes the app, so it carries the 0.1.023 version bump already made on `main`.
