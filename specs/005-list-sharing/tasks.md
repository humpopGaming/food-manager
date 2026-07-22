---

description: "Task list for List Sharing"
---

# Tasks: List Sharing

**Input**: Design documents from `/specs/005-list-sharing/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/household-invites-api.md, contracts/household-sync-api.md, contracts/shopping-hub.md, quickstart.md (all present)

**Tests**: Included. This project's constitution mandates Test-First (Principle III, NON-NEGOTIABLE) — every implementation task below is preceded by a task to write its failing test(s).

**Organization**: Tasks are grouped by user story (from spec.md) to enable independent implementation and testing of each story.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: Which user story this task belongs to (US1–US5)
- Exact file paths are included in every task description

## Path Conventions

Existing repo layout (not a fresh choice): `src/FoodManager.Shared`, `src/FoodManager.Api` + `tests/FoodManager.Api.Tests` (.NET), `src/FoodManager.Flutter/lib` + `src/FoodManager.Flutter/test` (Flutter).

---

## Phase 1: Setup

**Purpose**: Confirm a clean baseline and pull in the one new dependency before touching either codebase.

- [X] T001 Verify baseline: `dotnet build FoodManager.slnx -c Release` and `dotnet test tests/FoodManager.Api.Tests` both succeed on branch `005-list-sharing`, from the repo root
- [X] T002 [P] Verify baseline: `flutter test` succeeds from `src/FoodManager.Flutter`
- [X] T003 [P] Add `signalr_netcore` to `src/FoodManager.Flutter/pubspec.yaml` and run `flutter pub get` to confirm it resolves (research.md §1) — no client code yet, just the dependency

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: The sharing-metadata storage (Household/Membership/Invite), per-household list/category storage, and client-side device identity that every user story builds on.

**âš ï¸ CRITICAL**: No user story work can begin until this phase is complete

- [X] T004 [P] Create `Household` model in `src/FoodManager.Shared/Models/Household.cs` — `Id` (Guid), `CreatedAt` (DateTimeOffset), `sqlite-net-pcl` attributes mirroring `CategoryCorrection.cs` (data-model.md)
- [X] T005 [P] Create `Membership` model in `src/FoodManager.Shared/Models/Membership.cs` — `Id`, `HouseholdId`, `DeviceId` (string), `JoinedAt`, unique index on `(HouseholdId, DeviceId)` (data-model.md)
- [X] T006 [P] Create `Invite` model in `src/FoodManager.Shared/Models/Invite.cs` — `Id`, `HouseholdId`, `Code` (5-digit numeric string, zero-padded, unique among active invites), `CreatedAt`, `ExpiresAt`, `RedeemedAt` (nullable), `RedeemedByDeviceId` (nullable) (data-model.md; Clarifications Q3)
- [X] T007 [P] Create `HouseholdInfo` model in `src/FoodManager.Flutter/lib/models/household_info.dart` — `deviceId` (String), `householdId` (String?) (data-model.md)
- [X] T008 Write failing tests in `tests/FoodManager.Api.Tests/SqliteHouseholdRepositoryTests.cs` and `tests/FoodManager.Api.Tests/SqliteMembershipRepositoryTests.cs` covering: creating a household persists it with a stable `Id`; creating a membership persists the `(HouseholdId, DeviceId)` pair; a membership-exists check returns true/false correctly (depends on T004, T005)
- [X] T009 Implement `IHouseholdRepository`/`SqliteHouseholdRepository` and `IMembershipRepository`/`SqliteMembershipRepository` in `src/FoodManager.Api/Services/` to make T008 pass — `CreateTableAsync<T>()` on first use, matching `SqliteCorrectionService`'s existing pattern (research.md §3) (depends on T008)
- [X] T010 Write failing tests in `tests/FoodManager.Api.Tests/SqliteInviteRepositoryTests.cs` covering: a freshly created invite is valid for redemption; redeeming it sets `RedeemedAt`/`RedeemedByDeviceId` and a second redemption attempt on the same code fails; an invite past `ExpiresAt` fails redemption even if never redeemed; **two concurrent redemption attempts on the same code — only one succeeds** (research.md §3 — the core atomicity guarantee FR-012 depends on); generated codes are always a 5-digit zero-padded numeric string; generating a new invite when a colliding active code already exists retries and produces a different code (research.md §11) (depends on T006)
- [X] T011 Implement `IInviteRepository`/`SqliteInviteRepository` in `src/FoodManager.Api/Services/` to make T010 pass — redemption via a single conditional `UPDATE ... WHERE RedeemedAt IS NULL AND ExpiresAt > @now`; code generation picks a random 5-digit zero-padded string and retries on collision against currently-active (unredeemed, unexpired) codes (research.md §11) (depends on T010)
- [X] T012 Register `IHouseholdRepository`, `IMembershipRepository`, `IInviteRepository` (with their `CreateTableAsync<T>()` startup calls) in `src/FoodManager.Api/Program.cs` (depends on T009, T011)
- [X] T013 Write failing tests in `tests/FoodManager.Api.Tests/JsonShoppingListRepositoryTests.cs` and `tests/FoodManager.Api.Tests/JsonCategoryRepositoryTests.cs` covering: the repository can be constructed against an arbitrary base directory (not only the fixed global `Data/` dir) and reads/writes stay confined to that directory
- [X] T014 Extend `JsonShoppingListRepository`/`JsonCategoryRepository` (`src/FoodManager.Api/Services/`) to accept a base-directory constructor parameter, and add a small helper resolving a household's directory (`Data/households/{householdId}/`, research.md §4) to make T013 pass. Also give `JsonShoppingListRepository` an insert-with-specific-id write path (existing `AddAsync` assigns its own id; this is a separate capability that persists a caller-supplied `id` as-is) — needed starting with US3's `POST /items` (T034) and reused unchanged by US5's upsert-on-PUT (T048), since item ids are always client-assigned, never server-generated (data-model.md "Id authority"). The existing global registration in `Program.cs` (used by `AlexaController`/`GoogleController`) keeps constructing these with the original fixed `Data/` path, unchanged — zero behavior change for existing callers (depends on T013)
- [X] T015 Write failing tests in `src/FoodManager.Flutter/test/services/household_repository_test.dart` covering: a `deviceId` is generated and persisted on first read; subsequent reads return the same `deviceId`; `householdId` defaults to null and can be set/persisted once (depends on T007)
- [X] T016 Implement `HouseholdRepository` in `src/FoodManager.Flutter/lib/services/household_repository.dart` — `JsonStore`-backed (`household.json`), generates `deviceId` via the existing `uuid` package on first read (research.md §2) to make T015 pass (depends on T015)
- [X] T017 Wire `HouseholdRepository` into `AppServices` in `src/FoodManager.Flutter/lib/services/app_services.dart`, same plain-constructor pattern as existing services (depends on T016)

**Checkpoint**: Foundation ready — sharing-metadata storage, per-household list/category storage, and device identity all exist. User story implementation can now begin.

---

## Phase 3: User Story 1 - Share a list via invite (Priority: P1) ðŸŽ¯ MVP

**Goal**: A device can generate a single-use, 1-hour invite for its list; doing so promotes the list to server-authoritative, creating a household with a stable ID.

**Independent Test**: Starting from a local-only list, trigger invite generation and verify a household exists server-side with a stable ID, an invite code/link is shown, and generating a second invite for the same list reuses that household.

### Tests for User Story 1

- [X] T018 [P] [US1] Write failing tests in `tests/FoodManager.Api.Tests/HouseholdsControllerTests.cs` for `POST /households/invites` covering: `householdId` null â†’ creates a new `Household` + `Membership(deviceId)`, seeds the household's per-household JSON files from the request's item/category snapshot, and returns `{householdId, inviteCode, expiresAt}` where `inviteCode` is a 5-digit zero-padded numeric string; `householdId` provided and the device is a member â†’ reuses the household, issues a fresh invite, no duplicate household created (Acceptance Scenario 1.2); `householdId` provided but the device is not a member â†’ `400` (contracts/household-invites-api.md; FR-001, FR-003; Clarifications Q3)
- [X] T019 [P] [US1] Write failing tests in `src/FoodManager.Flutter/test/services/invite_service_test.dart` for `generateInvite()` covering: first call reads current items/categories via `ShoppingListRepository`/`CategoryRepository` and sends them with the request; on success, persists the returned `householdId` via `HouseholdRepository` and returns the invite code/expiry; a subsequent call (household already set) omits the item/category snapshot

### Implementation for User Story 1

- [X] T020 [US1] Implement `HouseholdsController.GenerateInvite` (`POST /households/invites`) in `src/FoodManager.Api/Controllers/HouseholdsController.cs` to make T018 pass. **Design refinement found while breaking this down**: contracts/household-invites-api.md's request gains optional `items`/`categories` snapshot arrays, present only when `householdId` is null (first share) — without this, a joining device in User Story 2 would have nothing real to receive, since ongoing sync only carries individual mutations going forward, not historical state. Snapshot items are seeded into the household's JSON file under their existing `Id` values as sent, not regenerated (data-model.md "Id authority") (depends on T018, T009, T011, T014)
- [X] T021 [US1] Implement `InviteService.generateInvite()` in `src/FoodManager.Flutter/lib/services/invite_service.dart` to make T019 pass (depends on T019, T020)
- [X] T022 [P] [US1] Write a failing widget test in `src/FoodManager.Flutter/test/pages/share_list_sheet_test.dart` for a new `ShareListSheet` widget (same pattern as the existing `edit_item_sheet_test.dart`/`EditItemSheet`) covering: tapping "Share list" calls `InviteService.generateInvite()` and displays the returned invite code (constitution Principle III / CLAUDE.md: new pages require a widget test before implementation) (depends on T021)
- [X] T023 [US1] Add a "Share list" entry point to the existing Flutter UI — implement `ShareListSheet` (`src/FoodManager.Flutter/lib/pages/share_list_sheet.dart`) and a launch action from the shopping-list or settings page (per the existing 3-tab structure in `src/FoodManager.Flutter/lib/main.dart`) to make T022 pass (depends on T022)

**Checkpoint**: User Story 1 is fully functional and independently testable — this is the MVP slice.

---

## Phase 4: User Story 2 - Join a shared list via invite (Priority: P2)

**Goal**: A second device can redeem a valid invite code to join the household and see the shared list's contents.

**Independent Test**: On a separate device, enter a valid invite code and verify it becomes a household member and the shared list's contents appear; verify a reused or expired code is rejected distinctly from an unrecognized one.

### Tests for User Story 2

- [X] T024 [P] [US2] Write failing tests in `tests/FoodManager.Api.Tests/HouseholdsControllerTests.cs` for `POST /invites/{code}/redeem` covering: a valid unredeemed, unexpired code â†’ `200` with `{householdId, items, categories}` and a new `Membership` for the redeeming `deviceId`; an already-redeemed code â†’ `409` with `reason: "already-redeemed"`; an expired code â†’ `409` with `reason: "expired"`; an unrecognized code â†’ `404` (contracts/household-invites-api.md; Acceptance Scenarios 2.1, 2.2, 2.4)
- [X] T025 [P] [US2] Write failing tests in `src/FoodManager.Flutter/test/services/invite_service_test.dart` for `redeemInvite()` covering: on success, replaces local `ShoppingListRepository`/`CategoryRepository` content with the returned snapshot (research.md §6) and persists `householdId`; on `404`/`409`, surfaces a distinguishable error per `reason` without touching local state

### Implementation for User Story 2

- [X] T026 [US2] Implement `HouseholdsController.RedeemInvite` (`POST /invites/{code}/redeem`) in `src/FoodManager.Api/Controllers/HouseholdsController.cs` to make T024 pass — delegates the atomic redeem to `IInviteRepository` (T011), creates the `Membership`, reads back the household's current items/categories via the per-household repositories (T014) (depends on T024, T011, T009, T014)
- [X] T027 [US2] Implement `InviteService.redeemInvite()` in `src/FoodManager.Flutter/lib/services/invite_service.dart` to make T025 pass (depends on T025, T026)
- [X] T028 [P] [US2] Write a failing widget test in `src/FoodManager.Flutter/test/pages/join_household_sheet_test.dart` for a new `JoinHouseholdSheet` widget covering: an explicit confirmation step warning that the device's current list will be replaced (research.md §6) is shown and must be accepted before `InviteService.redeemInvite()` is called; distinct error messages are shown for "already used" vs. "expired" vs. "not found" (constitution Principle III) (depends on T027)
- [X] T029 [US2] Add a "Join via code" entry point to the Flutter UI — implement `JoinHouseholdSheet` (`src/FoodManager.Flutter/lib/pages/join_household_sheet.dart`) with its confirm-before-replace step and per-`reason` error messaging, to make T028 pass (depends on T028)

**Checkpoint**: User Stories 1 AND 2 both work independently — the invite/join loop is complete (no live sync between members yet).

---

## Phase 5: User Story 3 - Real-time sync between members (Priority: P3)

**Goal**: Item mutations by one online household member appear on other online members' devices within seconds, scoped strictly to that household.

**Independent Test**: With two devices joined to the same household and both online, mutate an item on one and verify it appears on the other without manual refresh; verify devices in a different household never receive it.

### Tests for User Story 3

- [X] T030 [P] [US3] Write failing tests in `tests/FoodManager.Api.Tests/ShoppingHubGroupScopingTests.cs` (mocked `IHubContext`/`IHubClients`/`IClientProxy`, matching `AlexaControllerTests`' existing style) covering: the new household-scoped `NotifyItemAdded`/`Updated`/`Deleted` overloads call `Clients.Group(householdId)`, never the legacy `"ShoppingList"` group; `OnConnectedAsync` joins a connection to a group named by its `householdId` query parameter when present (contracts/shopping-hub.md)
- [X] T031 [P] [US3] Write failing tests in `tests/FoodManager.Api.Tests/HouseholdItemsControllerTests.cs` covering: `POST`/`PUT`/`DELETE /households/{householdId}/items[...]` succeed for a `deviceId` with a matching `Membership` and broadcast via the household-scoped hub group; a non-member `deviceId` â†’ `403`; an unknown `householdId` â†’ `404` on all three; `POST` persists the item under the `id` from the request body (client-supplied), not a server-generated one (contracts/household-sync-api.md; data-model.md "Id authority"). (Behavior for an unknown/deleted `itemId` on `PUT`/`DELETE` specifically is covered by US5's T045 — those two endpoints deliberately never 404 on item, per research.md §10.)
- [X] T032 [P] [US3] Write failing tests in `src/FoodManager.Flutter/test/services/shopping_hub_client_test.dart` covering: connecting passes `householdId`/`deviceId`; incoming `ItemAdded`/`ItemUpdated`/`ItemDeleted` events are applied directly to the local `JsonStore`-backed list, bypassing the outbox entirely (these are already-confirmed remote changes)

### Implementation for User Story 3

- [X] T033 [US3] Extend `src/FoodManager.Api/Hubs/ShoppingHub.cs` to make T030 pass: `OnConnectedAsync` joins the caller to a group named by the `householdId` query-string parameter when present (the existing unconditional `"ShoppingList"` join has no live caller today, so this is a safe, zero-regression change, research.md §4); add new household-scoped `NotifyItemAdded`/`Updated`/`Deleted` static overloads alongside the existing four, which — together with their `AlexaController`/`GoogleController` call sites — remain completely unchanged (depends on T030)
- [X] T034 [US3] Implement `HouseholdItemsController` (`POST`/`PUT`/`DELETE /households/{householdId}/items[...]`) in `src/FoodManager.Api/Controllers/HouseholdItemsController.cs` to make T031 pass — reads/writes via the per-household `JsonShoppingListRepository` (T014), checks membership via `IMembershipRepository` (T009), server-assigns `CreatedAt`/`UpdatedAt` on every write while persisting the client-supplied `id` as-is on `POST` (T014's insert-with-specific-id path — research.md §5, data-model.md "Id authority"), broadcasts via T033's new overloads. `PUT`/`DELETE`'s full behavior for an unknown `itemId` (upsert / unconditional idempotency) is hardened in US5's T048 — this task only needs the straightforward existing-item path to pass T031 (depends on T031, T014, T033)
- [X] T035 [US3] Implement `ShoppingHubClient` in `src/FoodManager.Flutter/lib/services/shopping_hub_client.dart` (wraps `signalr_netcore`) to make T032 pass — connects only when `HouseholdInfo.householdId` is set, applies incoming events directly to `ShoppingListRepository`'s local store (depends on T032)
- [X] T036 [US3] Wire `ShoppingHubClient` into `AppServices`, started at app launch when a `householdId` already exists, and immediately after a successful share (T021) or join (T027) — `src/FoodManager.Flutter/lib/services/app_services.dart`, `src/FoodManager.Flutter/lib/main.dart` (depends on T035, T017, T021, T027)

**Checkpoint**: User Stories 1–3 functional — two online household members see each other's changes live.

---

## Phase 6: User Story 4 - Offline mutations sync on reconnect (Priority: P4)

**Goal**: Mutations made while offline are queued and automatically delivered once connectivity returns, reaching other members within 30 seconds of reconnect.

**Independent Test**: With a device offline, mutate several items; restore connectivity and verify all mutations reach the server and propagate to other household members within 30 seconds.

### Tests for User Story 4

- [X] T037 [P] [US4] Write failing tests in `src/FoodManager.Flutter/test/services/household_sync_service_test.dart` covering: a mutation made with no live hub connection enqueues a `shopping-item-add`/`update`/`delete` `OutboxRecord` (reusing 004's `OutboxRepository`) instead of calling the endpoint directly; a flush sends queued records in order against the household-sync-api.md endpoints; only server-confirmed records are acked/removed, matching 004's at-least-once semantics (data-model.md Outbox Entry; FR-007, FR-008)
- [X] T038 [P] [US4] Add a test in `tests/FoodManager.Api.Tests/HouseholdItemsControllerTests.cs` covering: a repeated `DELETE` for an item this same test already deleted still returns `204`, not an error (contracts/household-sync-api.md's idempotent-delete note, needed for at-least-once retry safety — the broader "any unknown itemId, including one that never existed" case is covered by US5's T045)

### Implementation for User Story 4

- [X] T039 [US4] Implement `HouseholdSyncService` in `src/FoodManager.Flutter/lib/services/household_sync_service.dart` to make T037 pass — enqueues via `OutboxRepository`, flushes in queue order against the T034 endpoints (depends on T037)
- [X] T040 [US4] Wire `ShoppingListRepository`'s mutation methods (`add`/`update`/`delete`/`reassignCategory`) to call `HouseholdSyncService`'s enqueue hook whenever `HouseholdInfo.householdId` is set — no-op, no network involvement otherwise, preserving FR-006 — `src/FoodManager.Flutter/lib/services/shopping_list_repository.dart` (depends on T039)
- [X] T041 [US4] Trigger `HouseholdSyncService.flush()` from `ShoppingHubClient`'s connect/reconnect callbacks, plus a 30-second periodic fallback timer while a list is shared (research.md §9) — `src/FoodManager.Flutter/lib/services/shopping_hub_client.dart`, `household_sync_service.dart` (depends on T039, T035)
- [X] T042 [US4] Make `HouseholdItemsController`'s `DELETE` endpoint idempotent for the already-deleted-in-this-flow case (`204`, not `404`) to make T038 pass — `src/FoodManager.Api/Controllers/HouseholdItemsController.cs`. Full unconditional idempotency (including an itemId that never existed) is completed in US5's T048 (depends on T038, T034)

**Checkpoint**: User Stories 1–4 functional — offline edits survive and sync within 30 seconds of reconnect.

---

## Phase 7: User Story 5 - Conflicting concurrent edits resolve automatically (Priority: P5)

**Goal**: Two household members editing the same item concurrently converge on the same result everywhere, with no manual prompt.

**Independent Test**: Make different edits to the same item from two devices with distinguishable timestamps (e.g. via offline queuing); verify every device converges on the later edit with no conflict prompt.

### Tests for User Story 5

- [X] T043 [P] [US5] Add a test in `tests/FoodManager.Api.Tests/HouseholdItemsControllerTests.cs` covering: two sequential `PUT` requests for the same item (simulating two offline edits flushed close together) result in strictly increasing server-assigned `UpdatedAt` values, with the later request's field values winning and every response reflecting the current winning state (research.md §5; FR-011; SC-006)
- [X] T044 [P] [US5] Add a failing test in `src/FoodManager.Flutter/test/services/shopping_hub_client_test.dart` covering: an incoming `ItemUpdated` push always overwrites local state outright, including when a locally-queued outbox edit for the same item is now superseded — no client-side merge or conflict-prompt logic exists (research.md §5, §6)
- [X] T045 [P] [US5] Add tests in `tests/FoodManager.Api.Tests/HouseholdItemsControllerTests.cs` covering delete-vs-edit ordering (Clarifications Q2, research.md §10): (a) a `PUT` for an `itemId` that was already deleted **upserts** — returns `200` with the submitted fields and a fresh server-assigned `UpdatedAt`, re-creating the item under the same id; (b) a `DELETE` for an `itemId` that never existed at all still returns `204`, identically to one that existed and was removed; (c) simulating "edit processed after delete" leaves the item present with the edit's fields, while "delete processed after edit" leaves it deleted — whichever request is processed later wins

### Implementation for User Story 5

- [X] T046 [US5] Harden `HouseholdItemsController`'s update path to make T043 pass: always assign `UpdatedAt = DateTimeOffset.UtcNow` server-side (never trust a client-supplied timestamp), relying on the per-household repository's existing semaphore to serialize concurrent requests for the same household so "last processed wins" is well-defined — `src/FoodManager.Api/Controllers/HouseholdItemsController.cs`, `src/FoodManager.Api/Services/JsonShoppingListRepository.cs` (depends on T043, T034)
- [X] T047 [US5] Confirm/extend `ShoppingHubClient`'s incoming-event handling to make T044 pass — no client-side merge or conflict-prompt logic is added anywhere (depends on T044, T035, T039)
- [X] T048 [US5] Make `HouseholdItemsController.PUT` upsert (create-if-missing) and make `DELETE` unconditionally return `204` regardless of whether the item currently exists, was already deleted, or never existed — to make T045 pass. Reuses `JsonShoppingListRepository`'s insert-with-specific-id path already built in T014/T034 (`UpdateAsync` currently assumes the item exists) so `PUT` can re-create an item under the `itemId` from the route rather than generating a new one — `src/FoodManager.Api/Controllers/HouseholdItemsController.cs`, `src/FoodManager.Api/Services/JsonShoppingListRepository.cs` (depends on T045, T034, T042)

**Checkpoint**: All five user stories independently functional.

---

## Phase 8: Polish & Cross-Cutting Concerns

- [X] T049 [P] Run the full suites — `dotnet test tests/FoodManager.Api.Tests` and `flutter test` (from `src/FoodManager.Flutter`) — and confirm everything passes together
- [ ] T050 [P] Execute the manual verification steps in `specs/005-list-sharing/quickstart.md` against a running API + two emulators (all five stories — including Story 5's delete-vs-edit scenario — plus the FR-006 never-shared regression check)
- [X] T051 Review every new controller/service against FR-013 and FR-006: confirm no password/email/login surface exists anywhere in `HouseholdsController`/`HouseholdItemsController`, and confirm no network call is made from the Flutter client (`HouseholdRepository`, `InviteService`, `ShoppingHubClient`, `HouseholdSyncService`) while `HouseholdInfo.householdId` is unset

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies — can start immediately
- **Foundational (Phase 2)**: Depends on Setup — BLOCKS all user stories
- **User Story 1 (Phase 3)**: Depends on Foundational only
- **User Story 2 (Phase 4)**: Depends on Foundational only; independently testable, but reuses `HouseholdsController` (T020) as the natural home for `RedeemInvite` (T026) — no functional dependency on US1's invite actually having been generated by the *same* test run
- **User Story 3 (Phase 5)**: Depends on Foundational; needs *a* household/membership to exist to be meaningfully tested, so practically follows US1+US2, though its own code (hub scoping, mutation endpoints) has no code dependency on US1/US2 implementation details beyond T014/T009
- **User Story 4 (Phase 6)**: Depends on US3's `ShoppingHubClient` (T035) for its reconnect-triggered flush trigger (T041) and on `HouseholdItemsController` (T034) as its flush target
- **User Story 5 (Phase 7)**: Depends on US3's `HouseholdItemsController` (T034) and US4's flush path (T039) to have realistic concurrent-edit scenarios to harden against; T048 (upsert/unconditional idempotency) additionally depends on US4's T042 (already-deleted idempotency) as its narrower starting point
- **Polish (Phase 8)**: Depends on all five user stories being complete

### Within Each User Story

- Tests are written first and must fail before the corresponding implementation task
- Models before repositories before controllers/services
- Server-side sharing-metadata storage (Foundational) before anything that writes through it (US1, US2)
- Hub scoping (US3) before the sync service that relies on its reconnect signal (US4)

### Parallel Opportunities

- T002/T003 (Setup) in parallel
- T004/T005/T006/T007 (Foundational models, four different files) in parallel
- T018/T019 (US1 tests, two different files) in parallel
- T024/T025 (US2 tests, two different files) in parallel
- T030/T031/T032 (US3 tests, three different files) in parallel
- T037/T038 (US4 tests, two different files) in parallel
- T043/T044/T045 (US5 tests, two different files — T043 and T045 share `HouseholdItemsControllerTests.cs` so run sequentially against each other, but both can run alongside T044) in parallel
- T049/T050 (Polish) in parallel

---

## Parallel Example: User Story 3

```bash
# Launch all US3 test-writing tasks together (different files):
Task: "Write failing tests in tests/FoodManager.Api.Tests/ShoppingHubGroupScopingTests.cs"
Task: "Write failing tests in tests/FoodManager.Api.Tests/HouseholdItemsControllerTests.cs"
Task: "Write failing tests in src/FoodManager.Flutter/test/services/shopping_hub_client_test.dart"
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Complete Phase 1: Setup
2. Complete Phase 2: Foundational (blocks everything)
3. Complete Phase 3: User Story 1
4. **STOP and VALIDATE**: generate an invite from a local-only list and confirm a household + invite exist server-side and the code is displayed
5. This alone proves the promotion-to-server-authoritative mechanism works, even before anyone can join

