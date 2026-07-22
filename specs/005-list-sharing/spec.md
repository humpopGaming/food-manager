# Feature Specification: List Sharing

**Feature Branch**: `005-list-sharing`

**Created**: 2026-07-21

**Status**: Draft

**Input**: User description: "A device can generate an invite code/link for its list. Another device can join that list by entering the invite code. Generating or joining an invite promotes the list from local-only to server-authoritative, creating a household entity server-side with a stable ID. Membership is a record linking an identity (initially: "device that holds the invite code") to a household — modeled separately from authentication method, so future identity types (Google Sign-In) can be added without restructuring. Lists that are never shared stay fully local — zero server calls, unaffected. Once shared, list mutations (add, edit, delete, purchase, recategorize) queue in the offline outbox when offline and flush to the server on reconnect. The server pushes updates to other household members' devices in near-real-time (extends the existing ShoppingHub SignalR mechanism, scoped per-household instead of one global group). Conflicting concurrent edits resolve last-write-wins, by timestamp, per item. Out of scope: passwords, email accounts, or any login flow; manual conflict-resolution UI; removing a member from a household / transferring ownership."

## Clarifications

### Session 2026-07-21

- Q: Does FR-007's "purchase" mutation type refer to a distinct field/action, or is it shorthand for a generic whole-item update? → A: Not distinct — item mutations sync as one generic whole-item update carrying whatever fields changed (e.g. `isPurchased` and/or `isStruck` together); FR-007's five verbs (add, edit, delete, purchase, recategorize) are descriptive shorthand for "any item-level change," not five separate sync code paths.
- Q: When a household member deletes an item that another member is concurrently editing, how does the conflict resolve? → A: Same last-write-wins rule as edit-vs-edit (FR-011), extended to this case by timestamp — whichever change has the later server-assigned timestamp wins; a later edit re-creates the item with the edited fields, a later delete leaves it deleted. No separate delete-specific rule and no manual prompt.
- Q: Does an invite need to be a real shareable deep-link, or is a plain code sufficient? → A: A plain code is sufficient — specifically a short 5-digit numeric code, shared by any channel (text, verbally, etc.) and manually entered on the joining device. No deep-link/URL handling is built.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Share a list via invite (Priority: P1)

A user with a local shopping list wants to let someone else (e.g. a partner) see and edit it, so they generate an invite from their device.

**Why this priority**: This is the entry point to the entire feature — without the ability to create an invite, no sharing can happen. It also carries the important side effect of promoting the list to server-authoritative, which every other story depends on.

**Independent Test**: Starting from a local-only list, trigger invite generation and verify the list is promoted to server-authoritative (a household with a stable ID exists server-side) and a 5-digit invite code is presented to the user.

**Acceptance Scenarios**:

1. **Given** a device with a local-only shopping list, **When** the user generates an invite for that list, **Then** the system creates a household record on the server with a stable ID and displays a 5-digit invite code to the user.
2. **Given** a list that has already been shared (household already exists), **When** the user generates another invite for the same list, **Then** the system reuses the existing household rather than creating a duplicate.

---

### User Story 2 - Join a shared list via invite (Priority: P2)

A second user receives a 5-digit invite code (shared by any channel — text, verbally, etc.) and manually enters it on their own device to gain access to the shared shopping list.

**Why this priority**: Sharing has no value until a second party can actually join; this is the second half of the MVP loop started in User Story 1.

**Independent Test**: On a separate device with no prior relationship to the household, enter a valid invite code and verify the device becomes a household member and the shared list's current contents appear on that device.

**Acceptance Scenarios**:

1. **Given** a valid invite code for a household, **When** a user enters it on a new device, **Then** that device is recorded as a member of the household and the shared list's items become visible on the device.
2. **Given** an invalid or unrecognized invite code, **When** a user attempts to join with it, **Then** the system rejects the attempt and clearly informs the user the code did not work.
3. **Given** a device that joins a household via invite, **When** the join completes, **Then** the list on that device is also server-authoritative (not left as a separate local copy).
4. **Given** an invite code that has already been redeemed by another device, or that is more than 1 hour old, **When** a user attempts to join with it, **Then** the system rejects the attempt as invalid, distinctly from an unrecognized code.

---

### User Story 3 - Real-time sync between members (Priority: P3)

