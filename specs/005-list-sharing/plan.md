# Implementation Plan: List Sharing

**Branch**: `005-list-sharing` | **Date**: 2026-07-21 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/005-list-sharing/spec.md`

**Note**: This template is filled in by the `/speckit.plan` command. See `.specify/templates/plan-template.md` for the execution workflow.

## Summary

Let a device promote its local shopping list to a shared, server-authoritative one by generating a single-use, 1-hour, **5-digit numeric** invite code (no deep-link — per Clarifications Q3); a second device redeems that code to join the same household. On the server, this introduces three small SQLite tables (`Household`, `Membership`, `Invite`, alongside the existing `CategoryCorrection` table via the same `sqlite-net-pcl` pattern) for the sharing metadata, while the shopping list/category data itself keeps using the existing JSON-file repository pattern, just resolved per-household instead of from one global file. The already-present `ShoppingHub` (currently one hard-coded global SignalR group, unused by any client) gets scoped per-household and gains its first real client: the Flutter app connects once a list is shared, receiving other members' item changes in near-real-time. Offline mutations reuse feature 004's generic `OutboxRepository` queue (new record types, no schema change) and flush through the hub's reconnect signal rather than 004's slower timer-only trigger, to meet this feature's tighter 30-second sync target. Conflicts — including a delete racing a concurrent edit on the same item (per Clarifications Q2) — resolve last-write-wins using a server-assigned timestamp (not client clocks), so all devices converge on the same order; an edit that arrives after a delete re-creates the item, and a delete that arrives after an edit leaves it deleted. `AlexaController`/`GoogleController` and their existing single global list are untouched — this feature is scoped to the Flutter-initiated sharing flow only.

## Technical Context

**Language/Version**: C# / .NET 10 (`FoodManager.Api`, `FoodManager.Shared`); Dart 3.3+ / Flutter (`FoodManager.Flutter`)

**Primary Dependencies**: ASP.NET Core SignalR (existing, via `Microsoft.AspNetCore.App` — no new package, `ShoppingHub` already exists and is extended, not replaced); `sqlite-net-pcl` (existing, already used by `SqliteCorrectionService` — extended with three new tables rather than adopting EF Core, research.md §3). Flutter side: **new** dependency `signalr_netcore` (SignalR hub-protocol client — no SDK-only alternative reasonably covers a stateful hub protocol, research.md §1); existing `uuid` package reused for device identity (research.md §2); existing `JsonStore`/`OutboxRepository` (feature 004) reused unchanged in shape for local persistence and offline queuing.

**Storage**: Server: JSON files per household for shopping-list/category data (`Data/households/{householdId}/shopping-list.json`, `.../categories.json` — same repository classes as today, path resolved per household, research.md §4), plus three new SQLite tables (`Households`, `Memberships`, `Invites`) for sharing metadata (data-model.md). Client: unchanged JSON-file convention via `JsonStore` — a new small `household.json` document tracks `deviceId`/`householdId`; the existing `shopping-list.json`/`categories.json` are unchanged in shape and become "the household's copy" once shared, same as today when local-only.

**Testing**: xUnit (`tests/FoodManager.Api.Tests`) for the new controllers, the SQLite-backed household/membership/invite repositories (temp-file SQLite db, matching `SqliteCorrectionService`'s existing test pattern), and `ShoppingHub` group-scoping (mocked `IHubContext`, matching existing `AlexaControllerTests`' `IHubContext`/`IHubClients`/`IClientProxy` mocking style). `flutter_test` (`src/FoodManager.Flutter/test`) for `HouseholdSyncService`, the hub client wrapper, and the new outbox record types — following 004's real-temp-directory-over-mocks convention. Test-first per constitution Principle III.

**Target Platform**: Existing targets, unchanged — ASP.NET Core server (any .NET 10 host) and Android (Flutter, v1 scope).

**Project Type**: Mobile app (Flutter) + coordinating API (ASP.NET Core), matching the repo's existing `src/FoodManager.Flutter` + `src/FoodManager.Api` + `src/FoodManager.Shared` layout — not a fresh structural choice.

**Performance Goals**: Item changes visible on other online members' devices within 5 seconds, ≥95% of the time (SC-003) — via SignalR push, not polling. Offline-queued mutations delivered and reflected on other devices within 30 seconds of the device regaining connectivity (SC-004) — via the hub-reconnect-triggered flush (research.md §9), not 004's 5-minute timer alone.

**Constraints**: Zero server/network calls for a list that has never been shared (FR-006) — no hub connection, no outbox flush target change, nothing touches the network path until `HouseholdInfo.householdId` is set. Invite codes are 5-digit numeric, single-use, and expire after 1 hour (FR-012, Clarifications Q3), enforced via an atomic conditional SQLite update (research.md §3) to prevent a redemption race, with collision-retry on generation since the keyspace is small (research.md §11). No password/email/login flow (FR-013) — membership is authorized purely by a device presenting a `deviceId` with a matching `Membership` row (research.md §8, accepted-risk tradeoff explicitly required by FR-013). No manual conflict-resolution UI (FR-014) — LWW is fully automatic, including delete-vs-edit (research.md §5, §10, Clarifications Q2). No member-removal/ownership-transfer (FR-015) — not built.

**Scale/Scope**: Household-scale (a handful of members per shared list, no cap enforced — spec Assumption), low mutation volume (a home shopping list, not high-throughput data) — no need for horizontal scaling or a heavier storage engine than what's proposed.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Flutter, Android-First** — PASS. All UI/UX (invite generation/entry, join confirmation, live list updates) lives in the Flutter client. `FoodManager.Api` gains only coordination surface (household/invite/mutation endpoints, hub group scoping) — it does not duplicate client logic, matching this principle's explicit carve-out for exactly this feature ("list sharing and cross-device sync as that work lands").
- **II. Repository/Service Separation** — PASS. New client logic is confined to `lib/services` (`HouseholdRepository`/`HouseholdSyncService`, a thin SignalR connection wrapper); pages bind only (`ShareListSheet`/`JoinHouseholdSheet` call these services, holding no domain logic themselves). No state-management or DI package is introduced — new services slot into the existing plain-constructor `AppServices` bundle the same way `OutboxRepository`/`ErrorReportingService` did in 004. Server-side, new `IHouseholdRepository`/`IInviteRepository`/`IMembershipRepository` (SQLite-backed) and a per-household-parameterized `IShoppingListRepository`/`ICategoryRepository` mirror the existing repository-interface convention.
- **III. Test-First** — PASS (process gate, enforced at `/speckit.tasks` + `/speckit.implement`): invite generation/redemption (including the race/atomicity and code-collision cases), household-scoped mutation endpoints (including the delete-vs-edit upsert/idempotency behavior), hub group-scoping, server-assigned-timestamp LWW behavior, the client outbox's new record types, the two new Flutter widgets (`ShareListSheet`/`JoinHouseholdSheet`), and the join-replaces-local-state flow all get failing tests before implementation.
- **IV. Local-First by Default, Opt-In Server Sync** — PASS. This is the principle's own worked example ("promoted to server-authoritative only when the user takes an explicit sharing action — generating or joining a household invite"). A list stays local-only, zero network calls, until FR-001/FR-002 fire; from that point the server becomes authoritative for that list only (FR-006), exactly as the principle prescribes. Categorisation stays fully on-device and untouched (research.md §7 — category *definitions* sync once at share time, but categorization itself never leaves the device).
- **V. Simplicity and YAGNI** — **PASS, with one documented exception**: `signalr_netcore` is a new Flutter dependency (research.md §1), justified by FR-009's near-real-time push requirement having no `dart:io`-only equivalent for a stateful hub protocol — the same category of justified addition as 004's Application Insights SDK. Everything else reuses existing patterns rather than introducing new ones: SQLite via the already-present `sqlite-net-pcl` (not EF Core, research.md §3), the existing JSON-file repository pattern (not a new item-storage engine, research.md §4), and 004's existing `OutboxRepository` (new record types only, no new queueing mechanism). The delete-vs-edit resolution (research.md §10) and 5-digit-code collision handling (research.md §11) reuse the same LWW/SQLite mechanisms already designed — no new abstraction introduced to handle them.

**Deviation flagged for review**: the `signalr_netcore` addition, and the shift of `ShoppingHub` from an unused single global group to its first real client-facing, per-household-scoped role, are real architectural changes and should be called out explicitly in code review, not treated as routine.

## Project Structure

### Documentation (this feature)

```text
specs/005-list-sharing/
├── plan.md                        # This file (/speckit.plan command output)
├── research.md                    # Phase 0 output (/speckit.plan command)
├── data-model.md                  # Phase 1 output (/speckit.plan command)
├── quickstart.md                  # Phase 1 output (/speckit.plan command)
├── contracts/
│   ├── household-invites-api.md   # POST /households/invites, POST /invites/{code}/redeem
│   ├── household-sync-api.md      # POST/PUT/DELETE /households/{id}/items/...
│   └── shopping-hub.md            # ShoppingHub per-household group scoping
└── tasks.md                       # Phase 2 output (/speckit.tasks command - NOT created by /speckit.plan)
```

### Source Code (repository root)

```text
src/FoodManager.Shared/
├── Models/
│   ├── Household.cs                    # Id, CreatedAt
│   ├── Membership.cs                   # Id, HouseholdId, DeviceId, JoinedAt (sqlite-net-pcl attributes, mirrors CategoryCorrection.cs)
│   └── Invite.cs                       # Id, HouseholdId, Code (5-digit numeric string), CreatedAt, ExpiresAt, RedeemedAt, RedeemedByDeviceId
└── Dtos/
    └── (ShoppingItemDto / CategoryDto reused unchanged — no new DTOs needed for snapshots)

