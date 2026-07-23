# Implementation Plan: Multi List Functionality

**Branch**: `006-multi-list-functionality` | **Date**: 2026-07-22 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/006-multi-list-functionality/spec.md`

## Summary

Replace the app's single implicit shopping list with named, independently switchable Shopping Lists. Users create, rename, delete, reorder, and duplicate lists from a new "Lists Home" screen that becomes the app's top-level entry point, replacing today's fixed three-tab bottom navigation (Shopping List / Categories / Settings) with a single navigational stack (Lists Home → an opened list → its Manage Categories screen), with Settings reached via a context menu. Categories stay a single set shared across all lists (unchanged identity/assignment), gaining only a per-list display-order. Sharing (from the existing 005-list-sharing feature) becomes a per-list action instead of a device-wide one, and gains a minimal list-ownership concept so only the sharing member can delete a shared list, with list rename/delete propagating to other household members as two new sync mutation types alongside the existing item-level ones.

## Technical Context

**Language/Version**: Dart (Flutter SDK ^3.3.0) for the client (`src/FoodManager.Flutter`); C# / .NET 10 for the server (`src/FoodManager.Api`, `src/FoodManager.Shared`)

**Primary Dependencies**: Flutter SDK, `signalr_netcore` (SignalR client), `onnxruntime` (on-device categorisation, unaffected by this feature), `path_provider`, `uuid`, `shared_preferences`, `package_info_plus` (client); ASP.NET Core, SignalR (`Microsoft.AspNetCore.SignalR`), `sqlite-net-pcl` (server). No new third-party dependency is introduced by this feature on either side.

**Storage**: JSON files on both client and server (unchanged mechanism — `JsonStore` on the client, per-household JSON directories on the server); SQLite (`sqlite-net-pcl`) for household/membership/invite records server-side, gaining one new column (`Household.OwnerDeviceId`) — no new database engine or ORM.

**Testing**: `flutter_test` (`src/FoodManager.Flutter/test`, unit + widget tests, mirroring `lib/`); xUnit (`tests/FoodManager.Api.Tests`) for server changes. Per constitution Principle III, tests are written before implementation for every new/changed service and page.

**Target Platform**: Android (client, unchanged — no `ios/` folder, no new platform work); ASP.NET Core server (unchanged hosting model)

**Project Type**: Mobile app (Flutter, Android-only) + coordinating API server — matches the existing repository structure, not a new project type

**Performance Goals**: Switching the active Shopping List updates the displayed Items in under 1 second (SC-002); list create/rename/delete/duplicate complete in under 15 seconds end-to-end from the user's perspective (SC-001, SC-005, SC-008)

**Constraints**: Local-first by default — creating, renaming, reordering, and deleting an unshared list MUST make zero network calls, consistent with the existing `HouseholdSyncService` no-op-when-unshared pattern; offline edits to a shared list continue to queue in the existing outbox and flush on reconnect; no new state-management or DI package is introduced for the Lists Home navigation rewrite — plain `Navigator` push/pop replaces the current `IndexedStack` shell

**Scale/Scope**: Single user plus a small household of sharers per list (unchanged from 005); no fixed cap on the number of lists a user may create (spec Assumptions) — 4 user stories (create/switch, rename, delete, duplicate), a navigation-shell rewrite, and a sync-protocol extension (2 new mutation types) across roughly 5 Flutter services, 4-5 Flutter pages, 1 new server model column, 1 new server controller endpoint pair, and 2 new SignalR events

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Flutter, Android-First** — PASS. All new UI (Lists Home, list actions sheet, duplicate sheet) is Flutter/Android; `FoodManager.Api` gains only the coordination it needs to sync list rename/delete and enforce owner-only delete — it does not become a second client.
- **II. Repository/Service Separation** — PASS. New/changed logic lives in `lib/services` (a new list-scoped repository, extended `CategoryRepository`, extended `HouseholdSyncService`/`ShoppingHubClient`); `lib/pages` (Lists Home, list actions sheet, duplicate sheet, updated Manage Categories/Settings entry points) bind only. The navigation rewrite (FR-014) uses Flutter's built-in `Navigator`, not a new routing/state-management package — no concrete need for one exists.
- **III. Test-First (NON-NEGOTIABLE)** — PASS (process gate, enforced in tasks.md/implementation, not a design constraint here). New repository and sync logic get unit tests; new pages get widget tests, mirroring the existing `test/` structure.
- **IV. Local-First by Default, Opt-In Server Sync** — PASS. List creation/rename/delete/duplicate/reorder for an unshared list touch only local JSON, exactly like today's item mutations. Only a list explicitly shared (FR-013) promotes to server-authoritative, and only for that list — other lists on the same device remain untouched, per-list sharing being the explicit point of FR-013.
- **V. Simplicity and YAGNI** — PASS. List ownership (FR-020) is modeled as a single new column (`OwnerDeviceId`) rather than a general role/permission system; the existing "one household = one shared dataset" model already fits per-list sharing without restructuring, since each share action already mints a distinct household. Member visibility/removal (FR-024–FR-028) reuses that same owner/non-owner distinction and the existing idempotent-delete/broadcast-then-local-removal patterns rather than introducing a new permission system — two new endpoints and one new SignalR event, not a framework. No premature abstraction (e.g., a generic multi-entity sharing or roles framework) is introduced.

No violations requiring justification — Complexity Tracking table is empty.

## Project Structure

### Documentation (this feature)

```text
specs/006-multi-list-functionality/
├── plan.md              # This file (/speckit.plan command output)
├── research.md          # Phase 0 output (/speckit.plan command)
├── data-model.md        # Phase 1 output (/speckit.plan command)
├── quickstart.md        # Phase 1 output (/speckit.plan command)
├── contracts/           # Phase 1 output (/speckit.plan command)
│   └── household-list-sync.md
└── tasks.md             # Phase 2 output (/speckit.tasks command - NOT created by /speckit.plan)
```

### Source Code (repository root)

```text
src/FoodManager.Flutter/
├── lib/
│   ├── models/
│   │   ├── shopping_list.dart          # NEW — list metadata (id, name, categoryOrder, sharing state)
│   │   ├── shopping_item.dart          # unchanged shape; now scoped by nesting under a ShoppingList, no listId field needed
│   │   ├── category.dart               # CHANGED — drops the flat `displayOrder` field (moves per-list, see data-model.md)
│   │   ├── household_info.dart         # CHANGED — `householdId` is removed entirely from this device-wide model (it now holds only `deviceId`); per-list sharing/ownership fields live on `ShoppingList` instead (see data-model.md)
│   │   └── ...                          # category_correction.dart, outbox_record.dart unchanged
│   ├── services/
│   │   ├── shopping_list_repository.dart   # CHANGED — operates on the active list within lists.json, not a single flat file
│   │   ├── list_repository.dart            # NEW — CRUD/reorder/duplicate for ShoppingList entities, backed by lists.json
│   │   ├── category_repository.dart        # CHANGED — global identity CRUD only; per-list order delegated to ListRepository
│   │   ├── household_repository.dart       # CHANGED — per-list sharing/ownership persistence
│   │   ├── household_sync_service.dart     # CHANGED — adds list-rename/list-delete mutation types
│   │   ├── shopping_hub_client.dart        # CHANGED — handles new ListRenamed/ListDeleted SignalR events
│   │   ├── invite_service.dart             # CHANGED — share/join actions become list-scoped, not device-scoped; generateInvite() now takes a target listId plus an owner-assigned invitee label (FR-029)
│   │   └── ...                              # ai_categorization_service.dart, embedder.dart, settings_service.dart, error_reporting_service.dart unchanged
│   ├── pages/
│   │   ├── lists_home_page.dart        # NEW — top-level list picker (replaces the Shopping List tab as app entry point); shows one of two distinct badges per row — owned-and-shared (FR-024, tappable) vs. shared-with-me (FR-031, non-interactive) — driven by comparing each list's `ownerDeviceId` to this device's own
│   │   ├── list_actions_sheet.dart     # NEW — double-tap drawer: rename (any member); share/duplicate/delete (owner-only, FR-035/FR-020) or share/duplicate/leave (non-owner, FR-033). "Share list" moves here from Settings (see below) since sharing is now a per-list action (FR-013) — it needs a specific list's id, which a device-wide Settings screen no longer implies.
│   │   ├── duplicate_list_sheet.dart   # NEW — whole/unpurchased/purchased/empty duplicate mode picker
│   │   ├── members_drawer.dart         # NEW — owner-only (FR-025/FR-035); lists a shared list's members, remove control per non-self row (FR-026) behind a confirmation pop-up (FR-027); never rendered for a non-owner
│   │   ├── shopping_list_page.dart     # CHANGED — reads/writes the active list only; reached by pushing from Lists Home; shows a tappable "Shared" indicator opening members_drawer.dart only when this device owns and has shared the active list (FR-025)
│   │   ├── category_management_page.dart # CHANGED — per-list reorder controls, global add/rename/delete (FR-017); reachable only when this device owns the active list (FR-032)
│   │   ├── settings_page.dart          # CHANGED — loses its own tab (FR-014) *and* loses its existing device-wide "Share list" row, which moves to `list_actions_sheet.dart` (above) now that sharing is per-list; gains a "Shared lists" section with an "Accept shared list" entry (FR-036) — joining stays in Settings since, per spec User Story 7, it isn't tied to any list the user already has
│   │   └── ...                          # join_household_sheet.dart CHANGED — 5-box numeric code entry with paste-distributes-across-boxes/auto-advance/backspace-back behavior (FR-036), adapted to append a new list rather than replace existing ones (FR-013); share_list_sheet.dart CHANGED — adds a required "Generate code for: ___" name field before code generation (FR-029), now invoked with a specific listId from list_actions_sheet.dart
│   ├── widgets/                         # edit_item_sheet.dart, rename_category_sheet.dart unchanged
│   └── main.dart                        # CHANGED — IndexedStack+bottom NavigationBar replaced by Navigator-based single stack rooted at ListsHomePage (FR-014)
└── test/
    ├── list_repository_test.dart        # NEW
    ├── shopping_list_repository_test.dart  # CHANGED — active-list scoping
    ├── category_repository_test.dart    # CHANGED — global-identity-only assertions
    ├── pages/
    │   ├── lists_home_page_test.dart    # NEW — includes owned-badge vs. shared-with-me-badge coverage
    │   ├── list_actions_sheet_test.dart # NEW — includes owner vs. non-owner menu content (Delete vs. Leave, Share shown/hidden)
    │   ├── duplicate_list_sheet_test.dart # NEW
    │   ├── members_drawer_test.dart     # NEW — owner-only rendering; remove-control-per-non-self-row coverage
    │   └── join_household_sheet_test.dart # CHANGED — paste-distributes-across-boxes, auto-advance, backspace-back, incomplete-code error coverage
    └── services/
        ├── household_sync_service_test.dart # CHANGED — list-rename/list-delete/leave mutation coverage
        └── shopping_hub_client_test.dart     # CHANGED — ListRenamed/ListDeleted/MemberRemoved event coverage