Household members who are both online see each other's changes to the shared list appear automatically, without manually refreshing.

**Why this priority**: This is the main day-to-day value of sharing — seeing a household member's changes live — but it depends on Stories 1 and 2 already being in place.

**Independent Test**: With two devices joined to the same household and both online, make a change (add/edit/delete/purchase/recategorize an item) on one device and verify it appears on the other device without user action, and is not visible to devices in other households.

**Acceptance Scenarios**:

1. **Given** two devices that are members of the same household and both online, **When** one device adds, edits, deletes, purchases, or recategorizes an item, **Then** the other device reflects that change within a few seconds without manual refresh.
2. **Given** two devices belonging to different households, **When** one household's list changes, **Then** devices in the other household do not receive that update.

---

### User Story 4 - Offline mutations sync on reconnect (Priority: P4)

A household member edits the shared list while offline; their changes are preserved and delivered to the server and other members once connectivity returns.

**Why this priority**: Mobile connectivity is unreliable, and shared lists must not lose data or silently fail when a member is offline; this builds on the sync mechanism from Story 3.

**Independent Test**: With a device joined to a household, disable connectivity, make several list mutations, then restore connectivity and verify all mutations reach the server and propagate to other household members' devices.

**Acceptance Scenarios**:

1. **Given** a device that is a household member and currently offline, **When** the user adds, edits, deletes, purchases, or recategorizes items, **Then** those mutations are queued locally and the user can keep using the list without errors.
2. **Given** a device with queued offline mutations, **When** connectivity is restored, **Then** the queued mutations are sent to the server automatically, in the order they were made, without requiring user action.
3. **Given** queued mutations have been flushed to the server, **When** another household member's device is online, **Then** it receives those changes.

---

### User Story 5 - Conflicting concurrent edits resolve automatically (Priority: P5)

Two household members change the same item at close to the same time (e.g., one offline, one online, or both offline); the system picks a winner automatically so the list stays consistent without requiring either user to intervene.

**Why this priority**: Necessary for correctness once multiple members can mutate the same data, but it's a refinement of sync/outbox behavior already covered by Stories 3 and 4, so it can be validated last.

**Independent Test**: From two devices in the same household, make different edits to the same item with distinguishable timestamps (e.g., via offline queuing) and verify that after both changes reach the server, every device converges on the change with the later timestamp with no manual prompt.

**Acceptance Scenarios**:

1. **Given** two household members edit the same item while disconnected from each other, **When** both edits reach the server, **Then** the edit with the later timestamp is kept and the earlier one is discarded, with no conflict prompt shown to either user.
2. **Given** a conflict has been resolved by last-write-wins, **When** any household member's device next syncs, **Then** it displays the same winning state as every other member's device.

---

### Edge Cases

