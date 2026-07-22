# Phase 0 Research: List Sharing

## 1. Real-time transport on the Flutter client

**Decision**: Add a SignalR client package (`signalr_netcore`) to `pubspec.yaml` and have the client connect to the existing `ShoppingHub` once a list is shared.

**Rationale**: `ShoppingHub` (`src/FoodManager.Api/Hubs/ShoppingHub.cs`) already exists and is exactly the mechanism FR-009/FR-010 ask to extend — but no Flutter client currently connects to it (today it's driven purely server-side from `AlexaController`/`GoogleController`). SignalR's wire protocol (a JSON/MessagePack hub-protocol handshake over WebSockets, with its own keepalive/ping and reconnect negotiation) is exactly the kind of protocol machinery Principle V's "don't hand-roll what a library already solves well" applies to — 004's research.md §1 rejected `http`/`dio` for a single POST precisely because `dart:io` already covered that narrow need; there is no `dart:io`-only equivalent for a stateful hub protocol.

**Alternatives considered**:
- Hand-rolled WebSocket client speaking the SignalR JSON hub protocol directly — technically possible (`dart:io WebSocket` is already available, as used implicitly by nothing today) but means reimplementing the handshake, invocation envelope, and reconnect/backoff logic that a client library already provides; rejected as unjustified complexity for a genuinely stateful protocol, unlike the one-shot POST case in 004.
- Polling `GET` for changes instead of a push hub — would satisfy "near-real-time" poorly (SC-003's 5-second target implies push, not poll-interval lag) and duplicates work the existing hub already does for free.
- `signalr_client` (older community wrapper) — less actively maintained than `signalr_netcore` at time of writing; `signalr_netcore` is named here as the concrete choice, but either satisfies this decision equally — revisit only if `signalr_netcore` proves unmaintained during implementation.

**Consequence accepted**: this is a new pubspec dependency, a documented exception to Principle V in the same spirit as 004's Application Insights addition — the concrete need is FR-009 (near-real-time push), which no SDK-provided primitive satisfies.

## 2. Device identity for Membership

**Decision**: Generate a UUID (via the already-present `uuid` package) the first time the app runs, and persist it locally (new small JSON document via the existing `JsonStore` pattern, e.g. `household.json`). This locally-generated, locally-persisted ID is the device identity used in `Membership` records — not a hardware identifier.

**Rationale**: The spec's own assumption is explicit: "reinstalling the app or clearing its data produces a new identity." A generated ID stored in app-documents-directory JSON (wiped on uninstall, like every other client JSON file in this project) satisfies that assumption exactly, for free, with zero new dependency. `device_info_plus` (already a dependency, used for diagnostic payloads in the 004 outbox) exposes hardware/OS identifiers that are explicitly the wrong shape here — some are stable across reinstalls (defeating the "reinstall = new identity" assumption), some require extra permissions, and none were designed to be a stable *application-level* identity.

**Alternatives considered**:
- `device_info_plus` hardware identifier (e.g. Android ID) — rejected: doesn't reset on reinstall the way the spec's assumption expects, and ties identity to hardware rather than app install.
- A server-issued identity (client asks server for an ID before it has ever talked to the server) — rejected: circular for the local-only case (FR-006 forbids any server call before sharing), and adds a round trip for no benefit over a locally-generated UUID (collision probability is negligible at this scale).

## 3. Server-side storage for Household / Membership / Invite

**Decision**: Extend the existing `sqlite-net-pcl` pattern already used by `SqliteCorrectionService` (`FoodManager.Shared`) with three new tables — `Households`, `Memberships`, `Invites` — rather than introducing Entity Framework Core or a new storage technology.

**Rationale**: This data is small, relational, and needs one property JSON files don't give for free: atomic, race-safe single-use redemption of an invite code (two devices redeeming the same code at nearly the same instant must not both succeed). SQLite already provides this via a conditional `UPDATE ... WHERE RedeemedAt IS NULL AND ExpiresAt > @now` (affecting exactly 0 or 1 row) without adding any new dependency — `sqlite-net-pcl` is already in `FoodManager.Shared.csproj`. Introducing EF Core for three small tables would add a migrations framework and a heavier abstraction this project has never used, for a need `sqlite-net-pcl`'s existing create-if-missing pattern (`CreateTableAsync<T>()`, as `SqliteCorrectionService.EnsureInitialisedAsync()` already does) already meets.

**Alternatives considered**:
- JSON files (matching `IShoppingListRepository`/`ICategoryRepository`'s existing pattern) — rejected specifically for invite redemption: the existing JSON repos serialize concurrent access with an in-process `SemaphoreSlim`, which works for a single always-running server process but offers no real advantage over SQLite's own atomicity here, and JSON gives no equivalent of a conditional single-row update — it would mean read-modify-write of a whole `invites.json` under a lock, which is the same class of solution SQLite already gives more directly.
- Entity Framework Core — rejected per Principle V: no present need justifies a new ORM/migrations framework for three small tables when the project's existing lightweight SQLite pattern already covers the one property (atomic conditional update) that actually matters here.

## 4. Per-household shopping-list/category storage on the server

**Decision**: Keep using the existing JSON-file repository pattern (`JsonShoppingListRepository`, `JsonCategoryRepository`), but resolve their file paths per-household instead of from one shared global `Data/` directory — e.g. `Data/households/{householdId}/shopping-list.json` and `.../categories.json`, one instance of each repository type constructed per request/connection scope with the household's directory.

**Rationale**: The existing repositories are already proven, tested, and exactly item/category CRUD scoped to "one list" — a household's shared list is structurally identical to today's single global list, just keyed by household ID instead of implicitly being the only one. Parameterizing the base directory is a small, low-risk change; migrating item/category storage to SQLite as well would be a much larger rewrite of working code for no requirement that asks for it (no FR here needs relational queries over items — item mutations are still simple whole-document CRUD per household, exactly what `JsonStore`'s read-modify-write already does client-side, and what the semaphore-guarded JSON repos already do server-side).

**Alternatives considered**:
- One SQLite database for shopping items, keyed by household ID — rejected: bigger rewrite of already-working, already-tested repositories for a requirement (concurrent-safe scoped storage) that per-household file paths plus the existing semaphore-per-repository-instance already satisfy at this scale.
- A single JSON file holding all households' items in one document — rejected: forces the whole file to be read/written on every mutation regardless of household, unnecessarily coupling unrelated households' write throughput and lock contention.

**Explicit non-goal**: `AlexaController`/`GoogleController` are not touched by this feature. They keep operating against the pre-existing single global list (a known, already-documented gap — see `CLAUDE.md`: "`AlexaController` operates against a single global list today — it has no per-household concept yet"). Extending voice-assistant integrations to a household model is out of scope here.

## 5. Conflict resolution timestamp source (FR-011)

**Decision**: The server assigns the `UpdatedAt` timestamp for every applied item mutation, at the moment it is received and successfully applied — not the client's device clock. Last-write-wins comparisons happen entirely server-side against this server-assigned timestamp.

**Rationale**: The spec's own Assumptions section anticipates exactly this: "Timestamps used for last-write-wins comparison are assigned consistently enough (e.g., server-assigned on receipt) to produce the same ordering on every device." Two household members' devices have no guaranteed clock synchronization in this feature's scope (no NTP/clock-sync mechanism is introduced), so trusting client-supplied timestamps risks a device with a fast clock always "winning" regardless of true event order. Assigning the timestamp at the single authoritative point (the server, on receipt) guarantees one consistent total order every device converges on, satisfying SC-006 without any new clock-handling machinery.

**Alternatives considered**:
- Client-supplied timestamp + clock-sync protocol — rejected: a clock-sync subsystem is significant complexity for a household shopping list, well beyond what any FR/SC here calls for (Principle V).
- Vector clocks / CRDT-style merge — rejected: the spec explicitly calls for simple last-write-wins ("no manual conflict-resolution UI" is out of scope specifically because LWW needs no manual step), not a general conflict-free merge structure; CRDTs solve a harder problem than FR-011 poses.

## 6. Joining an existing household: replace vs. merge local state

**Decision**: Joining a household via invite **replaces** the joining device's local shopping-list and category state with the household's server-authoritative snapshot (returned in the redeem response), rather than attempting to merge the joining device's pre-existing local-only items into the household list.

**Rationale**: This app has exactly one shopping list per device (not multiple named lists — `ShoppingListRepository` manages a single list), seeded with default content on first run. Merging two arbitrary item sets (the joining device's local list and the household's list) is a general conflict-resolution problem the spec explicitly puts out of scope ("manual conflict-resolution UI" is excluded precisely because merges need judgment calls LWW-by-timestamp doesn't resolve for *distinct* items, only for *the same* item edited twice). "Joining a household's shared list" matches the real-world expectation of adopting that list, not blending it with whatever happened to be on the device beforehand.

**Alternatives considered**:
- Merge both item sets on join — rejected: reintroduces exactly the kind of ambiguous, judgment-requiring conflict the spec excludes a manual-resolution UI for, with no automatic rule (unlike same-item LWW) that produces an unsurprising result.

**Consequence to surface in UX**: joining a household is a visibly destructive action for the joining device's prior local list. This should be called out to the user before they redeem an invite (not silently overwritten) — noted for `/speckit.tasks` to include an explicit confirmation step in User Story 2's implementation, not just the data-layer replace.

## 7. Category synchronization scope

**Decision**: Category *definitions* are captured once into the household record at share time (invite generation) and included in the join/redeem snapshot, so a joining device can render correct category names against synced items. Ongoing category changes (rename, reorder, add, delete) are **not** synchronized between household members by this feature.

**Rationale**: FR-007's mutation list is explicit and item-scoped: "add, edit, delete, purchase, recategorize" — all operations on *items*, not on the category set itself. This also matches the existing architecture, where `JsonCategoryRepository` on the server is already read-only (categories are edited client-side only, with no create/update/delete path server-side today). Extending category sync would be new scope beyond what FR-007 lists.

**Alternatives considered**:
- Fully sync category CRUD across household members — rejected as out of FR-007's literal scope; would require building server-side category mutation endpoints that don't exist today, for a requirement not asked for.

## 8. Membership authorization model

**Decision**: A request against a household-scoped endpoint (mutation, invite generation) is authorized purely by presenting a `deviceId` that has a `Membership` row for the target `householdId` — no cryptographic signature, token, or session. This mirrors the existing `GoogleWebhookAuthFilter`'s shared-secret-header pattern in spirit (a plain credential check, no identity provider) but is scoped per household rather than one fixed API-wide secret.

**Rationale**: FR-013 explicitly forbids passwords, email accounts, or any login flow, and FR-005's separation of "membership" from "authentication method" signals that authentication is deliberately out of scope for v1 (left for a future identity type, e.g. Google Sign-In, per the spec's own framing). A `deviceId` is only learned by whoever redeems the single-use, 1-hour invite code — which is the entire trust boundary this feature establishes, matching a shared-link security model (comparable to an unlisted calendar-share link) rather than an authenticated one.

**Consequence accepted**: a leaked `deviceId` + `householdId` pair lets a third party impersonate that device against that household's list. This is an accepted, spec-driven tradeoff for v1 (no auth is explicitly in scope to avoid) — flagged here for visibility, not hidden as an oversight, and easy to harden later (e.g., pairing `deviceId` with a per-membership server-issued secret) without changing the Membership *shape*, since FR-005 already keeps identity/auth-method separate from membership for exactly this reason.

**Alternatives considered**:
- Any form of password/email/OAuth login — explicitly excluded by FR-013.
- A bearer token issued alongside `deviceId` at join time — a reasonable future hardening step, but not required by any FR here and adds token-storage/rotation concerns without a concrete present need; deferred.

## 9. Offline mutation flush trigger (satisfying SC-004's 30-second target)

**Decision**: Reuse the 004 `OutboxRepository` queue (already generalized to hold arbitrary record `type`s) for shopping-list mutations, but flush them via a *different* trigger set than 004's error-reporting flush: primarily the SignalR client's own `onreconnected`/initial-`connected` callback (fired the moment a live connection to `ShoppingHub` is (re)established), with a short periodic fallback timer (e.g. every 30 seconds while a list is shared) covering the case where the HTTP mutation endpoints are reachable but the hub connection itself hasn't recovered yet.

**Rationale**: 004's existing flush cadence (foreground/resume + a 5-minute timer, per its research.md §2/§4) cannot satisfy SC-004's 30-second target as its sole mechanism — it was sized for a low-value diagnostic signal, not user-visible list data. A live hub connection's reconnect event is a much more direct, near-immediate signal of "connectivity is back" than polling, and this feature already needs a hub connection for FR-009's push updates — reusing its connection-state events as the flush trigger adds no new dependency (still no `connectivity_plus`, for the same reason 004's research.md §2 rejected it: interface-up doesn't mean server-reachable, whereas an actual established hub connection does mean exactly that).

**Alternatives considered**:
- Reuse 004's unmodified 5-minute timer — rejected: cannot meet SC-004 (30s) as the only trigger.
- `connectivity_plus` OS-level connectivity watcher — rejected for the same reason as 004's research.md §2: reports interface state, not server reachability; a successful hub reconnect is the more accurate, dependency-free signal this feature already has available.

## 10. Delete-vs-edit conflict resolution (Clarifications Q2, extends §5)

**Decision**: A delete racing a concurrent edit on the same item resolves with the same server-assigned-timestamp last-write-wins rule as edit-vs-edit (§5), not a separate delete-specific rule. Concretely: `HouseholdItemsController`'s `PUT` handler becomes an *upsert* — if the item no longer exists (because a delete was already applied), the incoming edit re-creates it under the same `itemId` with a fresh server-assigned `UpdatedAt`, rather than returning `404`. The `DELETE` handler stays a plain removal regardless of any in-flight edit. Since both endpoints go through the same per-household repository semaphore (§4), whichever request is processed later produces the final state — exactly "last write wins," just applied across two different endpoints instead of two calls to the same one.

**Rationale**: The spec's clarification session settled this by explicitly extending FR-011 rather than inventing new delete-specific semantics — a re-create-on-late-edit / stay-deleted-on-late-delete rule is the natural generalization of "keep whichever change has the later timestamp" to an operation pair where one side removes the row entirely. This keeps conflict handling uniform (one mental model, one code path idea — "the last thing the server processed for this item wins") and fully automatic, satisfying FR-014 (no manual conflict UI) without extra machinery.

**Alternatives considered**:
- `PUT` on a deleted item returns `404`, forcing the client to detect this and re-submit as a `POST` (add) instead — rejected: pushes a resolution decision onto client-side error-handling that the server can make once, authoritatively, and breaks the outbox's simple "one record type maps to one endpoint call" design (a queued `shopping-item-update` record would sometimes need to silently become an add).
- Delete always wins regardless of timestamp (a "tombstone" that suppresses any later edit) — rejected during clarification (Option A) in favor of timestamp ordering, to stay consistent with FR-011's existing rule rather than special-casing deletes.

## 11. Invite code format and collision handling (Clarifications Q3)

**Decision**: An invite code is a 5-digit numeric string (`00000`–`99999`, zero-padded, e.g. `"04821"`) — no deep-link/URL is generated. `SqliteInviteRepository`'s generation path checks for a collision against other currently-*active* invites (unredeemed **and** unexpired) and regenerates on collision before persisting.

**Rationale**: Matches the clarified requirement directly (a short, easily read-aloud/typed/texted code, not a shareable link). A 5-digit space is 100,000 possible values; because collision only needs to be avoided among *currently active* invites (an expired or already-redeemed code's value is free to reuse), and this feature's realistic concurrent-active-invite count is tiny (household scale, 1-hour expiry), retry-on-collision is cheap and sufficient — no need for a larger keyspace or a globally-unique identifier scheme.

**Alternatives considered**:
- A UUID or longer alphanumeric code — rejected by the clarification itself (explicitly asked for something short); would also be harder to read aloud/text, which was the stated reason for going short.
- A monotonically increasing/sequential code — rejected: predictable codes would further weaken the already-minimal membership authorization model (research.md §8) for no benefit; random-with-retry costs nothing extra at this scale.