src/FoodManager.Api/
├── Controllers/
│   └── HouseholdsController.cs         # CHANGED — adds rename (PATCH), owner-checked delete (DELETE), list-members (GET), owner-checked member-removal (DELETE) endpoints; GenerateInvite/RedeemInvite gain InviteeLabel handling (FR-029/FR-030)
├── Hubs/
│   └── ShoppingHub.cs                  # CHANGED — adds NotifyListRenamed/NotifyListDeleted/NotifyMemberRemoved broadcasts
└── Services/
    ├── HouseholdShoppingDataFactory.cs # unchanged structurally — still one directory per household, which remains a 1:1 mapping to one shared list
    ├── IMembershipRepository.cs        # CHANGED — adds GetAllForHouseholdAsync/DeleteAsync (today only has CreateAsync/ExistsAsync); CreateAsync gains a label parameter
    ├── IInviteRepository.cs            # CHANGED — GenerateAsync gains a label parameter (persisted on Invite.Label)
    └── SqliteMembershipRepository.cs, SqliteInviteRepository.cs # CHANGED — implement the above

src/FoodManager.Shared/
└── Models/
    ├── Household.cs                    # CHANGED — adds OwnerDeviceId, set once at creation, never transferred
    ├── Invite.cs                       # CHANGED — adds Label (owner-assigned name for the intended recipient, FR-029)
    └── Membership.cs                   # CHANGED — adds Label (copied from Invite.Label at redemption, FR-030)

tests/FoodManager.Api.Tests/
└── (new test classes covering the rename/delete/list-members/remove-member endpoints, owner-check rejection, and the owner-cannot-remove-self case)
```

**Structure Decision**: This is the existing Flutter client (`src/FoodManager.Flutter`) + coordinating API server (`src/FoodManager.Api`, `src/FoodManager.Shared`) structure — no new top-level project or directory layout. The feature is implemented as changes/additions within the existing `lib/models`, `lib/services`, `lib/pages` layering (client) and `Controllers`/`Hubs`/`Services`/`Models` layering (server), per constitution Principle II.

## Complexity Tracking

*No entries — Constitution Check reported no violations.*