- What happens when a user attempts to join with an invite code that does not exist, has already been redeemed by another device, or has expired (past its 1-hour validity window)?
- What happens when a device that is already a member of one household attempts to join a different household's invite?
- What happens if the device that generated an invite loses connectivity before anyone else joins — does the invite still work once the household record exists?
- When a household member deletes an item that another member is concurrently editing, the same last-write-wins rule as edit-vs-edit conflicts applies (FR-011): whichever change has the later server-assigned timestamp wins — a later edit re-creates the item with its edited fields, a later delete leaves the item deleted. No manual prompt either way.
- How does the system behave when a device accumulates a large number of queued offline mutations before reconnecting — are all of them preserved and applied?
- What happens if a device attempts to generate an invite or join one while offline (both require reaching the server)?
- What happens to a joining device's pre-existing list content when it joins a household? Since there is only ever one shopping list per device (this app has no concept of multiple named lists), joining replaces that device's list outright rather than merging — the user must be warned before this happens, since it discards whatever was on the device beforehand.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: System MUST allow a device to generate a 5-digit invite code for one of its shopping lists, shareable via any channel and manually entered on the joining device — no deep-link/URL handling is required.
- **FR-002**: System MUST allow a device to join a shared list by entering a valid invite code.
- **FR-003**: Generating an invite MUST promote the associated list from local-only to server-authoritative, creating a household record on the server with a stable identifier if one does not already exist for that list.
- **FR-004**: Joining a list via a valid invite MUST associate the joining device with that invite's household, and the list MUST become server-authoritative on the joining device as well.
- **FR-005**: System MUST record membership as a distinct record linking a device identity to a household, modeled separately from the mechanism used to establish that identity, so additional identity types can be introduced later without restructuring membership.
- **FR-006**: System MUST make zero server/network calls for a shopping list that has never been shared.
- **FR-007**: Once a list is shared, the system MUST queue list mutations locally whenever the device is offline — additions, deletions, and whole-item field updates (covering edits, marking purchased/struck-through, and recategorizing as one generic update, not distinct mutation types — see Clarifications) — and MUST NOT block the user from continuing to use the list while offline.
- **FR-008**: System MUST automatically flush queued mutations to the server, in the order they were made, once connectivity is restored, without requiring user action.
- **FR-009**: System MUST push mutations made by one household member to other online household members' devices in near-real-time.
- **FR-010**: Real-time updates MUST be scoped per-household, so only members of a given household receive that household's updates.
- **FR-011**: When two household members make conflicting concurrent changes to the same item — whether edit vs. edit or delete vs. edit — the system MUST resolve the conflict automatically by keeping whichever change has the later timestamp (last-write-wins) and discarding the earlier one, without prompting either user; a later edit that follows a delete re-creates the item with the edited fields, and a later delete leaves the item deleted.
- **FR-012**: Invite codes MUST be single-use (become invalid immediately once redeemed by a device) and MUST expire automatically after 1 hour if unredeemed.
- **FR-013**: System MUST NOT require passwords, email accounts, or any login flow to generate or accept an invite.
- **FR-014**: System MUST NOT present any manual conflict-resolution UI; all conflicts resolve automatically per FR-011.
- **FR-015**: System MUST NOT provide functionality to remove a household member or transfer household ownership.

### Key Entities

- **Household**: Server-side entity that anchors a shared shopping list; has a stable identifier; created the first time a list is shared (via invite generation) and reused thereafter.
- **Membership**: A record linking a device identity to a household, kept separate from how that identity was established, so the identity mechanism can evolve independently.
- **Invite**: A 5-digit code generated by a household member that another device can redeem to join the household.
- **Shopping List**: Existing entity, extended with a reference to its household once shared; a list with no household reference remains purely local.
- **Outbox Entry**: A queued mutation — add, delete, or a whole-item update (covering edits, purchased/struck-through marking, and recategorizing as one generic update type) — recorded on-device while offline, awaiting delivery to the server once connectivity returns.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A user can generate an invite for their list and have it ready to share in under 30 seconds.
- **SC-002**: A user joining via a valid invite sees the shared list's existing contents on their device within 10 seconds of joining, given normal connectivity.
- **SC-003**: When both members are online, a change made by one household member is visible on another member's device within 5 seconds, at least 95% of the time.
- **SC-004**: 100% of mutations made while offline are delivered to the server and reflected on other members' devices within 30 seconds of the device regaining connectivity.
- **SC-005**: Shopping lists that are never shared make zero server calls, verified across all list operations (add, edit, delete, purchase, recategorize).
- **SC-006**: When two household members edit the same item concurrently, all devices converge on an identical final state 100% of the time, with no crashes, data loss, or duplicate items.

## Assumptions

- A device's identity persists for the lifetime of the app installation; reinstalling the app or clearing its data produces a new identity (consistent with "device that holds the invite code" as the initial identity type).
- Both generating an invite and joining via an invite require network connectivity at the moment of the action, since both create or read server-side state.
- A household is not limited to two members for v1; the out-of-scope items only exclude member removal and ownership transfer, not multi-member support.
- Timestamps used for last-write-wins comparison are assigned consistently enough (e.g., server-assigned on receipt) to produce the same ordering on every device.
- On-device AI categorisation continues to run locally regardless of a list's sharing state; sharing affects storage/sync only, per the project's local-first-by-default principle.
- This app has exactly one shopping list per device (there is no concept of multiple named lists); "the list" throughout this spec refers to that single list. A device's promotion to server-authoritative therefore applies to its one list outright, and joining a household replaces that list's contents rather than merging into a second, separate list.
- FR-007's synced mutation types (add, edit, delete, purchase, recategorize) are per-item. A device's bulk "clear all purchased items" action is not synchronized to other household members by this feature — it only affects the acting device's own view. Extending sync to bulk operations is deferred to a future iteration.
