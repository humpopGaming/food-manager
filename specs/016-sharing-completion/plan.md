# Implementation Plan: Sharing Completion

**Branch**: `015-shopping-list-interaction` (016 is built on top of 015, unmerged — see Execution Notes) | **Date**: 2026-09-11 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `specs/016-sharing-completion/spec.md`

## Summary

Close out list sharing (spec 007/012's remaining gaps): a "Share list" entry on the
shopping-list AppBar itself, a real (not stub) collaborators sheet backed by
`GET/DELETE /households/{id}/members`, icon corrections, server-side owner-only
enforcement on invite generation, and native DynamoDB TTL cleanup for invite rows. Server
work is additive to existing `HouseholdsController`/`IMembershipRepository`/
`IInviteRepository` (no interface changes needed for membership — `GetAllForHouseholdAsync`
and `DeleteAsync` already exist); client work wires `FmCollaboratorsSheet` (reshaped to
Label-only) to a new `MembershipService` and adds one `PopupMenuItem` + one icon-visibility
computation.

## Technical Context

**Language/Version**: C# / .NET 10 (`FoodManager.Api`, `FoodManager.Shared`); Dart (Flutter SDK ^3.3.0, `FoodManager.Flutter`)

**Primary Dependencies**: ASP.NET Core, `AWSSDK.DynamoDBv2`, `sqlite-net-pcl` (server); Flutter, `dart:io HttpClient` (client, no http package — matches `InviteService`'s existing raw-socket pattern)

**Storage**: DynamoDB (prod, `Storage:Backend=DynamoDb`) + SQLite (local dev) for `Membership`/`Invite`; Flutter client persists nothing new (household/membership state is server-authoritative once a list is shared, per Constitution IV) — only in-memory/cache state via `VoiceLinkStatusStore`-style pattern if needed for offline rendering (FR-011)

**Testing**: xUnit contract tests (`tests/FoodManager.Api.Tests`, one abstract base + Sqlite/DynamoDb subclasses, mirroring `MembershipRepositoryContractTests`/`AuthorizationCodeRepositoryContractTests`); `flutter_test` widget/unit tests for the reshaped `FmCollaboratorsSheet`, `MembershipService`, and the AppBar menu item; `integration_test/` run on `FoodManager_API35` per Definition of Done (this touches the sync path)

**Target Platform**: Android (client); AWS Lambda behind API Gateway HTTP API (server, prod) / Kestrel (local dev)

**Project Type**: mobile-app + coordinating API (existing structure, no new project)

**Performance Goals**: N/A — CRUD-shaped, no new perf-sensitive path

**Constraints**: Offline-graceful per constitution — collaborators sheet must render last-known members from cache when offline and surface "needs connection" rather than fail silently or hang (FR-011); TTL cleanup must use DynamoDB's native mechanism only, no scheduled Lambda (explicit non-goal)

**Scale/Scope**: One new client service (`MembershipService`), one reshaped design-system widget (`FmCollaboratorsSheet`), 2 new server endpoints, 1 new auth check on an existing endpoint, 1 new DynamoDB item attribute (no new table/GSI — TTL attribute `ExpiresAtEpoch` already exists on the table for `AuthorizationCode`)

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Flutter, Android-First**: PASS. All new UI in Flutter; `FoodManager.Api` only adds
  coordination endpoints for data it already stores (membership rows) — it does not grow
  into a second client.
- **II. Repository/Service Separation**: PASS. New client logic lives in a new
  `lib/services/membership_service.dart` (or extends `InviteService`), not in
  `lists_home_page.dart`/`shopping_list_page.dart`, which only bind UI. No new
  state-management/DI package introduced.
- **III. Test-First**: PASS (gate, not yet satisfied) — contract tests for the two new
  membership endpoints and the Invite TTL behaviour, plus Flutter tests for the reshaped
  sheet and new menu entry, must be written before implementation per tasks.md.
- **IV. Local-First by Default, Opt-In Server Sync**: PASS. Only already-shared lists
  (household already established via existing invite/redeem flow) are touched; membership
  read/remove/leave only apply once a list has left local-only mode. No new *user data*
  (list/item content) crosses to the server — only membership metadata (label, joined date,
  device id) that already exists there.
- **V. Simplicity/YAGNI**: PASS. No new repository interface methods needed
  (`IMembershipRepository` already has everything FR-002/FR-004 need); Invite TTL reuses the
  table's existing `ExpiresAtEpoch` attribute rather than adding a new TTL config or a
  parallel cleanup mechanism.

No violations — Complexity Tracking section not needed.

## Project Structure

### Documentation (this feature)

```text
specs/016-sharing-completion/
├── plan.md              # This file
├── research.md          # Phase 0 output
├── data-model.md         # Phase 1 output
├── quickstart.md         # Phase 1 output
├── contracts/            # Phase 1 output (members.md, invite-ttl.md)
└── tasks.md              # Phase 2 output (/speckit.tasks — not created here)
```

### Source Code (repository root)

```text
src/FoodManager.Api/
├── Controllers/HouseholdsController.cs        # + GET/DELETE members actions; + owner check on GenerateInvite
├── Services/IMembershipRepository.cs           # unchanged (already sufficient)
├── Services/SqliteMembershipRepository.cs      # unchanged
├── Services/DynamoDbMembershipRepository.cs    # unchanged
├── Services/DynamoDbInviteRepository.cs        # + ExpiresAtEpoch on write (create + redeem transact)
└── Services/SqliteInviteRepository.cs          # (if exists) no TTL equivalent needed — Sqlite is dev-only, no native TTL; leave unredeemed-expiry check as-is at redeem time

src/FoodManager.Shared/Models/
└── Membership.cs                               # unchanged shape; DTO projection (isOwner) built in controller, not the model

src/FoodManager.Flutter/lib/
├── design/lists/collaborators_sheet.dart        # FmCollaboratorPerson reshaped: id, label, isOwner, joinedAt (drop name/email); add self-leave affordance
├── services/membership_service.dart             # NEW: getMembers(householdId), removeMember(householdId, deviceId), leave(householdId)
├── pages/lists_home_page.dart                   # _openCollaborators wired to real sheet; icon-visibility uses member count not householdId presence
├── pages/shopping_list_page.dart                # PopupMenuItem('share-list') owner-only in overflow menu; collaborators icon in AppBar per FR-008
└── design/nav/top_nav_bar.dart                  # icon swap only if shopping_list_page adopts FmTopNavBar's showShareIcon/_SharePainter, else swap whatever the live "share" icon in lists_home_page.dart's row actually is

tests/FoodManager.Api.Tests/
├── HouseholdsControllerTests.cs (or new)        # owner-only GenerateInvite rejection; members GET/DELETE endpoint behaviour
└── InviteRepositoryContractTests.cs             # + ExpiresAtEpoch assertions (create + redeem paths), Sqlite + DynamoDb subclasses

src/FoodManager.Flutter/test/
├── services/membership_service_test.dart        # NEW
├── design/lists/collaborators_sheet_test.dart   # reshaped widget test
└── pages/shopping_list_page_test.dart           # + share-list menu entry, owner-gating

infra/dynamodb.tf                                 # no change expected (TTL attribute ExpiresAtEpoch already enabled table-wide) — confirm/comment only
```

**Structure Decision**: Existing mobile-app (`src/FoodManager.Flutter`) + coordinating API
(`src/FoodManager.Api`) structure, unchanged. No new projects, no new top-level
directories — this feature only adds files inside the existing `Controllers/`, `Services/`,
`lib/services/`, `lib/pages/`, `lib/design/lists/` locations named above.

## Complexity Tracking

*No violations — table omitted.*

## Execution Notes (workflow deviation from template)

Per explicit user decision (2026-09-11): 016 is **not** branched separately. It is being
built directly on top of the still-unmerged `015-shopping-list-interaction` branch so that
015 + 016 land and are emulator-tested together before a single merge to `main`. This
supersedes spec.md's own "Execution Notes" ("Second workstream — build on `main` after 015
merges") — the spec's acceptance criteria and requirements are unaffected, only the
branching/merge sequencing changed.
