# Tasks: Sharing Completion

> **Status (2026-09-11)**: T001–T020, T022–T024 complete, tested, green (`dotnet test`
> excluding DynamoDB-Local-dependent contract tests: 284/284; `flutter test`: 576/576;
> `flutter analyze` clean). T021's DynamoDB TTL contract tests are **written but NOT
> executed** — DynamoDB Local requires Docker, unavailable in this environment (same
> constraint documented for spec 013); a human must run `dotnet test` with DynamoDB Local
> up before merge. **T025–T028 NOT run**: T026 (emulator `integration_test/` suites) and
> T027 (manual two-device verification) require the `FoodManager_API35` Android
> emulator/a second device, unavailable here; T028 (screenshot review against DESIGN.md)
> needs a human. Per CLAUDE.md's definition-of-done, **this is NOT PR-ready** until a human
> runs the DynamoDB-Local contract tests, the emulator/device suites, and the design
> screenshot review. T020 uncovered a real gap beyond its own "verify only" scope — see its
> note below — and fixed it with a new test, not just a check.
>
> Branch note: per plan.md's Execution Notes, 016 was built on top of the
> `015-shopping-list-interaction` branch (which was itself already fully implemented, per
> its own tasks.md) rather than a separate branch, so both specs land together in one PR.
>
> **Correction (2026-09-12)**: T004 originally put an `Icons.ios_share` leading icon on the
> new "Share list" `PopupMenuItem` in `shopping_list_page.dart` — wrong per user feedback:
> this app's context/overflow menus don't carry icons (every other item in that same menu is
> plain `Text`). The icon has been removed from that menu item (now matches the plain-`Text`
> style of its siblings) and the corresponding assertion dropped from T003's test. The
> `Icons.ios_share` icon FR-009 calls for instead now replaces `Icons.refresh` on the
> "generate code" button in `share_list_sheet.dart:_generateButton` (~L275) — the actual
> button a user presses to generate a share code, which is what FR-009 was meant to fix.
> `flutter test` re-run clean on both affected files (11/11, 6/6) after the fix.

