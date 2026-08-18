---

description: "Task list for Voice-Link Offline Fix"
---

# Tasks: Voice-Link Offline Fix

**Input**: Design documents from `/specs/009-voice-link-offline-fix/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, quickstart.md

**Tests**: Included and REQUIRED — Constitution Principle III (Test-First, NON-NEGOTIABLE) mandates tests written and failing before implementation.

**Organization**: Tasks are grouped by user story (US1/US2/US3 from spec.md) so each can be implemented and verified independently. No Setup or Foundational phase is needed: no new dependencies, no shared infrastructure, and each story touches a distinct set of files (US1: `shopping_list_page.dart`; US2: `lists_home_page.dart` + `list_actions_sheet.dart`; US3: test-only, no production change).

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: US1, US2, or US3
- Test double pattern: extend `HouseholdRepository` and override `fetchVoiceLinkStatus` (see `test/pages/shopping_list_page_alexa_option_designate_test.dart` for the established `_FakeHouseholdRepository` / `AppServices(householdRepositoryOverride: ...)` seam) — override it to `throw const SocketException('offline')` for failure-path tests, or to return a `VoiceLinkStatus` normally for success-path tests.

---

## Phase 1: User Story 1 - Open a shared/voice-linked list while offline (Priority: P1) 🎯 MVP

**Goal**: A shared/voice-linked list's local data renders immediately even offline; the voice-link status check becomes a non-blocking background operation with a small AppBar spinner, a failure icon on error, and a retry dialog.

**Independent Test**: With a `_FakeHouseholdRepository.fetchVoiceLinkStatus` that throws, open `ShoppingListPage` for a list with a `householdId` — verify items/categories render immediately, a spinner appears then is replaced by a failure icon, tapping it shows the dialog, and Retry re-attempts only the voice-link fetch.

### Tests for User Story 1 ⚠️ Write first, confirm FAIL before implementation

- [ ] T001 [P] [US1] Widget test in `src/FoodManager.Flutter/test/pages/shopping_list_page_voice_link_offline_load_test.dart`: with a `_FakeHouseholdRepository.fetchVoiceLinkStatus` override that throws, pump `ShoppingListPage` for a signed-in user on a list with `householdId` set. Assert (a) categories/items from `_shoppingListRepository`/`categoryRepository` render before/without waiting on the fetch resolving, (b) a `CircularProgressIndicator` appears in the AppBar actions momentarily, (c) after the fetch rejects, the spinner is replaced by a small status icon in the AppBar actions (not a full-screen error, not an indefinitely-stuck spinner). Covers FR-001, FR-002, FR-003, FR-005.
- [ ] T002 [P] [US1] Widget test in `src/FoodManager.Flutter/test/pages/shopping_list_page_voice_link_success_test.dart`: with a `_FakeHouseholdRepository.fetchVoiceLinkStatus` override that resolves normally, pump `ShoppingListPage` and assert the AppBar spinner disappears with no lingering success icon/confirmation once the fetch completes. Covers FR-004.
- [ ] T003 [P] [US1] Widget test in `src/FoodManager.Flutter/test/pages/shopping_list_page_voice_link_failure_dialog_test.dart`: with the throwing fake repository, pump `ShoppingListPage`, let the fetch fail, tap the failure status icon in the AppBar, and assert an `AlertDialog` appears containing plain-language connection-error text and both an "OK" and a "Retry" button. Covers FR-006, FR-007.
- [ ] T004 [P] [US1] Widget test in `src/FoodManager.Flutter/test/pages/shopping_list_page_voice_link_dialog_ok_test.dart`: from the failed state, open the dialog, tap "OK", and assert the dialog closes and the status icon is no longer present in the AppBar. Covers FR-007 (OK path).
- [ ] T005 [P] [US1] Widget test in `src/FoodManager.Flutter/test/pages/shopping_list_page_voice_link_dialog_dismiss_test.dart`: from the failed state, open the dialog, dismiss it via the Android back button (`tester.pageBack()` or equivalent) instead of tapping a button, and assert the same outcome as tapping "OK" (dialog closes, icon hidden). Covers Clarification 1 / FR-007 (non-button dismissal).
- [ ] T006 [P] [US1] Widget test in `src/FoodManager.Flutter/test/pages/shopping_list_page_voice_link_retry_test.dart`: from the failed state, open the dialog and tap "Retry". Assert (a) the dialog closes, (b) the AppBar spinner reappears, (c) `_shoppingListRepository.getAll()`/`categoryRepository.getAll()` are NOT called again (use a fake/spy repository call counter, or assert the already-rendered item list is untouched/unchanged during retry) — only the voice-link fetch is retried. Then, with the fake repository switched to succeed on the second call, assert the spinner disappears with no confirmation (reuses T002's success assertion). Covers FR-007 (Retry path), FR-008.

### Implementation for User Story 1

- [ ] T007 [US1] In `src/FoodManager.Flutter/lib/pages/shopping_list_page.dart`, add a private `enum _VoiceLinkFetchState { idle, loading, failed }` and a `_VoiceLinkFetchState _voiceLinkFetchState = _VoiceLinkFetchState.idle;` field on `_ShoppingListPageState`, alongside the existing `_isDesignatedVoiceList`/`_householdId` fields.
- [ ] T008 [US1] In `shopping_list_page.dart`, split `_load()` (currently lines ~158-189): keep the local-data section (categories/items/settings/deviceId) unchanged, call `setState` to clear `_isLoading` and render local data immediately without awaiting the voice-link fetch, then invoke a new `Future<void> _loadVoiceLinkStatus()` unawaited (fire-and-forget) that performs the existing `fetchVoiceLinkStatus` call wrapped in try/catch: sets `_voiceLinkFetchState = loading` before the call, `idle` + updates `_isDesignatedVoiceList` on success, `failed` on any thrown exception. Guard every `setState` with `if (!mounted) return;`. Only call `_loadVoiceLinkStatus()` when `isSignedIn && householdId != null` (existing gating condition), otherwise leave `_voiceLinkFetchState` at `idle`. Depends on T007.
- [ ] T009 [US1] In `shopping_list_page.dart`'s `build()` AppBar `actions` list (~line 495), before the existing `PopupMenuButton`, add a small conditional widget: a `SizedBox`-constrained `CircularProgressIndicator` when `_voiceLinkFetchState == loading`, a small muted `IconButton`/tappable `Icon` (e.g. `Icons.sync_problem` or similar, sized to match other AppBar icons, colored with a muted/neutral app color rather than an error color) when `_voiceLinkFetchState == failed` that calls a new `_showVoiceLinkFailureDialog()` method, and nothing when `idle`. Depends on T008.
- [ ] T010 [US1] In `shopping_list_page.dart`, add `Future<void> _showVoiceLinkFailureDialog()` using `showDialog<void>` with an `AlertDialog` styled like the delete-confirmation dialog in `list_actions_sheet.dart` (`AppColors.surfaceCard` background, `AppColors.textPrimary`/`AppColors.textMuted` text): plain-language "couldn't check your voice-link status due to a connection problem" message, an "OK" `TextButton` that just pops the dialog (setting `_voiceLinkFetchState = idle` via `setState` after pop so the icon hides), and a "Retry" `TextButton` that pops the dialog and calls `_loadVoiceLinkStatus()` again. Rely on `showDialog`'s default dismissible/back-button behavior (pop with no result) to naturally match the "OK" outcome for non-button dismissal. Depends on T009.

**Checkpoint**: User Story 1 fully functional and independently testable — run T001-T006 and confirm all pass.

---

## Phase 2: User Story 2 - Open a list's action menu while offline (Priority: P2)

**Goal**: The per-list ⋮ action menu opens promptly even if the voice-link status check fails, defaulting to "not designated" so unrelated actions stay usable; the voice-link menu row shows the same failure icon/dialog pattern inline.

**Independent Test**: With a `_FakeHouseholdRepository.fetchVoiceLinkStatus` that throws, tap ⋮ on a shared/voice-linked list from `ListsHomePage` — verify the sheet opens without hanging, the voice-link row shows a status icon instead of its normal label, tapping it shows the failure dialog instead of running designate/unlink, and Rename/Duplicate/Delete/Share still work.

### Tests for User Story 2 ⚠️ Write first, confirm FAIL before implementation

- [ ] T011 [P] [US2] Widget test in `src/FoodManager.Flutter/test/pages/lists_home_page_voice_link_action_menu_offline_test.dart`: with the throwing fake repository, sign in, tap ⋮ on a list with `householdId` set from `ListsHomePage`. Assert the action sheet opens (e.g. `find.text('Rename')` or similar existing sheet content appears) without an indefinite wait, and that it renders as if `isDesignatedVoiceList` were `false`. Covers FR-009.
- [ ] T012 [P] [US2] Widget test in `src/FoodManager.Flutter/test/pages/list_actions_sheet_voice_link_failure_icon_test.dart`: render `ListActionsSheet`/call `showListActionsSheet` directly (per existing `list_actions_sheet_test.dart` conventions) passing a new "voice-link fetch failed" state parameter. Assert the voice-link row shows a small trailing status icon, and that tapping the row (or icon) opens the same failure `AlertDialog` used in US1 instead of invoking the `designateVoiceList`/`unlinkVoiceList` callback (assert the callback is never called). Covers FR-010, Clarification 2.
- [ ] T013 [P] [US2] Widget test in `src/FoodManager.Flutter/test/pages/list_actions_sheet_offline_other_actions_test.dart`: with the sheet opened in the voice-link-failed state, tap Rename, Duplicate, Delete, and Share in turn (existing sheet callbacks) and assert each still invokes its respective callback normally. Covers Acceptance Scenario 3 of User Story 2.

### Implementation for User Story 2

- [ ] T014 [US2] In `src/FoodManager.Flutter/lib/pages/lists_home_page.dart`, in `_openActions()` (~line 98-129), wrap the existing `fetchVoiceLinkStatus` call (~line 108) in try/catch: on success, behave as today; on any exception, leave `isDesignatedVoiceList = false` (already the pre-initialized default) and set a new local `bool voiceLinkFetchFailed = true` flag, then proceed to call `showListActionsSheet(...)` regardless of outcome (remove any implicit blocking — the call already isn't blocking the sheet open itself once guarded, since the method already falls through to `showListActionsSheet` after the try/catch). Pass `voiceLinkFetchFailed` as a new parameter to `showListActionsSheet`.
- [ ] T015 [US2] In `src/FoodManager.Flutter/lib/pages/list_actions_sheet.dart`, add a `bool voiceLinkFetchFailed = false` parameter to `showListActionsSheet(...)` and its underlying widget/builder. On the `designateVoiceList`/`unlinkVoiceList` `PopupMenuItem`/list row, when `voiceLinkFetchFailed` is true: render a small trailing status icon (same visual treatment as T009's AppBar icon) instead of the row's normal state, and make tapping the row call a new `_showVoiceLinkFailureDialog(context)` function instead of `designateVoiceList?.call()`/`unlinkVoiceList?.call()`. Depends on T014.
- [ ] T016 [US2] In `list_actions_sheet.dart`, add the same failure dialog shown in T010 (`AlertDialog`, OK/Retry, `AppColors.surfaceCard` styling) as a local function; "Retry" should re-trigger the voice-link fetch for that list (invoking a callback passed down from `lists_home_page.dart`'s `_openActions()`, which itself re-runs the guarded fetch from T014 and re-opens/updates the sheet state). Depends on T015.

**Checkpoint**: User Stories 1 AND 2 both independently functional — run T001-T006 and T011-T013, confirm all pass, no regressions in either.

---

## Phase 3: User Story 3 - Existing correct behavior in Settings is preserved (Priority: P3)

**Goal**: Lock in, via a regression test, that `SettingsPage`'s already-correct offline handling for voice-link status is unaffected by this feature.

**Independent Test**: With a `_FakeHouseholdRepository.fetchVoiceLinkStatus` that throws, open `SettingsPage` while signed in — verify a friendly snackbar/error appears and the page does not hang.

### Tests for User Story 3 ⚠️ Write first (this test should PASS immediately — no implementation task follows, since `settings_page.dart` is already correct)

- [ ] T017 [P] [US3] Widget test in `src/FoodManager.Flutter/test/pages/settings_page_voice_link_offline_test.dart`: with a `_FakeHouseholdRepository.fetchVoiceLinkStatus` override that throws, pump `SettingsPage` for a signed-in user. Assert a `SnackBar` containing a friendly error message appears (per `_loadAlexaStatus`'s existing `_friendlyAuthErrorMessage` call), the page does not hang (e.g. assert `pumpAndSettle` completes within the default timeout), and the rest of the page (e.g. the signed-in account display) still renders. Covers FR-012.

**Checkpoint**: All three user stories independently verified — this test should pass without any production code change, confirming `settings_page.dart` needed no fix.

---

## Phase 4: Polish & Cross-Cutting Concerns

**Purpose**: Final validation across all three stories.

- [ ] T018 [P] Widget test in `src/FoodManager.Flutter/test/pages/shopping_list_page_local_only_list_offline_test.dart`: with the throwing fake repository, pump `ShoppingListPage` for a list with `householdId == null` (never shared/voice-linked). Assert no spinner or status icon ever appears in the AppBar, and `fetchVoiceLinkStatus` is never called (e.g. via a call-counter on the fake). Covers FR-011 / spec's Edge Cases ("list never shared or voice-linked") and Scenario 4 of quickstart.md.
- [ ] T019 Run `flutter test` for the full `src/FoodManager.Flutter/test/pages/` directory and confirm no regressions in the existing `shopping_list_page_alexa_option_*`, `lists_home_page_alexa_option_test.dart`, and `list_actions_sheet_test.dart` suites.
- [ ] T020 Manually execute `specs/009-voice-link-offline-fix/quickstart.md` Scenarios 1-4 on the `FoodManager_API35` emulator with airplane mode, per the project's `deploy/run.ps1` workflow.

---

## Dependencies & Execution Order

### Phase Dependencies

- **User Story 1 (Phase 1)**: No dependencies — can start immediately. This is the MVP.
- **User Story 2 (Phase 2)**: No dependency on US1's code (different files: `lists_home_page.dart`, `list_actions_sheet.dart` vs. `shopping_list_page.dart`), though it reuses the same dialog *pattern* established in US1 (T010) as a visual/UX reference — not shared code. Can be implemented in parallel with US1 by a different developer, or sequentially after.
- **User Story 3 (Phase 3)**: No dependency on US1 or US2 — pure regression test against unchanged code. Can run anytime, including first.
- **Polish (Phase 4)**: Depends on US1 and US2 being complete (T018 exercises the same `ShoppingListPage` changed in US1; T019 covers all stories).

### Within Each User Story

- Tests (T001-T006, T011-T013, T017) MUST be written and FAIL (or, for T017, already PASS against current code) before/without the corresponding implementation tasks.
- Within US1: T007 → T008 → T009 → T010 (each depends on the field/method the previous task introduces).
- Within US2: T014 → T015 → T016 (same reasoning).

### Parallel Opportunities

- T001-T006 (all US1 tests) can be written in parallel — different files, no shared state.
- T011-T013 (all US2 tests) can be written in parallel.
- T017 (US3 test) can be written in parallel with everything else.
- Once tests are in place, US1 implementation (T007-T010) and US2 implementation (T014-T016) can proceed in parallel by different developers, since they touch disjoint files.
- T018 can run in parallel with T019/T020 once US1 is complete.

---

## Parallel Example: User Story 1

```bash
# Launch all US1 tests together:
Task: "Widget test: local data renders immediately + spinner + failure icon in shopping_list_page_voice_link_offline_load_test.dart"
Task: "Widget test: spinner disappears silently on success in shopping_list_page_voice_link_success_test.dart"
Task: "Widget test: tapping failure icon opens dialog in shopping_list_page_voice_link_failure_dialog_test.dart"
Task: "Widget test: OK dismisses dialog and hides icon in shopping_list_page_voice_link_dialog_ok_test.dart"
Task: "Widget test: back-button dismissal behaves like OK in shopping_list_page_voice_link_dialog_dismiss_test.dart"
Task: "Widget test: Retry re-attempts only the voice-link fetch in shopping_list_page_voice_link_retry_test.dart"
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Complete Phase 1 (US1: T001-T010) — this alone fixes the originally reported bug (infinite spinner opening a shared list offline).
2. **STOP and VALIDATE**: run T001-T006, confirm all pass; spot-check quickstart.md Scenario 1.
3. Ship if the action-menu hang (US2) and Settings regression lock-in (US3) can follow separately.

### Incremental Delivery

1. US1 (Phase 1) → validate → this is the MVP fix.
2. US2 (Phase 2) → validate independently → closes the second hang site.
3. US3 (Phase 3) → validate → confirms no regression, documents the existing-good pattern.
4. Phase 4 → final cross-story regression pass + manual quickstart run.

---

## Notes

- No Setup or Foundational phase: no new dependencies, no shared new infrastructure/types needed before story work can begin (the `_VoiceLinkFetchState` enum is added as part of US1's T007 and is either duplicated in `list_actions_sheet.dart` for US2 or passed as a simple `bool`/parameter — kept minimal per YAGNI, see research.md).
- [P] tasks touch different files with no dependencies on incomplete tasks in the same story.
- Verify each test fails (or, for T017, passes) against current `main`-branch code before starting implementation, per Constitution Principle III.
- Commit after each task or logical group.