### Incremental Delivery

1. Setup + Foundational â†’ sharing-metadata and per-household storage ready
2. Add User Story 1 â†’ validate independently â†’ list promotion works (MVP)
3. Add User Story 2 â†’ validate independently â†’ the join loop is complete, two devices share a household
4. Add User Story 3 â†’ validate independently â†’ live sync while both members are online
5. Add User Story 4 â†’ validate independently (airplane-mode test from quickstart.md) â†’ offline-durable sync
6. Add User Story 5 â†’ validate independently â†’ concurrent edits converge deterministically
7. Polish â†’ full-suite run + FR-006/FR-013 audit + quickstart.md end-to-end

---

## Notes

- [P] tasks touch different files and have no unmet dependency
- [Story] labels map every user-story-phase task back to spec.md for traceability
- Constitution Principle III is NON-NEGOTIABLE here: every implementation task has a preceding failing-test task — don't skip ahead to implementation. This includes new Flutter pages/widgets (T022/T023 `ShareListSheet`, T028/T029 `JoinHouseholdSheet`), which were originally missed in the first draft of this task list and added after `/speckit.analyze` flagged the gap (CON1) — no implementation task for a new page/widget should ever be added without a preceding widget-test task.
- T020's item/category-snapshot addition to `POST /households/invites` is a refinement to contracts/household-invites-api.md discovered during task breakdown, not a change to spec.md's requirements — flag it in code review since it's a real (if small) contract addition
- T045/T048 (delete-vs-edit upsert/unconditional idempotency) and the 5-digit code format (T006, T010, T011, T018) were added/revised after a `/speckit.clarify` session resolved two prior ambiguities (spec.md Clarifications, 2026-07-21) — see research.md §10–11 for the design rationale
- T014/T034's client-supplied-id capability (data-model.md "Id authority") and the T045/T046/T047 renumbering (Phase 7 tests/implementation now list in strict ID order matching file order) were added after a second `/speckit.analyze` pass found the id-authority gap and the out-of-order numbering (2026-07-22)