src/FoodManager.Api/
├── Controllers/
│   ├── HouseholdsController.cs         # POST /households/invites (generates + retries on 5-digit code collision), POST /invites/{code}/redeem
│   └── HouseholdItemsController.cs     # POST/PUT/DELETE /households/{householdId}/items[/{itemId}] — PUT upserts (re-creates a previously-deleted item), DELETE is unconditionally idempotent (research.md §10)
├── Services/
│   ├── IHouseholdRepository.cs / SqliteHouseholdRepository.cs
│   ├── IMembershipRepository.cs / SqliteMembershipRepository.cs   # includes membership-check helper used by both new controllers
│   ├── IInviteRepository.cs / SqliteInviteRepository.cs           # owns the atomic conditional-redeem update (research.md §3) and 5-digit code collision check (research.md §11)
│   ├── JsonShoppingListRepository.cs   # extended: constructed with a per-household base directory instead of the fixed Data/ dir; gains an upsert path for PUT-after-delete
│   └── JsonCategoryRepository.cs       # same extension
├── Hubs/
│   └── ShoppingHub.cs                  # OnConnectedAsync/OnDisconnectedAsync join/leave a householdId group; NotifyXxx gain a householdId parameter
└── Program.cs                          # registers new repositories; per-household repository factory; SQLite tables created via CreateTableAsync<T>() at startup, matching SqliteCorrectionService's existing pattern