**Input**: Design documents from `specs/016-sharing-completion/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/members.md, contracts/invite-ttl.md, quickstart.md

**Tests**: Included and REQUIRED — this project's constitution (Principle III, NON-NEGOTIABLE)
mandates test-first/red-green-refactor; every implementation task below is preceded by a
test task for the same surface.

**Organization**: Tasks are grouped by user story (US1/US2/US3, matching spec.md's
priorities P1/P1/P2) so each can be implemented, tested, and delivered independently.

**Branch**: `015-shopping-list-interaction` — 016 is built directly on top of it per
explicit user decision (see plan.md's Execution Notes); do not create a new branch/worktree.

## Path Conventions

Existing single mobile-app + coordinating API structure (see plan.md's Project Structure) —
no new top-level directories. Server: `src/FoodManager.Api/`, `src/FoodManager.Shared/`,
`tests/FoodManager.Api.Tests/`. Client: `src/FoodManager.Flutter/lib/`,
`src/FoodManager.Flutter/test/`.

---

## Phase 1: Setup

**Purpose**: The two independent icon-swap edits spec.md itself calls out as "trivial,
can land early" (Execution Notes, item 6) — no dependency on anything else in this feature.

- [X] T001 [P] Replace `_SharePainter` usage with `Icon(Icons.ios_share)` in `src/FoodManager.Flutter/lib/design/nav/top_nav_bar.dart` (the `showShareIcon`/`onShareTap` render path, ~L182-190) — FR-009
- [X] T002 [P] Replace `_SharePainter` usage with `Icon(Icons.ios_share)` in the "Share list" `_ActionRow` of `src/FoodManager.Flutter/lib/design/lists/list_actions_sheet.dart` (~L268-270) and delete the now-unused `_SharePainter` class (~L471-496) — FR-009

**Checkpoint**: Icon swap done; no other task depends on this phase.

---

## Phase 2: Foundational

**Purpose**: Blocking prerequisites shared by multiple user stories.

None required. `IMembershipRepository` already exposes `GetAllForHouseholdAsync`,
`DeleteAsync`, and `ExistsAsync` (confirmed by reading `src/FoodManager.Api/Services/IMembershipRepository.cs`
and both implementations — research.md §2); no repository interface changes, no new
entities, no new shared infrastructure is needed before user story work can start. Proceed
directly to Phase 3.

---

## Phase 3: User Story 1 — Share a list from the list itself (Priority: P1) 🎯 MVP

**Goal**: The owner of a list can start sharing it from the list's own AppBar overflow
menu, not only from Lists Home.

**Independent Test**: Open a list you own → AppBar overflow menu → "Share list" → the
existing invite sheet opens. Repeat as a non-owner member → no "Share list" entry.

### Tests for User Story 1

- [X] T003 [P] [US1] Widget test in `src/FoodManager.Flutter/test/pages/shopping_list_page_test.dart`: overflow menu shows a plain-text "Share list" entry (no icon, matching every other item in that menu) when the current device owns the list, and omits it when the device is a non-owner member. Write this test first; it must fail against current code (no such entry exists). *(corrected 2026-09-12: dropped the `Icons.ios_share`-in-menu assertion — see status note above)*

### Implementation for User Story 1

- [X] T004 [US1] In `src/FoodManager.Flutter/lib/pages/shopping_list_page.dart`, add an owner-only `PopupMenuItem('share-list', child: Text('Share list'))` (no leading icon — matches its sibling items) to the overflow `PopupMenuButton` (~L586-620), gated on the existing `_isOwner` flag (~L192) *(corrected 2026-09-12: icon removed)*
- [X] T005 [US1] Wire the new `'share-list'` selection in `shopping_list_page.dart`'s `onSelected` handler to open the existing invite flow — mirror `lib/pages/list_actions_sheet.dart`'s `action == 'share'` handling (`showShareListSheet(context, generateInvite: ...)` using `InviteService.generateInvite`)
- [X] T005a [US1] Replace `Icons.refresh` with `Icons.ios_share` on the "generate code" button (`_generateButton`, `src/FoodManager.Flutter/lib/pages/share_list_sheet.dart:275`) — this is the button a user actually presses to generate a share code, and the correct target for FR-009's icon (moved here from the context menu per 2026-09-12 correction)

**Checkpoint**: User Story 1 fully functional and testable independently — this alone is a
shippable MVP increment for this feature.

---

## Phase 4: User Story 2 — See and manage who a list is shared with (Priority: P1)

**Goal**: Anyone on a shared list can see who else is on it via a real collaborators sheet;
the owner can remove members, any member can leave, and the collaborators icon only shows
when the list actually has other members.

**Independent Test**: Share a list, have a second device join. On the owner device, the
collaborators icon appears (AppBar + Lists Home row). Tap it → sheet lists the owner and
the joiner. Remove the joiner → their device loses the list on next sync. Re-join, then use
"Leave list" on the joiner device → same result.

### Tests for User Story 2

- [X] T006 [P] [US2] xUnit tests in `tests/FoodManager.Api.Tests/HouseholdsControllerTests.cs` (new file if it doesn't exist) for `GET /households/{householdId}/members`: returns `[{deviceId,label,isOwner,joinedAt}]` ordered by `joinedAt` for a caller who is an existing member; `403` for a caller who is not a member; `404` for an unknown household. Per contracts/members.md.
- [X] T007 [P] [US2] xUnit tests, same file, for `DELETE /households/{householdId}/members/{deviceId}`: owner removing another member → `204`; member removing themselves (leave) → `204`; non-owner attempting to remove someone else → `403`; owner attempting to leave while other members exist → `409` with the "delete the list instead" message; deleting an already-absent membership → `204` (idempotent). Per contracts/members.md, FR-004/FR-005.
- [X] T008 [P] [US2] xUnit test, same file, for the existing `POST /households/invites`: a non-owner caller now gets `403` (FR-007) — extends whatever existing invite-generation test class covers this controller.
- [X] T009 [P] [US2] Widget/unit test in `src/FoodManager.Flutter/test/design/lists/collaborators_sheet_test.dart` for the reshaped `FmCollaboratorPerson`/`FmCollaboratorsSheet`: renders Label (no name/email), tags the owner row "Owner", shows joined date as muted text, and exposes a self-leave affordance distinct from owner-remove (only shown on the viewer's own row when they're not the owner; remove only shown to the owner on other rows).
- [X] T010 [P] [US2] Unit test in `src/FoodManager.Flutter/test/services/membership_service_test.dart` for the new `MembershipService`: `getMembers`/`removeMember`/`leave` happy paths against a fake HTTP layer, plus the offline case — mutating calls surface a "needs connection" result instead of attempting the call when `ConnectivityService.isOffline` is true (FR-011).
- [X] T011 [P] [US2] Widget test extending `shopping_list_page_test.dart` and `lists_home_page_test.dart`: the collaborators (people) icon is shown on both surfaces only when the list has ≥1 member besides the owner, and hidden otherwise (FR-008) — must fail initially since today's `lists_home_page.dart` gates on `householdId != null`, not member count.

### Implementation for User Story 2 — Server

- [X] T012 [US2] Add `GET /households/{householdId}/members` action to `src/FoodManager.Api/Controllers/HouseholdsController.cs`, projecting `Membership` → `MemberDto {deviceId, label, isOwner, joinedAt}` (isOwner derived by comparing `DeviceId` to `household.OwnerDeviceId`, per data-model.md) — makes T006 pass
- [X] T013 [US2] Add `DELETE /households/{householdId}/members/{deviceId}` action to `HouseholdsController.cs` implementing the owner-remove / self-leave / 409-block-owner-leave logic from contracts/members.md, reusing the `GetAllForHouseholdAsync` + `DeleteAsync` pattern already used in `DeleteHousehold` (~L203-207) — makes T007 pass
- [X] T014 [US2] Add an owner-only check (`household.OwnerDeviceId != deviceId` → `403`) to the existing `GenerateInvite` action in `HouseholdsController.cs` (~L74-109), inserted before the existing `ExistsAsync` check — makes T008 pass, FR-007

### Implementation for User Story 2 — Client

- [X] T015 [US2] Reshape `FmCollaboratorPerson` and `FmCollaboratorsSheet` in `src/FoodManager.Flutter/lib/design/lists/collaborators_sheet.dart`: fields become `{id (deviceId), label, isOwner, joinedAt}` (drop `name`/`email`); row rendering shows Label + "Owner" tag + muted joined-date text; add a distinct self-leave affordance/callback alongside the existing `onRemovePerson` — makes T009 pass
- [X] T016 [US2] Create `src/FoodManager.Flutter/lib/services/membership_service.dart`: `MembershipInfo` model + `getMembers(householdId)`/`removeMember(householdId, deviceId)`/`leave(householdId)`, following `InviteService`'s raw `dart:io HttpClient` pattern; guard mutating calls on `ConnectivityService.isOffline`; cache last-known members (`JsonStore`-backed, mirroring `VoiceLinkStatusStore`) for offline rendering; add to the `AppServices` bundle — makes T010 pass, FR-011
- [X] T017 [US2] Replace the `_openCollaborators` stub (`src/FoodManager.Flutter/lib/pages/lists_home_page.dart` ~L228-234, currently a snackbar) with the real `FmCollaboratorsSheet` wired to `MembershipService.getMembers`/`removeMember`/`leave`
- [X] T018 [US2] Add a collaborators icon + tap handler (opening the same sheet as T017) to the shopping-list AppBar in `src/FoodManager.Flutter/lib/pages/shopping_list_page.dart`, gated on ≥1 member besides the owner
- [X] T019 [US2] Update `_sharedBadge`'s show/hide condition in `lists_home_page.dart` (~L464, currently `list.householdId != null`) to require ≥1 member besides the owner (via `MembershipService`/cached member count) — makes T011 pass, FR-008
- [X] T020 [US2] **Gap found, fixed**: `HouseholdSyncService.reconcile()`'s item-fetch on a non-2xx response (including `403`) previously just no-opped — a removed member's list would silently stay forever rather than disappearing (contradicts FR-006). Reconcile now distinguishes `403` specifically and calls the same `ListRepository.applyRemoteDelete(householdId)` the `ListDeleted` hub push already uses, and `AppServices`' `shoppingHubClient.onConnected` wiring now also fires `onListDeleted` in that case — so an open `ShoppingListPage` pops exactly like an explicit remote delete. New test: `household_sync_service_test.dart` "reconcile() drops the local list and reports accessRevoked on a 403 (membership removed)". `flush()`'s per-record retry path is unchanged — a removed member's still-queued outbox writes keep retrying (and failing) in the background after the list is gone locally; harmless (no UI surface, matches "silent") but not fully cleaned up — noted as a known follow-up, not blocking.

**Checkpoint**: User Stories 1 AND 2 both work independently. This is the core of the
feature — collaborators are now real, not a stub.

---

## Phase 5: User Story 3 — Dead invite codes clean themselves up (Priority: P2)

**Goal**: Single-use invite codes do not accumulate indefinitely in DynamoDB, using native
TTL only.

**Independent Test**: Generate an invite, don't redeem it, advance past `ExpiresAt` → the
row is gone from DynamoDB within the TTL window. Generate another, redeem it → the row
persists ~7 days then is gone.

### Tests for User Story 3

- [X] T021 [P] [US3] **Written, NOT executed** — DynamoDb-only contract tests in `tests/FoodManager.Api.Tests/InviteRepositoryContractTests.cs` (new `DynamoDbInviteTtlTests` class alongside the existing `DynamoDbInviteRepositoryContractTests`, using `DynamoDbTestFixture`'s raw client to read the item's `ExpiresAtEpoch` attribute directly): creating an invite sets `ExpiresAtEpoch == ExpiresAt.ToUnixTimeSeconds()`; redeeming an invite updates `ExpiresAtEpoch == (redeemedAt + 7 days).ToUnixTimeSeconds()`. Per contracts/invite-ttl.md (note: asserts the attribute value only — actual deletion is not testable against DynamoDB Local). Compiles clean; DynamoDB Local (Docker) is unavailable in this environment — a human must run `dotnet test` with it up before merge.

### Implementation for User Story 3

- [X] T022 [US3] Set `ExpiresAtEpoch` (`N`, unix seconds) on invite creation in `src/FoodManager.Api/Services/DynamoDbInviteRepository.cs`'s item-write code (`ToItem`, ~L196-211) — makes T021's first assertion pass
- [X] T023 [US3] In `DynamoDbInviteRepository.RedeemAndCreateMembershipAsync`'s `TransactWriteItemsAsync` update expression (~L109-177), also set `ExpiresAtEpoch = redeemedAt.AddDays(7).ToUnixTimeSeconds()` — makes T021's second assertion pass
- [X] T024 [P] [US3] Confirm `infra/dynamodb.tf`'s existing table-wide `ttl { attribute_name = "ExpiresAtEpoch" }` block already covers Invite items (no new Terraform resource needed); update its comment to mention Invite alongside AuthorizationCode if it doesn't already

**Checkpoint**: All three user stories independently functional. Full feature complete
pending polish/verification.

---

## Phase 6: Polish & Cross-Cutting Concerns

- [X] T025 Ran `dotnet test FoodManager.slnx` (284/284 excluding DynamoDB-Local-dependent contract tests, which need Docker — unavailable here) and `flutter test` (576/576) plus `flutter analyze` (clean, only pre-existing `third_party/onnxruntime` infos). No regressions.
- [ ] T026 **NOT RUN** — the sync `integration_test/` suites require the `FoodManager_API35` Android emulator, unavailable in this environment. This feature touches the sharing/sync path (`HouseholdSyncService.reconcile`, `MembershipService`), so per CLAUDE.md's definition-of-done this is a required gate before merge, not optional.
- [ ] T027 **NOT RUN** — manual two-device verification per quickstart.md needs a running app instance (and a second device/emulator for the collaborators remove/leave flow), unavailable here.
- [ ] T028 **NOT DONE** — no screenshots taken (no emulator/device in this environment). The collaborators sheet's reshaped layout (Label/Owner-tag/joined-date/leave-vs-remove) and the icon swaps need the owner's visual sign-off against `DESIGN.md` before merge.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies — can start immediately, independent of everything else.
- **Foundational (Phase 2)**: Empty — nothing blocks user story work.
- **User Story 1 (Phase 3)**: No dependencies on other stories or on Setup. Independently shippable MVP.
- **User Story 2 (Phase 4)**: No hard dependency on US1 (Lists Home already has a working "Share list" entry to generate an invite from for testing US2 alone), though landing US1 first gives a second, more natural share entry point.
- **User Story 3 (Phase 5)**: Fully independent of US1/US2 — touches only `DynamoDbInviteRepository`.
- **Polish (Phase 6)**: Depends on whichever of US1/US2/US3 are in scope for this PR being complete.

### Parallel Opportunities

- T001/T002 (Setup) run in parallel with everything, including each other.
- T003 (US1 test) has no dependency and can run alongside any US2/US3 test task.
- T006/T007/T008 (US2 server tests) are independent files/methods — parallel.
- T009/T010/T011 (US2 client tests) touch different files — parallel with each other and with T006-T008.
- T012/T013/T014 (US2 server impl) all edit `HouseholdsController.cs` — **not** parallel with each other, but the whole group can proceed alongside T015/T016 (different files, client side).
- T021 (US3 test) and T024 (US3 infra confirmation) are independent of the US1/US2 phases entirely — the whole of Phase 5 can be done by a second person in parallel with Phase 3+4.

## Parallel Example: User Story 2

```bash
# Launch all US2 test tasks together (different files):
Task: "xUnit tests for GET /households/{id}/members in tests/FoodManager.Api.Tests/HouseholdsControllerTests.cs"
Task: "xUnit tests for DELETE /households/{id}/members/{deviceId} in tests/FoodManager.Api.Tests/HouseholdsControllerTests.cs"
Task: "xUnit test for owner-only invite generation in tests/FoodManager.Api.Tests/HouseholdsControllerTests.cs"
Task: "Widget test for reshaped FmCollaboratorsSheet in test/design/lists/collaborators_sheet_test.dart"
Task: "Unit test for MembershipService in test/services/membership_service_test.dart"
```
(Note: T006-T008 share one file, so within that file they're sequential edits even though
conceptually parallelizable — the [P] marker reflects "different concern, no code
dependency," not "safe to literally edit simultaneously.")

## Implementation Strategy

### MVP First

1. Phase 1 (icon swap, trivial, do first regardless)
2. Phase 3 (User Story 1) → **STOP and VALIDATE** independently → this alone is shippable
3. Phase 4 (User Story 2) → the real substance of "sharing completion" → validate independently
4. Phase 5 (User Story 3) → TTL cleanup, lowest priority (P2), can trail behind a first PR if needed
5. Phase 6 (Polish) once whatever subset above is in scope is done

### Incremental Delivery

Given this feature is landing together with 015 on one branch before a single merge to
`main` (per the user's explicit branching decision), "deploy/demo" checkpoints below mean
"emulator-verify and consider this story done," not separate releases:

1. Setup → Foundational (trivial/empty) → done immediately
2. US1 → verify independently
3. US2 → verify independently (this is the story with real product value — prioritize it if time-constrained)
4. US3 → verify independently (dev-environment DynamoDB check only)
5. Polish → full test suite + emulator suites + manual two-device pass + design screenshot review
