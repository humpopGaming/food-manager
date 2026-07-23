---

description: "Task list for Multi List Functionality"
---

# Tasks: Multi List Functionality

**Input**: Design documents from `/specs/006-multi-list-functionality/`

**Prerequisites**: [plan.md](./plan.md), [spec.md](./spec.md), [research.md](./research.md), [data-model.md](./data-model.md), [contracts/household-list-sync.md](./contracts/household-list-sync.md), [quickstart.md](./quickstart.md)

**Tests**: Included throughout. Per constitution Principle III (Test-First, NON-NEGOTIABLE) and plan.md's Testing section, every new/changed service and page gets a test written before its implementation.

**Organization**: Tasks are grouped by user story (spec.md's seven, in priority order P1→P6) to enable independent implementation and testing of each story, after a shared Foundational phase that every story depends on.

**Revision note**: This revision folds in `/speckit.analyze` findings across two review passes. First pass: the "Share list" action's home/owner-gating (was missing entirely — a compile-breaking gap), the server's `InviteeLabel`-mandatory change now lands in the same phase as the client field that sends it (was split two phases apart), and Category deletion's cross-list reassignment is spelled out explicitly (was ambiguous) — see T025, T046, T057/T063–T064, and T008/T021. Second pass: the per-list Category *order* write path (persisting a drag-reorder within one list, as opposed to just displaying it) now has an explicit task and repository method — see T036/T042 — closing a gap where SC-006's persist-across-restart requirement had no named mechanism to satisfy it.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: Which user story this task belongs to (US1–US7)
- File paths are exact and relative to the repository root

## Path Conventions

- Client: `src/FoodManager.Flutter/lib/...`, tests in `src/FoodManager.Flutter/test/...`
- Server: `src/FoodManager.Api/...`, `src/FoodManager.Shared/...`, tests in `tests/FoodManager.Api.Tests/...`

---

## Phase 1: Setup

**Purpose**: Seed-asset changes needed before the new `lists.json`-backed data model can be exercised. No new dependency is introduced (research.md §3) — `pubspec.yaml`/`.csproj` files are otherwise unchanged.

- [X] T001 Add `src/FoodManager.Flutter/assets/data/lists.json` seed asset shaped `{"lists": [{"id", "name": "My List", "displayOrder": 0, "categoryOrder": [the 10 existing category ids from `categories.json`, in their current order], "items": [], "householdId": null, "ownerDeviceId": null, "createdAt", "updatedAt"}]}` (data-model.md §Client models) — the fresh-install default (FR-023) — and register it under `flutter: assets:` in `src/FoodManager.Flutter/pubspec.yaml`.
- [X] T002 [P] Update `src/FoodManager.Flutter/assets/data/household.json` to `{"deviceId": null}`, dropping `householdId` (data-model.md — `HouseholdInfo` becomes device-identity-only).
- [X] T003 [P] Remove the `displayOrder` field from every entry in `src/FoodManager.Flutter/assets/data/categories.json` (data-model.md — `Category` loses its global display order; order moves to each list's `categoryOrder`).

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: The single-list-per-device model is baked into nearly every layer today (research.md intro). This phase lifts the client and server data models to multi-list shape and re-points existing sharing plumbing (which currently reads a device-wide `householdId`) at a per-list one, so the app keeps compiling and behaving correctly for today's single-list case throughout the rewrite. No user-story-specific UI (Lists Home, rename, delete, duplicate, members drawer, leave, paste-UX) lands here — only the shared substrate those stories build on. **The device-wide "Share list" entry point is removed here (T025) and does not reappear until US2 (T046)** — this is intentional: sharing becomes a per-list action (FR-013) and there is no per-list UI to attach it to until `list_actions_sheet.dart` exists.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete.

### Tests for Foundational (write first, confirm they fail before implementing)

- [X] T004 [P] Unit tests for the `ShoppingList` model (`fromJson`/`toJson` round-trip, empty/whitespace name rejected) in `src/FoodManager.Flutter/test/models/shopping_list_test.dart` (new file).
- [X] T005 [P] Unit tests for the new `ListRepository` — `create`, `getAllOrdered`, `getById`, `saveOrder`, `appendCategoryToAllLists` — in `src/FoodManager.Flutter/test/list_repository_test.dart` (new file).
- [X] T006 [P] Unit tests for `list_migration.dart`'s two paths — legacy `shopping-list.json` present → wraps into one list named "Shopping List" (FR-009); absent → no-op, relying on the T001 seed asset for "My List" (FR-023) — in `src/FoodManager.Flutter/test/services/list_migration_test.dart` (new file).
- [X] T007 Update `src/FoodManager.Flutter/test/shopping_list_repository_test.dart` for the new list-scoped `ShoppingListRepository` constructor (a target list id/`ListRepository`, not its own `shopping-list.json`).
- [X] T008 Update `src/FoodManager.Flutter/test/category_repository_test.dart`: replace `getAllOrdered`-sorts-by-displayOrder coverage with `getAll()`-returns-unordered-global-set; add coverage that `add()` appends the new category's id to every existing list's `categoryOrder`; **add coverage that `delete()`'s Uncategorized-reassignment runs across every list returned by `ListRepository`, not only one — construct at least two lists in the test fixture and assert both get reassigned** (FR-017, closes the cross-list-reassignment gap flagged in analysis).
- [X] T009 [P] Update `src/FoodManager.Flutter/test/services/household_repository_test.dart` to drop all `householdId` coverage — device-identity (`deviceId`) only.
- [X] T010 Update `src/FoodManager.Flutter/test/services/invite_service_test.dart` for list-scoped `generateInvite(listId, ...)` / `redeemInvite(code)` (redemption now creates and appends a new list rather than replacing local state).
- [X] T011 Update `src/FoodManager.Flutter/test/services/household_sync_service_test.dart`: enqueue methods take an explicit `householdId` parameter instead of reading it from `HouseholdInfo`.
- [X] T012 Update `src/FoodManager.Flutter/test/services/shopping_hub_client_test.dart` for a per-list connect/disconnect lifecycle (no more device-wide eager-connect-at-launch).
- [X] T013 [P] Server tests for the `Household`/`Invite`/`Membership` schema additions and the new `IMembershipRepository`/`IInviteRepository` members (label persistence, `GetAllForHouseholdAsync` returns all members, `DeleteAsync` is idempotent) in `tests/FoodManager.Api.Tests/SqliteMembershipRepositoryTests.cs` and `tests/FoodManager.Api.Tests/SqliteInviteRepositoryTests.cs`.

### Implementation for Foundational

- [X] T014 [P] Create the `ShoppingList` model in `src/FoodManager.Flutter/lib/models/shopping_list.dart`: `id`, `name`, `displayOrder`, `categoryOrder (List<String>)`, `items (List<ShoppingItem>)`, `householdId (String?)`, `ownerDeviceId (String?)`, `createdAt`, `updatedAt`; `fromJson`/`toJson`; a name-validation helper rejecting empty/whitespace-only after `trim()` (data-model.md, FR-005).
- [X] T015 [P] Remove the `displayOrder` field (constructor, `fromJson`, `toJson`) from `Category` in `src/FoodManager.Flutter/lib/models/category.dart`.
- [X] T016 [P] Remove the `householdId` field from `HouseholdInfo` in `src/FoodManager.Flutter/lib/models/household_info.dart`, leaving only `deviceId`.
- [X] T017 [P] Add `typeListRename`/`typeListDelete` string constants to `src/FoodManager.Flutter/lib/services/household_sync_service.dart` alongside the existing `typeAdd`/`typeUpdate`/`typeDelete` (data-model.md — Outbox Entry, two new mutation types; the enqueue methods that use them are added in US3, T058).
- [X] T018 Create `ListRepository` in `src/FoodManager.Flutter/lib/services/list_repository.dart`, backed by `lists.json` (`{"lists": [...]}` via `JsonStore`): `getAllOrdered()`, `getById(id)`, `create(name)` (rejects empty/whitespace, assigns fresh id/`displayOrder`/timestamps, empty `categoryOrder`/`items`), `saveOrder(orderedIds)` (persists each **list's own** `displayOrder` on Lists Home after a drag reorder — not to be confused with a list's internal `categoryOrder`, whose own write path is `setCategoryOrder`, added in US1's T042), `appendCategoryToAllLists(categoryId)` (Edge Case: a newly created global category is appended to the end of every existing list's `categoryOrder`), and `setHouseholdId(listId, householdId, ownerDeviceId)` (research.md §1/§2/§4).
- [X] T019 Create `list_migration.dart` (`src/FoodManager.Flutter/lib/services/list_migration.dart`) implementing the one-time, idempotent startup migration (research.md §6): guarded by "does `lists.json` already exist?" — if not and legacy `shopping-list.json` exists, wrap its items plus the current global category order into one new list named "Shopping List" (FR-009); if not and no legacy file exists either, do nothing (T001's seed asset already provides the "My List" fresh-install default, FR-023).
- [X] T020 Rewrite `ShoppingListRepository` (`src/FoodManager.Flutter/lib/services/shopping_list_repository.dart`) to operate on a given list's nested `items` inside `lists.json` via `ListRepository`, dropping its private `shopping-list.json`-backed `JsonStore`; constructor takes the target list id and a `ListRepository`. Keep all existing method signatures/behavior (`getAll`, `add`, `update`, `delete`, `applyRemote`, `applyRemoteDelete`, `saveAll`, `reassignCategory`, `deletePurchased`) — they now read/write through to that one list's slice of `lists.json`.
- [X] T021 Update `CategoryRepository` (`src/FoodManager.Flutter/lib/services/category_repository.dart`): rename `getAllOrdered()` → `getAll()` (global set, no sort — identity only, FR-011); `add()` also calls `ListRepository.appendCategoryToAllLists(id)` after insert. **Constructor now depends on `ListRepository` only, dropping the single-list `ShoppingListRepository` dependency it has today** — `delete(id)`'s Uncategorized-reassignment and `rename(id, name)`'s downstream effects must iterate every list from `ListRepository.getAllOrdered()`, reassigning that category's items to `kUncategorizedId` (or applying the rename) within each list's own nested `items`, not just one previously-injected list (FR-017, Edge Case: "the change applies to every list, not just the one it was opened from").
- [X] T022 Update `HouseholdRepository` (`src/FoodManager.Flutter/lib/services/household_repository.dart`): remove `setHouseholdId` and the `householdId` field from `read()` — it now only creates/reads `deviceId`.
- [X] T023 Update `InviteService` (`src/FoodManager.Flutter/lib/services/invite_service.dart`): `generateInvite()` takes a `listId`, reads that specific `ShoppingList` (via `ListRepository`) for its items plus the global category set/order to seed a new household when it has none yet, and calls `ListRepository.setHouseholdId(listId, ...)` instead of the removed `HouseholdRepository.setHouseholdId`; `redeemInvite(code)` creates a **new** `ShoppingList` from the response (name, items, categories) via `ListRepository`, appending it to Lists Home instead of replacing all local state (research.md §6 correction — per-list join is additive, not destructive).
- [X] T024 Update `join_household_sheet.dart` (`src/FoodManager.Flutter/lib/pages/join_household_sheet.dart`): replace the "Replace this device's list?" destructive-confirmation dialog/copy, since redemption now adds a new list rather than overwriting existing ones.
- [X] T025 Remove the existing device-wide "Share list" row from `SettingsPage`'s SHARING section (`src/FoodManager.Flutter/lib/pages/settings_page.dart`) — it is the only remaining caller of the old zero-argument `InviteService.generateInvite()` (now `generateInvite(listId, ...)` per T023) and has no single list to target once multiple lists exist. Sharing gets its new home in `list_actions_sheet.dart` starting in US2 (T046); Settings keeps its "Join via code" row as-is until US7 (T089) relocates it under "Shared lists". *(This task exists because `/speckit.analyze` found T023's signature change otherwise breaks compilation with no task fixing the call site — see the Revision note above.)*
- [X] T026 Update `HouseholdSyncService` (`src/FoodManager.Flutter/lib/services/household_sync_service.dart`): `enqueueAdd`/`enqueueUpdate`/`enqueueDelete` take an explicit `householdId` parameter (supplied by the caller's list context) instead of reading it from `HouseholdRepository`.
- [X] T027 Update `ShoppingHubClient` (`src/FoodManager.Flutter/lib/services/shopping_hub_client.dart`) and `AppServices` (`src/FoodManager.Flutter/lib/services/app_services.dart`): connect the hub when a shared list's page opens (keyed by that list's `householdId`/this device's `deviceId`) and disconnect when it's popped, replacing the old device-wide `startHubIfShared()` eager-connect-at-launch flow; thread `onLocalAdd`/`onLocalUpdate`/`onLocalDelete` through to `HouseholdSyncService` with the opened list's `householdId`.
- [X] T028 Update `ShoppingListPage`/`CategoryManagementPage` constructors (`src/FoodManager.Flutter/lib/pages/shopping_list_page.dart`, `src/FoodManager.Flutter/lib/pages/category_management_page.dart`) to accept the `ShoppingList` they're displaying (instead of implicitly operating on "the" list), sourcing their item/category repositories from it.
- [X] T029 Wire `list_migration.dart` to run once at startup, before any page reads `lists.json` (`src/FoodManager.Flutter/lib/main.dart`, `src/FoodManager.Flutter/lib/services/app_services.dart`).
- [X] T030 [P] Add `Name` and `OwnerDeviceId` columns to `Household` in `src/FoodManager.Shared/Models/Household.cs` (data-model.md).
- [X] T031 [P] Add a `Label` column to `Invite` (`src/FoodManager.Shared/Models/Invite.cs`) and to `Membership` (`src/FoodManager.Shared/Models/Membership.cs`) (data-model.md).
- [X] T032 Extend `IMembershipRepository`/`SqliteMembershipRepository` (`src/FoodManager.Api/Services/IMembershipRepository.cs`, `src/FoodManager.Api/Services/SqliteMembershipRepository.cs`): `CreateAsync` gains a `label` parameter; add `GetAllForHouseholdAsync(Guid householdId)` and `DeleteAsync(Guid householdId, string deviceId)` (idempotent — no error if already gone).
- [X] T033 Extend `IInviteRepository`/`SqliteInviteRepository` (`src/FoodManager.Api/Services/IInviteRepository.cs`, `src/FoodManager.Api/Services/SqliteInviteRepository.cs`): `GenerateAsync` gains a `label` parameter, persisted on `Invite.Label`.

**Checkpoint**: App compiles and behaves exactly as before (single implicit list, migrated once) on the new `lists.json`-backed model; server schema is ready. There is, by design, no "Share list" UI anywhere at this checkpoint (T025) — that reappears in US2. User story implementation can now begin.

---

## Phase 3: User Story 1 - Create and switch between multiple lists (Priority: P1) 🎯 MVP

**Goal**: A new Lists Home screen — the app's entry point, replacing the fixed 3-tab shell — lets a user create named lists, switch between them with each independently scoped, reorder them by press-hold-drag, and get a bounded swipe "tease" that never deletes/completes anything. This is also where each list's own `categoryOrder` becomes both readable (display) and writable (persisting a per-list category reorder) — the two halves of FR-012/SC-006.

**Independent Test**: Create a second list, add items to it, switch back to the first list, confirm the first list's items are unchanged and the second list's items don't appear on it.

### Tests for User Story 1

- [X] T034 [P] [US1] Widget tests for `ListsHomePage` — create, list, single-tap opens, press-hold-then-drag reorder persists, swipe tease always reverts and never deletes/completes — in `src/FoodManager.Flutter/test/pages/lists_home_page_test.dart` (new file).
- [X] T035 [P] [US1] Widget tests for `ShoppingListPage` constructed against a specific `ShoppingList` — items/categories/strike-through scoped to that list only — in `src/FoodManager.Flutter/test/pages/shopping_list_page_test.dart` (new file).
- [X] T036 [P] [US1] Unit test for `ListRepository.setCategoryOrder(listId, orderedIds)` — persists a full replacement of one list's `categoryOrder`, and a second list's own order is unaffected — in `src/FoodManager.Flutter/test/list_repository_test.dart`. *(Closes the analyze-report gap: this is the write-path counterpart to `getAllOrdered`/`getById`'s read path, and the mechanism SC-006's persist-across-restart claim depends on.)*

### Implementation for User Story 1

- [X] T037 [US1] Create `ListsHomePage` (`src/FoodManager.Flutter/lib/pages/lists_home_page.dart`): lists all `ShoppingList`s via `ListRepository.getAllOrdered()`; an "Add a list" input creating a new list (FR-001); single-tap pushes `ShoppingListPage` for that list (FR-003); press-and-hold-then-drag reorder (mirroring the existing `ReorderableDelayedDragStartListener` pattern in `category_management_page.dart`) persisting via `ListRepository.saveOrder` (FR-015, Acceptance Scenario 5); a bounded, always-reverting swipe tease that never triggers delete/complete/any action (Acceptance Scenario 6); the zero-lists empty state (FR-007) inviting the user to add a list.
- [X] T038 [US1] Rewrite `main.dart`'s `_AppShell` (`src/FoodManager.Flutter/lib/main.dart`): replace the `IndexedStack` + bottom `NavigationBar` with a `Navigator`-rooted stack starting at `ListsHomePage`, pushing `ShoppingListPage`/`CategoryManagementPage` from there (FR-014) — remove the 3-tab widget tree entirely.
- [X] T039 [US1] Add a context-menu (`PopupMenuButton`) "Settings" entry to `ListsHomePage`'s app bar, pushing `SettingsPage` (FR-014's "reachable from every screen... via a context menu", SC-007).
- [X] T040 [US1] Update `ShoppingListPage`'s top app bar (`src/FoodManager.Flutter/lib/pages/shopping_list_page.dart`) to show the active list's `name` as the title (FR-010) and add a context-menu with "Manage categories" (→ `CategoryManagementPage`) and "Settings" entries (owner/non-owner gating and Delete/Share/Leave land in US2/US3/US5/US6 — there is no ownership concept yet).
- [X] T041 [US1] Wire each list's own `categoryOrder` into `ShoppingListPage`/`CategoryManagementPage`'s category grouping and display order (a category not yet present in a list's `categoryOrder` sorts to the end, Edge Case), replacing the removed flat `Category.displayOrder` sort — the read/display half of per-list ordering.
- [X] T042 [US1] Add `setCategoryOrder(listId, orderedIds)` to `ListRepository` (`src/FoodManager.Flutter/lib/services/list_repository.dart`), persisting a full replacement of that one list's `categoryOrder`; update `CategoryManagementPage`'s existing drag-reorder handler (`_handleReorder`, which today calls the now-removed `CategoryRepository.reorder(...)`) to call `ListRepository.setCategoryOrder` against the `ShoppingList` it was constructed with (T028) instead — the write half of per-list ordering, making T041's display order actually persist across restarts (FR-012, SC-006).

**Checkpoint**: User Story 1 is fully functional and independently testable — multiple lists, switching, reordering (both lists themselves and each list's own category order), no bottom tabs.

---

## Phase 4: User Story 2 - Rename a list (Priority: P2)

**Goal**: Give lists clear, distinguishable names via a double-tap actions sheet. This phase also creates `list_actions_sheet.dart` itself, so it's the natural place for the relocated (Foundational removed, T025) "Share list" trigger to reappear — unconditionally for now, since ownership doesn't exist until US3 gates it (T057).

**Independent Test**: Double-tap a list on Lists Home to open its actions sheet, rename it, confirm the new name displays everywhere.

### Tests for User Story 2

- [X] T043 [P] [US2] Widget tests for the new `list_actions_sheet.dart`: rename flow (valid name accepted; empty/whitespace rejected, previous name kept), and that a "Share list" entry is present and opens `share_list_sheet.dart` for this list — in `src/FoodManager.Flutter/test/pages/list_actions_sheet_test.dart` (new file).
- [X] T044 [P] [US2] Unit test for `ListRepository.rename` (rejects empty/whitespace, persists trimmed name, bumps `updatedAt`) in `src/FoodManager.Flutter/test/list_repository_test.dart`.

### Implementation for User Story 2

- [X] T045 [US2] Add `rename(listId, name)` to `ListRepository` (`src/FoodManager.Flutter/lib/services/list_repository.dart`): rejects empty/whitespace-only after `trim()` (FR-005), bumps `updatedAt`.
- [X] T046 [US2] Create `list_actions_sheet.dart` (`src/FoodManager.Flutter/lib/pages/list_actions_sheet.dart`): double-tap bottom sheet with an editable, pre-filled name field wired to `ListRepository.rename` (Acceptance Scenarios 1–2); wire `ListsHomePage`'s double-tap gesture (mirroring the existing single/double-tap timer pattern in `shopping_list_page.dart`) to open it. **Also add a "Share list" entry here, invoking `share_list_sheet.dart` for this specific list's id via `InviteService.generateInvite(listId, ...)`** — this is the relocated trigger Foundational's T025 removed from Settings (plan.md, FR-013); it is unconditional for every list at this point since list ownership doesn't exist yet (US3 gates it owner-only, T057).
- [X] T047 [US2] Reload from `ListRepository` after the sheet closes so the renamed list's `name` updates everywhere it's shown (`ListsHomePage` row, `ShoppingListPage` app bar title).

**Checkpoint**: User Stories 1 and 2 both work independently. Sharing a list is possible again (via `list_actions_sheet.dart`), unconditionally for any list — US3 introduces ownership and gates it.

---

## Phase 5: User Story 3 - Delete a list (Priority: P3)

**Goal**: Delete a list (with confirmation + undo, and an empty-state when the last one goes), including owner-gated delete and sync for a shared list — and, since this is where list ownership is introduced, owner-gating "Share list" too and requiring the owner to label each invite up front (FR-029), so that requirement lands in the same phase as the server change that makes it mandatory.

**Independent Test**: Create a second list, delete it (from Lists Home or from within the list), confirm it and its items no longer appear while the remaining list(s) are unaffected.

### Tests for User Story 3

- [X] T048 [P] [US3] Widget tests for delete confirmation + undo + zero-lists empty state in `src/FoodManager.Flutter/test/pages/list_actions_sheet_test.dart`.
- [X] T049 [P] [US3] Unit tests for `ListRepository.delete`/`applyRemoteDelete` in `src/FoodManager.Flutter/test/list_repository_test.dart`.
- [X] T050 [P] [US3] `HouseholdsController` tests for `PATCH /households/{id}` (any member may rename) and owner-gated `DELETE /households/{id}` (403 non-owner, idempotent 204 for owner/already-gone) in `tests/FoodManager.Api.Tests/HouseholdsControllerTests.cs`.
- [X] T051 [P] [US3] `ShoppingHub` broadcast tests for `NotifyListRenamed`/`NotifyListDeleted` in `tests/FoodManager.Api.Tests/ShoppingHubGroupScopingTests.cs`.
- [X] T052 [P] [US3] Widget tests for the required "Generate code for: ___" name field on `share_list_sheet.dart` (empty rejected, FR-029) in `src/FoodManager.Flutter/test/pages/share_list_sheet_test.dart`. *(Deliberately placed in this phase, not US5 — see the Revision note: this must land alongside T063/T064's server change that makes the field mandatory, or sharing breaks between phases.)*
- [X] T053 [P] [US3] Widget tests confirming "Delete list" and "Share list" in `list_actions_sheet.dart`/`ShoppingListPage`'s context menu become owner-only once a list has an `ownerDeviceId` that isn't this device's own (a non-owner sees neither yet — "Leave list" arrives in US6, "Manage categories" gating in US5).

### Implementation for User Story 3

- [X] T054 [US3] Add `delete(listId)` and `applyRemoteDelete(householdId)` to `ListRepository` (`src/FoodManager.Flutter/lib/services/list_repository.dart`): permanently removes the list and its items; the remote variant is used by the `ListDeleted` SignalR handler.
- [X] T055 [US3] Add "Delete list" to `list_actions_sheet.dart` and to `ShoppingListPage`'s context menu (FR-016/FR-018): confirmation dialog before removal, brief undo toast/timer mirroring `shopping_list_page.dart`'s existing item-undo pattern (`_pendingUndoItem`/`_undoTimer`/`_undoCountdownController`); returns to `ListsHomePage` if the deleted list was open.
- [X] T056 [US3] `ListsHomePage` zero-lists empty state (FR-007): when the last list is deleted, show an empty-state message distinct in wording from (but consistent in tone/placement with) the existing "Nothing to grab" per-list empty state; the "Add a list" control remains present.
- [X] T057 [US3] Gate both "Delete list" (FR-020) and "Share list" (FR-035) in `list_actions_sheet.dart`/`ShoppingListPage`'s context menu to owner-only using `ShoppingList.ownerDeviceId == null || ownerDeviceId == own deviceId` — hide both for a list shared with this device by someone else (full "Leave list" swap lands in US6; "Manage categories" gating lands in US5, reusing this same check).
- [X] T058 [US3] Add `enqueueRename(householdId, name)` and `enqueueDelete(householdId)` methods to `HouseholdSyncService` (`src/FoodManager.Flutter/lib/services/household_sync_service.dart`), alongside the existing `enqueueAdd`/`enqueueUpdate`/`enqueueDelete`; wire `list-rename`/`list-delete` handling into `flush()`/`_send()`: `list-rename` → `PATCH /households/{householdId}` `{deviceId, name}`; `list-delete` → `DELETE /households/{householdId}?deviceId={deviceId}` (only ever enqueued by the owning device, contracts §6); wire `ListRepository.rename`/`delete` to call these two new methods when the list is shared. *(Implemented as `enqueueListDelete` since Dart has no method overloading and `enqueueDelete(householdId, itemId)` already existed for items — see method doc comment.)*
- [X] T059 [US3] Add `ListRenamed`/`ListDeleted` handlers to `ShoppingHubClient` (`src/FoodManager.Flutter/lib/services/shopping_hub_client.dart`): apply via `ListRepository.applyRemoteRename`/`applyRemoteDelete`; navigate back to `ListsHomePage` if the deleted list was the one open (contracts §5).
- [X] T060 [US3] Add `PATCH /households/{householdId}` to `HouseholdsController.cs`: any member may rename (400 missing deviceId/name, 403 non-member, updates `Household.Name` + `UpdatedAt`, broadcasts `ListRenamed`, `200 OK`) per contracts §2.
- [X] T061 [US3] Add owner-gated `DELETE /households/{householdId}?deviceId={deviceId}` to `HouseholdsController.cs`: 400 missing deviceId, 403 if `deviceId != OwnerDeviceId`, idempotent 204 (also for already-gone), deletes the household's data directory and all `Membership` rows, broadcasts `ListDeleted` per contracts §3.
- [X] T062 [US3] Add `NotifyListRenamed`/`NotifyListDeleted` to `ShoppingHub.cs` (contracts §4).
- [X] T063 [US3] Update `GenerateInviteRequest`/`RedeemInviteResponse` (`src/FoodManager.Api/Controllers/HouseholdsController.cs`): `Name` (required on new-household creation) sets `Household.Name` and `Household.OwnerDeviceId = DeviceId` at creation; `InviteeLabel` (always required, on both create and re-invite branches) sets `Invite.Label`; `RedeemInviteResponse` gains `Name` so a joining device can name its new list immediately (contracts §1).
- [X] T064 [US3] Add the required "Generate code for: ___" name field to `share_list_sheet.dart` (`src/FoodManager.Flutter/lib/pages/share_list_sheet.dart`), rejecting empty input (FR-029) — sent as `InviteeLabel` on the same call that `T046`'s "Share list" entry already makes to `InviteService.generateInvite(listId, ...)`, which now also takes the label. *(Landing this together with T063 is the fix for the analyze-report sequencing gap — the server requires this field starting now, and the client must send it starting now too, not two phases later.)*
- [X] T065 [US3] Update `InviteService.generateInvite(listId, inviteeLabel)` (client) to send the shared list's current `name` plus `inviteeLabel`, and persist the returned owner identity onto `ShoppingList.ownerDeviceId`; update `redeemInvite()` to name the newly created list from the response's `Name`.

**Checkpoint**: User Stories 1–3 independently functional; a shared list's owner can delete it and have the deletion propagate to other household members; sharing a list now requires (and the UI now provides) an invitee label on every invite.

---

## Phase 6: User Story 4 - Duplicate a list (Priority: P4)

**Goal**: Duplicate an existing list (whole / unpurchased / purchased / empty), always as a fresh, local-only, independently editable list.

**Independent Test**: Duplicate an existing list in each mode and confirm the resulting list's items match what that mode promises, independently of the source list.

### Tests for User Story 4

- [X] T066 [P] [US4] Unit tests for `ListRepository.duplicate` — all four modes, fresh ids on the list and its items, `householdId`/`ownerDeviceId` never copied, editing one list doesn't affect the other — in `src/FoodManager.Flutter/test/list_repository_test.dart`.
- [X] T067 [P] [US4] Widget tests for `duplicate_list_sheet.dart`'s mode picker. *(Implemented as coverage within `src/FoodManager.Flutter/test/pages/list_actions_sheet_test.dart` rather than a separate `duplicate_list_sheet_test.dart` — it's exercised end-to-end from the "Duplicate list" action, including the back-arrow-cancels case.)*

### Implementation for User Story 4

- [X] T068 [US4] Add `duplicate(listId, mode)` to `ListRepository` (`src/FoodManager.Flutter/lib/services/list_repository.dart`): copies `name + " copy"`, the full `categoryOrder`, and `items` filtered by mode (whole/unpurchased/purchased/empty), assigning fresh ids to the new list and every copied item; `householdId`/`ownerDeviceId` always null on the duplicate regardless of the source's sharing state (FR-019, research.md §7).
- [X] T069 [US4] Create `duplicate_list_sheet.dart` (`src/FoodManager.Flutter/lib/pages/duplicate_list_sheet.dart`) — the mode picker — wired from `list_actions_sheet.dart`'s "Duplicate" action.

**Checkpoint**: User Stories 1–4 independently functional.

---

## Phase 7: User Story 5 - See who a list is shared with, and remove someone (Priority: P5)

**Goal**: An owner can tell which lists are shared, see who has access via a members drawer, and revoke a specific member's access; a non-owner sees only a non-interactive "shared with me" badge.

**Independent Test**: Share a list with a second device; confirm the owner's device shows a tappable share icon and members drawer, and the non-owner device shows a distinct, non-interactive "shared by" badge with no drawer access anywhere.

### Tests for User Story 5

- [ ] T070 [P] [US5] `HouseholdsController` tests for owner-only `GET /households/{id}/members` (403 non-owner, 200 with member list) in `tests/FoodManager.Api.Tests/HouseholdsControllerTests.cs`.
- [ ] T071 [P] [US5] `HouseholdsController` tests for the owner-removes-someone-else branch of `DELETE /households/{id}/members/{targetDeviceId}` (403 for non-owner removing others, 403 for owner removing self, idempotent 204) in `tests/FoodManager.Api.Tests/HouseholdsControllerTests.cs`.
- [ ] T072 [P] [US5] `ShoppingHub` broadcast test for `NotifyMemberRemoved` in `tests/FoodManager.Api.Tests/ShoppingHubGroupScopingTests.cs`.
- [ ] T073 [P] [US5] Widget tests for `members_drawer.dart` — owner-only rendering, remove control on every non-self row, confirmation before removal, "(You)"/"(Owner)" for the viewer's own row — in `src/FoodManager.Flutter/test/pages/members_drawer_test.dart` (new file).
- [ ] T074 [P] [US5] Widget tests for the two distinct `ListsHomePage` badges (owned-and-shared tappable icon vs. shared-with-me non-interactive badge) in `src/FoodManager.Flutter/test/pages/lists_home_page_test.dart`.

### Implementation for User Story 5

- [ ] T075 [US5] Add owner-only `GET /households/{householdId}/members?deviceId={deviceId}` to `HouseholdsController.cs`: 400 missing deviceId, 403 non-owner, `200 OK` with a `HouseholdMemberDto(DeviceId, Label, IsOwner)` list (contracts §3b).
- [ ] T076 [US5] Add `DELETE /households/{householdId}/members/{targetDeviceId}?deviceId={deviceId}` to `HouseholdsController.cs` — owner-removes-someone-else branch only for now (self-leave branch added in US6): 403 for any other combination, idempotent 204, deletes the `Membership` row, broadcasts `MemberRemoved` (contracts §3b).
- [ ] T077 [US5] Add `NotifyMemberRemoved` to `ShoppingHub.cs`.
- [ ] T078 [US5] Add a `MemberRemoved` handler to `ShoppingHubClient`: if the removed `deviceId` matches this device's own, behave like the `ListDeleted` handler for that list (FR-028); otherwise drop that member's row from an open members drawer.
- [ ] T079 [US5] Add member-listing/removal calls to the client (e.g. new methods on `InviteService` or a small new `src/FoodManager.Flutter/lib/services/membership_client.dart`) for `GET /households/{householdId}/members` and `DELETE /households/{householdId}/members/{targetDeviceId}`.
- [ ] T080 [US5] Create `members_drawer.dart` (`src/FoodManager.Flutter/lib/pages/members_drawer.dart`): owner-only; lists members by `Label` (or "(You)"/"(Owner)" for the viewer's own row); a remove control per non-self row behind a confirmation pop-up (FR-026/FR-027).
- [ ] T081 [US5] Add a tappable "Shared" indicator to `ShoppingListPage`'s top nav (owner-only, opens `members_drawer.dart`) per FR-025.
- [ ] T082 [US5] Add the two distinct `ListsHomePage` row badges (FR-024 owned-and-shared tappable icon vs. FR-031 shared-with-me non-interactive badge), driven by comparing `ShoppingList.ownerDeviceId` to this device's own `deviceId`.
- [ ] T083 [US5] Gate `ShoppingListPage`'s "Manage categories" context-menu entry to owner-only (FR-032), reusing the same ownership check `T057` introduced for "Delete list"/"Share list" — a list shared with the user by someone else no longer offers it.

**Checkpoint**: User Stories 1–5 independently functional.

---

## Phase 8: User Story 6 - Leave a shared list you don't own (Priority: P6)

**Goal**: A non-owner can remove a shared list from their own device without affecting the owner or other members.

**Independent Test**: Join a shared list on a second device, leave it, and confirm it disappears only from that device while the owner and any other members are unaffected.

### Tests for User Story 6

- [ ] T084 [P] [US6] `HouseholdsController` test for the self-leave authorization branch on `DELETE /households/{id}/members/{targetDeviceId}` (allowed when `deviceId == targetDeviceId != OwnerDeviceId`) in `tests/FoodManager.Api.Tests/HouseholdsControllerTests.cs`.
- [ ] T085 [P] [US6] Widget tests for "Leave list" in `ShoppingListPage`'s context menu and `list_actions_sheet.dart` for a non-owned list (confirmation copy, removes only from this device) in `src/FoodManager.Flutter/test/pages/list_actions_sheet_test.dart`.

### Implementation for User Story 6

- [ ] T086 [US6] Add the self-leave authorization branch to the existing `DELETE /households/{householdId}/members/{targetDeviceId}` endpoint (`HouseholdsController.cs`) per contracts §3b.
- [ ] T087 [US6] Add "Leave list" to `ShoppingListPage`'s context menu and `list_actions_sheet.dart`, offered instead of "Delete list"/"Share list"/"Manage categories" for a list this device doesn't own (FR-016/FR-033), with its own confirmation copy ("You'll lose access to this shared list"); on confirm, call the remove-member endpoint with `targetDeviceId == own deviceId` and remove the list locally only (FR-034).

**Checkpoint**: User Stories 1–6 independently functional.

---

## Phase 9: User Story 7 - Join a shared list using a pasted code (Priority: P6)

**Goal**: Redeem a 5-digit share code by pasting it once, from a dedicated "Shared lists" section in Settings.

**Independent Test**: Open Settings, find "Accept shared list," and confirm both typing and pasting a 5-digit code work.

### Tests for User Story 7

- [ ] T088 [P] [US7] Widget tests for the 5-box code entry — paste distributes across boxes (stripping non-digits, truncating to 5, focusing the last box), typed-digit auto-advance, backspace-on-empty-box moves back and clears, submitting with fewer than 5 digits shows an inline error — in `src/FoodManager.Flutter/test/pages/join_household_sheet_test.dart`.

### Implementation for User Story 7

- [ ] T089 [US7] Add a "Shared lists" section with an "Accept shared list" entry to `SettingsPage` (`src/FoodManager.Flutter/lib/pages/settings_page.dart`) (FR-036), replacing the existing "Join via code" entry's location.
- [ ] T090 [US7] Rework `join_household_sheet.dart`'s single `TextField` into 5 individual single-digit boxes: pasting on any box strips non-digit characters, distributes the first 5 digits across all boxes from index 0, and focuses the last filled box; typing a digit auto-advances focus to the next box; backspace on an empty box moves focus to and clears the previous box; submitting with fewer than 5 digits filled shows an inline validation error rather than submitting (FR-036).

**Checkpoint**: All seven user stories independently functional.

---

## Phase 10: Polish & Cross-Cutting Concerns

- [ ] T091 [P] Update `CONTEXT.md`'s "There is only ever one list per device" statement to reflect multi-list reality (spec Assumptions — flagged there as follow-up housekeeping, not a functional requirement).
- [ ] T092 [P] Regression pass: with every list unshared and network disabled at the OS level, exercise create/switch/rename/reorder/delete/duplicate lists plus item/category operations per list — confirm full functionality and zero attempted network calls (constitution Principle IV; quickstart.md "Regression check").
- [ ] T093 Run `specs/006-multi-list-functionality/quickstart.md` end-to-end on the `FoodManager_API35` emulator (plus a second device/emulator for the sharing-specific stories) against a locally-run `FoodManager.Api`.
- [ ] T094 [P] `flutter analyze` clean pass across all new/changed Flutter files; `dotnet build FoodManager.slnx -c Release` clean build.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies — can start immediately.
- **Foundational (Phase 2)**: Depends on Setup (T001's seed asset) — BLOCKS all user stories. This phase touches shared files (`ListRepository`, `ShoppingListRepository`, `CategoryRepository`, `HouseholdRepository`, `InviteService`, `HouseholdSyncService`, `ShoppingHubClient`, `AppServices`) that every later story also edits, so it must land as one coherent, compiling unit before story work starts. It deliberately removes the device-wide "Share list" UI (T025) without replacing it yet — see US2.
- **User Stories (Phase 3–9)**: All depend on Foundational completion. They are listed and must be executed in priority order (P1 → P2 → P3 → P4 → P5 → P6 → P6) because later stories build directly on earlier ones — this is stricter than a typical independent-stories layout, and worth calling out explicitly:
  - US1 adds both halves of per-list category ordering (T041 read, T042 write) — later stories don't touch this again.
  - US2 creates `list_actions_sheet.dart` and is also where "Share list" reappears (unconditionally) after Foundational removed it — US3, US4, US5, US6 all add more entries/gating to that same sheet, so US2 must land first.
  - US3 introduces the owner/`ownerDeviceId` concept, gates "Delete list" *and* "Share list" on it, makes `InviteeLabel` mandatory server-side, and adds the client field that sends it in the same phase (closing the sequencing gap the previous revision had) — US5's members drawer and US6's leave flow both extend the endpoint US3 creates.
  - US7 is the most independent of the three P6-and-below stories — it only touches `join_household_sheet.dart`/`settings_page.dart` and has no server dependency beyond what Foundational already established.
- **Polish (Phase 10)**: Depends on all seven user stories being complete.

### Within Each Phase

- Tests are written and confirmed failing before their corresponding implementation task.
- Models before services; services before pages; client and server work for the same story can proceed in parallel (different codebases) once that story's shared design (contracts doc) is fixed.

### Parallel Opportunities

- All `[P]`-marked Setup tasks (T002–T003) can run together.
- Within Foundational, the test tasks (T004–T013) marked `[P]` can run together; among implementation tasks, the model tasks (T014–T017) and the two server schema tasks (T030–T031) marked `[P]` can run together, but most Foundational implementation tasks touch shared files sequentially (T018 → T020/T021 → T023 → T025 → T026/T027 → T028).
- Once Foundational is complete, US1 must land first (it creates `ListsHomePage`, the `Navigator` rewrite, the per-list page constructors, and both halves of per-list category ordering that every later story's UI depends on). US2 must land next (it creates `list_actions_sheet.dart`). After that, US3 is the next hard gate (ownership + mandatory invitee label). US4 can run in parallel with US3 once US2 is done, since duplication doesn't touch ownership. US5 and (independently) US7 can be parallelized across developers once US3 lands; US6 shares one server endpoint with US5 (coordinate T076/T086).

---

## Parallel Example: Foundational Tests

```bash
# Launch independent Foundational test-writing tasks together:
Task: "Unit tests for the ShoppingList model in test/models/shopping_list_test.dart"
Task: "Unit tests for the new ListRepository in test/list_repository_test.dart"
Task: "Unit tests for list_migration.dart's two paths in test/services/list_migration_test.dart"
Task: "Update test/services/household_repository_test.dart to drop householdId coverage"
Task: "Server tests for Household/Invite/Membership schema additions in tests/FoodManager.Api.Tests/"
```

## Parallel Example: User Story 5

```bash
# Launch independent User Story 5 test-writing tasks together:
Task: "HouseholdsController tests for GET /households/{id}/members"
Task: "HouseholdsController tests for owner-removes-someone-else branch"
Task: "ShoppingHub broadcast test for NotifyMemberRemoved"
Task: "Widget tests for members_drawer.dart"
Task: "Widget tests for the two distinct ListsHomePage badges"
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Complete Phase 1: Setup.
2. Complete Phase 2: Foundational (CRITICAL — blocks all stories; also the largest single phase, since it re-points existing sharing plumbing at a per-list model).
3. Complete Phase 3: User Story 1.
4. **STOP and VALIDATE**: run the fresh-install/upgrade-migration and User Story 1 sections of `quickstart.md` independently.
5. Deploy/demo if ready — a user can already create, switch, and reorder multiple lists, each with its own category order. (Sharing is intentionally unavailable at this exact point — see US2.)

### Incremental Delivery

1. Setup + Foundational → foundation ready (single-list behavior unchanged, multi-list-shaped underneath; no sharing UI).
2. Add User Story 1 → validate independently → MVP.
3. Add User Story 2 (rename; "Share list" reappears, unconditional) → validate independently.
4. Add User Story 3 (delete, ownership, mandatory invitee label, list-level sync) → validate independently — this is the pivot point where sharing becomes genuinely per-list and owner-gated.
5. Add User Story 4 (duplicate) → validate independently.
6. Add User Story 5 (members drawer/removal) → validate independently.
7. Add User Story 6 (leave) → validate independently.
8. Add User Story 7 (paste-friendly join UX) → validate independently.
9. Polish: housekeeping doc update, full offline regression pass, full quickstart run, lint/build.

### Parallel Team Strategy

With multiple developers, after Foundational:

- One developer takes US1 (it must land first), then US2 (must land second — it creates the sheet every later story extends).
- Once US2 lands, one developer takes US3 (the ownership/sync pivot) while another starts US4 (duplication, independent of ownership).
- Once US3 lands, US5/US6/US7 can proceed in parallel (coordinating the one server endpoint US5 and US6 share).

---

## Notes

- `[P]` tasks touch different files with no dependency on an incomplete task in the same phase.
- `[Story]` labels map each task to its user story for traceability; Setup/Foundational/Polish tasks carry no story label by design.
- Every new or changed service/page has a corresponding test task, per constitution Principle III — write it first and confirm it fails before implementing.
- Foundational is unusually large for this template because the existing single-list/device-wide-sharing model is woven through nearly every service (research.md's framing) — there is no smaller correct slice that still compiles.
- The "Share list" trigger deliberately moves in two steps (removed in Foundational T025, reappears unconditionally in US2 T046, gated owner-only in US3 T057) rather than landing fully-formed in one phase — this keeps every phase boundary a compiling, coherent state, which a single-phase placement could not do given `list_actions_sheet.dart` doesn't exist until US2 and ownership doesn't exist until US3.
- Per-list category ordering is similarly split into a read half (US1 T041, display) and a write half (US1 T042, persistence) rather than assuming one implies the other — they're both in US1 so the story stays a complete, independently-testable increment (per-list order round-trips through a restart, satisfying SC-006, entirely within this one phase).
- Commit after each task or logical group; stop at any checkpoint to validate that story independently.
- Avoid: vague tasks, same-file conflicts between "parallel" tasks, and starting a later user story's server work before Foundational's schema/repository changes (T030–T033) are in place.