tests/FoodManager.Api.Tests/
├── HouseholdsControllerTests.cs
├── HouseholdItemsControllerTests.cs    # includes delete-vs-edit ordering and idempotent-delete cases
├── SqliteInviteRepositoryTests.cs      # includes the concurrent-redemption race test and code-collision-retry test
├── SqliteMembershipRepositoryTests.cs
└── ShoppingHubGroupScopingTests.cs     # mocked IHubContext/IHubClients/IClientProxy, matching AlexaControllerTests' existing style

src/FoodManager.Flutter/lib/
├── models/
│   └── household_info.dart             # deviceId, householdId?
├── pages/
│   ├── share_list_sheet.dart           # "Share list" entry point, shows the 5-digit invite code
│   └── join_household_sheet.dart       # "Join via code" entry point, confirm-before-replace step
├── services/
│   ├── household_repository.dart       # HouseholdInfo persistence via JsonStore; generates deviceId on first read
│   ├── invite_service.dart             # calls POST /households/invites and POST /invites/{code}/redeem; owns the "replace local list" flow on join (research.md §6)
│   ├── shopping_hub_client.dart        # thin wrapper around signalr_netcore; connect/reconnect callbacks feed HouseholdSyncService's flush trigger (research.md §9) and apply incoming ItemAdded/Updated/Deleted to the local JsonStore
│   └── household_sync_service.dart     # enqueues shopping-item-add/update/delete outbox records (reusing OutboxRepository from 004); flushes them against household-sync-api.md endpoints
└── services/app_services.dart          # wires the four services above alongside the existing ones, same plain-constructor pattern

src/FoodManager.Flutter/test/
├── pages/
│   ├── share_list_sheet_test.dart
│   └── join_household_sheet_test.dart
└── services/
    ├── household_repository_test.dart
    ├── invite_service_test.dart
    ├── shopping_hub_client_test.dart
    └── household_sync_service_test.dart
```

**Structure Decision**: Follows the existing three-project layout (`FoodManager.Shared` models, `FoodManager.Api` controllers/services/hub, `FoodManager.Flutter` lib/services) — no new project or module. `Household`/`Membership`/`Invite` live in `FoodManager.Shared/Models` alongside `ShoppingItem`/`Category`/`CategoryCorrection` for consistency with this project's existing model placement, even though (per the project's established pattern, unchanged by this feature) the Flutter client does not share these types across the language boundary and defines its own local `HouseholdInfo` shape. `ShoppingItemDto`/`CategoryDto` are reused as-is for the join snapshot and hub push payloads — no new DTOs are introduced for data that's structurally identical to what the hub and voice-assistant controllers already send today. `lib/pages` gains `ShareListSheet`/`JoinHouseholdSheet`, matching the existing sheet pattern (`EditItemSheet`) already used in this codebase rather than introducing a new UI pattern.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|---------------------------------------|
| New Flutter dependency: `signalr_netcore` | FR-009 requires near-real-time server→client push; the existing `ShoppingHub` already speaks the SignalR hub protocol server-side and no Flutter client currently connects to it. | Hand-rolling the SignalR JSON hub protocol (handshake, invocation framing, keepalive/reconnect) over a raw `dart:io WebSocket` was considered — rejected as reimplementing non-trivial protocol machinery a maintained client library already provides, unlike 004's single-POST case where `dart:io HttpClient` alone was genuinely sufficient. |
