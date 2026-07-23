# Feature Specification: Multi List Functionality

**Feature Branch**: `006-multi-list-functionality`

**Created**: 2026-07-22

**Status**: Draft

**Input**: User description: "we will add multi list functionality"

## Clarifications

### Session 2026-07-22

- Q: Does renaming/deleting a shared list need to sync live to other household members as new mutation types (beyond the existing item-level sync), or is that out of scope? → A: Yes, list rename and list delete become new synced mutation types, propagated to other household members the same way item mutations are today — but delete is further restricted to the list's owner: only the household member who shared the list may delete it, and when the owner deletes it, the list stops being shared and is removed from every other member's device too, not just the owner's.
- Q: When duplicating a shared list, does the duplicate inherit the source list's sharing/household state, or does it always start as a fresh local-only list? → A: Always local-only — a duplicate never inherits sharing, regardless of whether the source list was shared; the user can separately choose to share the copy afterward.
- Q: A design review surfaced a members drawer showing named people (typed name + email, no invite code) — but the real, already-shipped sharing mechanism has no accounts/names/emails at all, only an anonymous per-device id redeeming a 5-digit code. Should the members drawer show real device-based membership, or should the app grow real name/email invites? → A: Keep the real device-code mechanism unchanged, but let the owner assign a name to a share code at the moment they generate it (an input reading "Generate code for: ___"); whichever device later redeems that code is labeled with that owner-assigned name in the members drawer from then on. No accounts, emails, or identity verification are introduced — the name is just a label the owner picked, attached to one specific invite/membership.
- Q: A further design review showed a non-owner's context menu on a shared list with no "Manage categories" option at all (only "Leave list" + "Settings") — should non-owners still be able to reorder categories on a list they don't own? → A: No — match the design. "Manage categories" becomes owner-only, alongside "Delete list"/"Leave list".
- Q: The same review showed a non-owner has no way to see who else has access to a shared list (no members drawer, only a "shared by X" badge) — narrower than the spec's existing "any member can view read-only" rule. Which should it be? → A: Match the design — member-list visibility (the drawer) is owner-only; a non-owner only ever sees that a list is shared and by whom, never who else is on it.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Create and switch between multiple lists (Priority: P1)

A user who currently has one Shopping List (e.g. groceries) wants to keep a second, separate list for a different purpose (e.g. a hardware store run). From a new "Lists Home" screen — the app's top-level entry point, replacing today's fixed Shopping List tab — they create a new list, give it a name, and can switch back and forth between it and their existing list by tapping it, adding and managing Items on whichever list is active without the two lists' contents mixing.

**Why this priority**: This is the core value of the feature — without the ability to create and switch between distinct lists, there is no "multi list" functionality at all. Everything else (renaming, deleting, duplicating, per-list ordering) is secondary refinement.

**Independent Test**: Can be fully tested by creating a second list, adding Items to it, switching back to the first list, and confirming the first list's Items are unchanged and the second list's Items don't appear on it.

**Acceptance Scenarios**:

1. **Given** a user has one existing Shopping List with Items on it, **When** they create a new list and name it, **Then** the new list exists, is empty, and appears on Lists Home.
2. **Given** a user has two lists, **When** they add an Item while one list is active, **Then** the Item appears only on the active list, not the other.
3. **Given** a user is on Lists Home, **When** they single-tap a list row, **Then** the app opens that list and shows only its own Items, Categories, and strike-through states.
4. **Given** a user upgrades from a version of the app with only one list, **When** they open the app after upgrading, **Then** their existing list and all its Items appear intact as their first list on Lists Home.
5. **Given** a user is on Lists Home, **When** they press and hold a list row for a moment and drag it up or down, **Then** the list reorders relative to the others, using the same press-hold-then-drag mechanic already used to reorder Items and Categories within a list.
6. **Given** a user is on Lists Home, **When** they swipe a list row left or right, **Then** the row moves slightly in that direction, stops at a fixed maximum offset, and snaps back to its resting position with a brief shake — swiping a list row never deletes, completes, or otherwise acts on it.

---

### User Story 2 - Rename a list (Priority: P2)

A user wants to give their lists clear, distinguishable names (e.g. "Weekly Groceries", "Hardware Store") so they can tell them apart when switching between them.

**Why this priority**: Naming makes multiple lists usable in practice, but a user can still get value from User Story 1 with default/generic names, so this is a refinement rather than core functionality.

**Independent Test**: Can be fully tested by double-tapping a list on Lists Home to open its actions sheet, renaming it there, and confirming the new name is displayed everywhere the list is shown.

**Acceptance Scenarios**:

1. **Given** a user double-taps a list named "New List" on Lists Home, **When** the list's actions sheet opens and they change its name to "Hardware Store", **Then** the list is displayed as "Hardware Store" everywhere in the app.
2. **Given** a user attempts to rename a list to an empty name, **When** they confirm the change, **Then** the system rejects the empty name and keeps the previous name.

---

### User Story 3 - Delete a list (Priority: P3)

A user no longer needs one of their lists (e.g. a one-off event's shopping list) and wants to remove it, along with its Items, without affecting their other lists.

**Why this priority**: Deletion is a cleanup convenience that matters once a user has accumulated lists they no longer use; it isn't required for the feature to deliver its core value.

**Independent Test**: Can be fully tested by creating a second list, deleting it (from either Lists Home or from within the list itself), and confirming it and its Items no longer appear while the remaining list(s) are unaffected.

**Acceptance Scenarios**:

1. **Given** a user has two or more lists, **When** they choose "Delete list" — either from a list's double-tap actions sheet on Lists Home, or from the context menu while viewing that list — **Then** a confirmation dialog asks them to confirm before anything is removed.
2. **Given** a user confirms deletion, **When** the deletion completes, **Then** that list and all its Items are permanently removed, the user is returned to Lists Home if they were viewing the deleted list, and a brief undo option is offered immediately afterward, consistent with existing Item-deletion behavior.
3. **Given** a user has only one remaining list, **When** they delete it, **Then** it is removed like any other list, leaving the user with zero lists, and Lists Home shows an empty-state message inviting them to add a new one.
4. **Given** a list is shared with a household, **When** the member who shared it (its owner) deletes it, **Then** the list stops being shared and is removed from every other household member's device as well as the owner's own device.
5. **Given** a list is shared with a household, **When** a household member who is not that list's owner looks for a way to delete it, **Then** no delete option is offered to them for that list.

---

### User Story 4 - Duplicate a list (Priority: P4)

A user wants to reuse an existing list as the starting point for a new one — for example, copying last week's grocery list to start this week's, or carrying over only what wasn't purchased last time — without rebuilding it item by item.

**Why this priority**: Duplication is a convenience on top of the core create/switch/rename/delete capabilities; a user can still fully use multi-list functionality without it, so it's the lowest-priority slice.

**Independent Test**: Can be fully tested by duplicating an existing list in each of its modes and confirming the resulting new list's Items match what that mode promises, independently of the source list.

**Acceptance Scenarios**:

1. **Given** a user double-taps a list to open its actions sheet, **When** they choose to duplicate it, **Then** they are offered a choice of what to copy: the whole list, only unpurchased Items, only purchased Items, or an empty copy with no Items.
2. **Given** a user duplicates a list choosing "unpurchased items", **When** the duplicate is created, **Then** the new list contains only the Items that were not yet purchased on the source list, retains the source list's Categories, and appears on Lists Home as a separate, independently editable list.
3. **Given** a user duplicates a list, **When** the duplicate is created, **Then** editing either the source list or its duplicate afterward MUST NOT affect the other.
4. **Given** a user duplicates a list that is shared with a household, **When** the duplicate is created, **Then** the duplicate is local-only and unshared from the start, regardless of the source list's sharing state, and is not visible to any other household member unless the user separately chooses to share it.

---

### User Story 5 - See who a list is shared with, and remove someone (Priority: P5)

A user wants to tell at a glance which of their lists are shared, see who currently has access to a shared list, and — if they're the one who shared it — revoke a specific person's access without having to delete and re-share the whole list.

**Why this priority**: This is visibility and cleanup on top of sharing that already works from User Story 1's list-switching and the existing 005-list-sharing mechanics; a shared list is fully usable without it, so it's the lowest-priority slice, refining rather than enabling core functionality.

**Independent Test**: Can be fully tested by sharing a list with a second device, confirming the owner's device shows a clickable share icon on that list's Lists Home row and an in-list indicator when opened, opening the members drawer from the owner's device only, and confirming the second (non-owner) device instead shows a distinct, non-interactive "shared by" badge with no drawer access anywhere.

**Acceptance Scenarios**:

1. **Given** a list the user owns is shared with a household, **When** it is shown on their Lists Home, **Then** a small, tappable icon appears near its name indicating they've shared it; an unshared list shows no such icon.
2. **Given** the list's owner opens a list they've shared, **When** they view it, **Then** an indicator is shown (separate from the Lists Home row icon) confirming this list is shared, and tapping it opens the members drawer.
3. **Given** the owner taps that in-list sharing indicator, **When** it responds, **Then** a drawer opens listing the household members who currently have access to this list, each shown by the name the owner assigned their invite (see Scenario 7), not a raw device identifier.
4. **Given** the list's owner is viewing the members drawer, **When** they choose to remove a member, **Then** a confirmation pop-up asks them to confirm before anything changes.
5. **Given** the owner confirms removing a member, **When** the removal completes, **Then** that member's device loses the list entirely (it disappears from their Lists Home, along with its Items, the same way owner-deletion already removes a list from other members' devices).
6. **Given** a list was shared with the user by someone else, **When** it is shown on their Lists Home, **Then** a visually distinct badge (different icon/style than the owner's share icon) indicates the list isn't theirs to manage, but is not tappable and opens no drawer — they have no way to see who else, if anyone, also has access, and no name identifying the owner is shown anywhere.
7. **Given** the owner is sharing a list for the first time or inviting an additional person, **When** they generate a share code, **Then** they are first asked to assign a name for the person they intend to share it with (e.g. "Generate code for: ___"), and that name is rejected if left empty, matching the existing non-empty-name validation pattern used for lists (FR-005).
8. **Given** a share code carrying an assigned name is redeemed by another device, **When** the redemption completes, **Then** the owner's members drawer shows that device under the name the owner assigned to that code, not a device identifier or any email address — no account, email, or verification step is ever involved.
9. **Given** a household member who is not the list's owner, **When** they look for a "Share list" action to invite additional people, **Then** none is offered to them — only the owner can generate further share codes for a list.

---

### User Story 6 - Leave a shared list you don't own (Priority: P6)

A user who was added to someone else's shared list, and no longer wants it cluttering their Lists Home, wants to remove it from their own device without needing (or being able) to delete it for the owner or other members.

**Why this priority**: This is the non-owner's counterpart to User Story 3's owner-only delete; it matters once a user has accumulated shared lists they no longer want to see, but a shared list is fully usable without it.

**Independent Test**: Can be fully tested by joining a shared list on a second device, leaving it, and confirming it disappears only from that device while the owner and any other members are unaffected.

**Acceptance Scenarios**:

1. **Given** a user opens a list shared with them by someone else, **When** they open its context menu, **Then** they see "Leave list" and "Settings" — never "Manage categories" or "Delete list", which are owner-only.
2. **Given** a user chooses "Leave list" — from the context menu or the list's double-tap actions sheet — **When** the confirmation pop-up appears, **Then** it reads to the effect of "Are you sure? You'll lose access to this shared list," with Cancel and Leave options.
3. **Given** the user confirms leaving, **When** the action completes, **Then** the list and its Items are removed from their device only — the owner's device, and every other member's device, are completely unaffected.
4. **Given** a user is viewing a list they don't own, **When** they look for a "Delete list" option anywhere, **Then** none exists — only "Leave list" is offered, consistently in both the context menu and the double-tap actions sheet.

---

### User Story 7 - Join a shared list using a pasted code (Priority: P6)

A user who receives a 5-digit share code from someone wants to redeem it quickly, ideally by pasting the whole code at once rather than typing each digit into its own box.

**Why this priority**: Necessary for per-list sharing to be usable at all from the joining side, but the specific paste-friendly interaction is a UX refinement rather than a distinct capability — without it, the user could still type each digit individually.

**Independent Test**: Can be fully tested by opening Settings, finding "Accept shared list," and both typing and pasting a 5-digit code to confirm both paths work.

**Acceptance Scenarios**:

1. **Given** a user opens Settings, **When** they look for how to join a shared list, **Then** they find a "Shared lists" section with an "Accept shared list" entry, distinct from any per-list sharing action (since joining isn't tied to a list the user has yet).
2. **Given** the user taps "Accept shared list", **When** the entry sheet opens, **Then** they see 5 individual single-digit input boxes and an explanation that they should enter the 5-digit code someone sent them.
3. **Given** the user taps the first box and pastes a 5-digit code they copied elsewhere, **When** the paste completes, **Then** all 5 boxes are filled in one action, one digit per box in order, with focus landing on the last box — not just the first box receiving the whole pasted string.
4. **Given** the user instead types digits one at a time, **When** they enter a digit in a box, **Then** focus automatically advances to the next box; pressing backspace on an empty box moves focus back to and clears the previous box.
5. **Given** the user submits before all 5 digits are filled, **When** they try to continue, **Then** an inline error asks them to enter all 5 digits, and nothing is submitted.
6. **Given** a valid, unredeemed code is submitted, **When** redemption completes, **Then** the shared list appears as a new, additional entry on the user's Lists Home, alongside their existing lists — not replacing any of them.

---

### Edge Cases

- What happens when a user creates two lists with the same name? System allows it — names are a label, not a unique identifier, and lists remain distinguishable internally.
- What happens to a list's per-list Category ordering when a new Category is created globally? The new Category MUST appear on every list; its position within each list's ordering defaults to a consistent position (e.g. end of the list) until the user reorders it on that specific list.
- What happens when a user deletes or renames a Category from the Manage Categories screen opened from one particular list? Because Categories are a single global set (FR-011), the change applies to every list, not just the one it was opened from — e.g. deleting a Category reassigns affected Items to "Uncategorized" on every list where they occur, and the Category disappears from every list's Category screen, not only the one the user was viewing.
- What happens when a user deletes a Category that is still in use? Existing behavior is unchanged — Items reassign to the "Uncategorized" category on every list where they appear, consistent with today's single-list behavior.
- What happens when a shared (household) list is deleted by its owner? The list stops being shared, and it and all its Items are removed not only from the owner's device but from every other household member's device — this is a new list-level sync behavior, distinct from (and in addition to) the existing per-Item sync.
- What happens if a non-owner household member tries to delete a shared list? They are never offered a delete option for a list they don't own — "Delete list" is replaced by "Leave list" for them, both in the double-tap actions sheet and in that list's context menu (User Story 6).
- What happens when two household members rename the same shared list at nearly the same time? The same last-write-wins rule already used for concurrent Item edits applies: whichever rename has the later server-assigned timestamp wins.
- What happens when a user duplicates a list that is currently shared with a household? The duplicate is always local-only from creation, never automatically shared with that (or any) household, regardless of the source list's sharing state.
- What happens if a user has zero lists (e.g. immediately after deleting their last remaining list)? This is now a valid, if temporary, state: Lists Home shows an empty-state message inviting the user to add a new list (see User Story 3, Scenario 3), and the "Add a list" control remains available so they can immediately create one.
- What happens the very first time a user ever opens the app, with no pre-existing Shopping List to migrate? System creates one default Shopping List named "My List" so Lists Home is never empty on first use (distinct from the FR-009 upgrade case, which instead preserves the existing list's own name).
- What happens to in-flight AI categorisation or correction learning when items are added on different lists? Categorisation and correction learning are unaffected by which list an Item belongs to, since Categories remain a single global set shared across all lists.
- What happens when a user swipes a list row on Lists Home? Nothing structural — the swipe is purely a bounded visual "tease" that always reverts; no delete, complete, or other action is ever bound to swiping a list row (unlike swiping an Item or Category row within a list, which does have bound actions).
- What happens if the owner tries to remove themselves from the members drawer? They are not offered a remove control for their own entry — leaving or transferring ownership is not supported (an owner who no longer wants a shared list uses "Delete list" instead, which removes it for everyone, per FR-020/FR-022).
- What happens on the removed member's device if they're actively viewing the list at the moment they're removed? The list disappears from their device the same way it does when the owner deletes the whole list (FR-022) — the removed member is returned to Lists Home if they were viewing it.
- What happens if a non-owner member tries to reach a remove control some other way (e.g. by guessing at a gesture)? There is none to reach — the remove control is never rendered for a non-owner viewer, not merely hidden behind a permission check after the fact.
- What happens if the owner tries to generate a share code without assigning it a name? The system rejects it, the same way an empty list name is rejected (FR-005) — a name is required before a code can be generated.
- What happens if the owner generates a second share code (to invite a second person) before the first code is redeemed? Each generated code carries its own separately assigned name, independent of any other outstanding or already-redeemed code for that list.
- What is shown for the list's owner in their own members drawer? Their own row is labeled "(You)"/"(Owner)" rather than an assigned name, since they were never invited via a code themselves.
- What happens if a non-owner tries to reorder Categories on a shared list? "Manage categories" is not offered to them at all — it's owner-only, alongside "Delete list" (Edge Case above); a non-owner cannot set a per-list Category order for a list they don't own.
- What happens if a non-owner looks for a way to see who else has access to a shared list? There is none — no members drawer, no clickable indicator; they can see only that it's shared and who the owner is (the Lists Home badge), never a list of other members.
- What happens if the user who left a shared list wants access again? They must be given a new share code by the owner and redeem it again (User Story 7) — leaving does not preserve any special rejoin path.
- What happens if a user pastes more than 5 digits, or pastes non-digit characters, into the join-code entry? Non-digit characters are stripped and only the first 5 remaining digits are used to fill the boxes; anything beyond 5 digits is ignored.
- Does a non-owner ever see the owner's name anywhere? No — the owner has no self-assigned display name in this feature (only invitees get an owner-assigned label, FR-029, visible solely in the owner's own members drawer); a non-owner's "shared with me" badge (FR-031) signals ownership-by-someone-else through icon alone, never a name.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: System MUST allow users to create a new Shopping List with a user-provided name.
- **FR-002**: System MUST allow users to view the set of all Shopping Lists they have created.
- **FR-003**: System MUST allow users to switch which Shopping List is active, and MUST show only the active list's Items for viewing and editing.
- **FR-004**: System MUST scope every Item to exactly one Shopping List; an Item added on one list MUST NOT appear on any other list.
- **FR-005**: System MUST allow users to rename an existing Shopping List, and MUST reject empty or whitespace-only names.
- **FR-006**: System MUST allow users to delete a Shopping List, permanently removing that list and all Items belonging to it.
- **FR-007**: System MUST allow a user to delete their last remaining Shopping List; when doing so leaves the user with zero Shopping Lists, Lists Home MUST show an empty-state message inviting the user to add a new list, distinct in wording from — but consistent in tone and placement with — the existing empty-state message shown when a Shopping List itself has no Items.
- **FR-008**: System MUST preserve each Shopping List's Items, strike-through state, and pending-delete/undo state independently — actions taken on one list MUST NOT affect another list's state.
- **FR-009**: On first run after this feature is available, System MUST migrate a user's pre-existing single Shopping List into their first named Shopping List, preserving all of its Items without data loss.
- **FR-010**: System MUST clearly indicate to the user which Shopping List is currently active.
- **FR-011**: Categories MUST remain a single set shared across all of a user's Shopping Lists — a Category created, renamed, or deleted applies identically on every list, and on-device AI categorisation and correction learning MUST behave the same regardless of which list an Item is added to.
- **FR-012**: System MUST allow each Shopping List to define its own independent display order for Categories, so the same set of Categories can appear in a different order on different lists.
- **FR-013**: Sharing a Shopping List with a household MUST be a per-list action — a user MUST be able to share one Shopping List while keeping other Shopping Lists local-only and unshared, consistent with the local-first-by-default/opt-in-sync principle applied at the individual list level.
- **FR-014**: System MUST replace the existing fixed three-tab bottom navigation (Shopping List / Categories / Settings) with a single navigational stack rooted at a "Lists Home" screen: Lists Home → an opened Shopping List → that list's Manage Categories screen. Settings MUST remain reachable from every screen in this stack via a context menu rather than a persistent tab.
- **FR-015**: On Lists Home, System MUST support: single tap to open a list; double tap to open that list's actions (name, share, duplicate, delete); a press-and-hold-then-drag gesture to reorder lists, matching the existing press-and-hold-then-drag gesture used to reorder Items and Categories within a list; and a bounded, always-reverting swipe "tease" on a list row that never triggers deletion, completion, or any other action.
- **FR-016**: While viewing an open Shopping List, System MUST provide a context menu; for a list the user owns (including any unshared list, which has no owner distinction to apply), it MUST offer "Manage categories", "Delete list", and "Settings" — choosing "Manage categories" navigates to a Categories screen for reordering that list's Category display order, and choosing "Delete list" goes directly to the delete confirmation (FR-018) without an intermediate sheet. For a list shared with the user by someone else, it MUST instead offer "Leave list" and "Settings" only — never "Manage categories" or "Delete list" (FR-031, FR-033).
- **FR-017**: Adding, renaming, or deleting a Category from the Manage Categories screen MUST apply globally across every Shopping List (per FR-011), regardless of which list's context menu was used to reach that screen; only the display *order* of Categories (FR-012) is scoped to the list the screen was opened from.
- **FR-018**: Deleting a Shopping List — whether initiated from a list's double-tap actions sheet or from that list's own context menu — MUST show a confirmation dialog before any data is removed, and MUST offer a brief undo action immediately after deletion completes, consistent with existing Item-deletion behavior.
- **FR-019**: System MUST allow a user to duplicate an existing Shopping List into a new, independent list, letting the user choose to copy: the whole list, only unpurchased Items, only purchased Items, or an empty copy with no Items; the duplicate MUST carry over the source list's Categories and MUST NOT be affected by subsequent edits to the source list, or vice versa. The duplicate MUST always be created local-only and unshared, regardless of the source list's sharing state; sharing the duplicate, if desired, is a separate, subsequent user action.
- **FR-020**: When a Shopping List is shared with a household, the household member who performed the share action becomes that list's owner; System MUST restrict the "Delete list" action to that owner and MUST NOT offer it to any other household member for that list.
- **FR-021**: Renaming a Shopping List and deleting a Shopping List MUST each sync to other household members as new list-level mutation types on top of the existing item-level sync (add/edit/delete/purchase/recategorize), using the same last-write-wins conflict handling already used for concurrent Item changes.
- **FR-022**: When a shared Shopping List's owner deletes it, the deletion MUST propagate to every other household member's device, removing the list and all its Items there as well as on the owner's own device — not merely unsharing it while leaving a local copy behind for other members.
- **FR-023**: On the very first launch of the app — a fresh install with no pre-existing Shopping List to migrate (distinct from the upgrade case in FR-009) — System MUST create one default Shopping List named "My List", so Lists Home is never empty on first use.
- **FR-024**: On Lists Home, System MUST show a small icon on a Shopping List's row when the user owns that list and has shared it, distinct in icon/style from the badge in FR-031, and MUST NOT show either badge for a local-only, unshared list.
- **FR-025**: While viewing an open Shopping List the user owns and has shared, System MUST show a tappable indicator confirming it is shared; tapping it MUST open a drawer listing the household members who currently have access to that list, each shown by their assigned name (FR-030) rather than a raw device identifier. This indicator and drawer are owner-only (FR-035) — a list shared with the user by someone else shows neither.
- **FR-026**: The members drawer MUST offer a "remove member" control for every member other than the owner themselves (the drawer itself being owner-only per FR-025/FR-035 makes further per-viewer gating unnecessary).
- **FR-027**: Removing a member MUST show a confirmation pop-up before the removal takes effect.
- **FR-028**: Once confirmed, removing a member MUST revoke that member's access to the Shopping List, removing the list and its Items from their device — the same effect as owner-deletion (FR-022) has on other members, scoped here to one specific member rather than everyone. This supersedes 005-list-sharing's FR-015 exclusion ("System MUST NOT provide functionality to remove a household member") for the list's owner only; that feature's exclusion of ownership *transfer* is unaffected and remains in place — there is still no way to make another member the owner.
- **FR-029**: When the owner generates a share code (whether sharing a list for the first time or inviting an additional person to an already-shared list), System MUST require them to assign a name for the intended recipient before the code is generated, and MUST reject an empty name the same way FR-005 rejects an empty list name.
- **FR-030**: Once a share code is redeemed, the members drawer MUST display that member under the name assigned to the code they redeemed (FR-029) — not a device identifier, account name, or email address; no user account, email delivery, or identity verification is introduced by this feature.
- **FR-031**: On Lists Home, System MUST show a distinct, non-interactive badge (different icon/style than FR-024's) on a Shopping List's row when that list was shared with the user by someone else, distinguishing "a list I own and shared" from "a list shared with me"; this badge MUST NOT open any drawer or view of other members when tapped, and MUST NOT display the owner's name — no owner-identifying name is shown anywhere on a non-owner's device (consistent with there being no account/name system for the owner's own identity, only for the label the owner assigns to each invite, FR-029).
- **FR-032**: "Manage categories" MUST be owner-only, matching "Delete list" (FR-020) — a list shared with the user by someone else MUST NOT offer "Manage categories" in its context menu or anywhere else; only the list's owner may set its per-list Category order (FR-012).
- **FR-033**: For a list shared with the user by someone else, System MUST offer "Leave list" wherever "Delete list" would otherwise appear (context menu and double-tap actions sheet) instead of "Delete list" itself, which MUST NOT be offered to a non-owner. Choosing "Leave list" MUST show a confirmation pop-up before taking effect.
- **FR-034**: Once confirmed, leaving a shared list MUST remove that list and its Items from the leaving member's device only — it MUST NOT affect the owner's device, any other member's device, or the underlying shared data in any way.
- **FR-035**: Only a Shopping List's owner MUST be able to generate additional share codes (invite further people) for that list; a non-owner member MUST NOT be offered a "Share list" action for a list they don't own.
- **FR-036**: Settings MUST include a "Shared lists" section with an "Accept shared list" entry; activating it MUST present 5 individual single-digit input boxes for entering a share code. Pasting a multi-digit value into any one box MUST distribute its digits across all boxes in order starting from the first (not merely insert the whole pasted string into one box), stripping non-digit characters and using at most the first 5 digits; typing a digit MUST auto-advance focus to the next box; backspace on an empty box MUST move focus to and clear the previous box; submitting with fewer than 5 digits filled MUST show an inline validation error rather than submitting.

### Key Entities *(include if feature involves data)*

- **Shopping List**: A named, distinct list of Items a user intends to buy. A user has one or more Shopping Lists, shown on the Lists Home screen; opening one makes it "active" for viewing/editing. Each Shopping List has its own name, its own independent Category display order, and its own sharing state (local-only or shared with a household). When shared, a Shopping List also has an owner — the household member who shared it — who alone may delete the list or remove another member from it; it draws Items' Categories from the single shared Category set.
- **Membership** (visible, not new as data — see 005-list-sharing): the association between a household member and a shared Shopping List. This feature makes membership visible to the owner for the first time (the members drawer, FR-025) and revocable by the owner (FR-026/FR-028) — 005 already tracked membership internally but exposed no UI for viewing or changing it. Visibility is owner-only (FR-025/FR-035): a non-owner member never sees who else holds a Membership on the same list, only that the list is shared and by whom (FR-031).
- **Item**: Unchanged in nature (name, Category, quantity, unit, note, strike-through/purchased state) but now belongs to exactly one Shopping List rather than to a single implicit device-wide list.
- **Category**: Unchanged as a single set shared across all Shopping Lists; gains a per-list display-order association (which list shows it in which position) without becoming per-list in identity, name, or assignment logic. Adding, renaming, or deleting a Category always affects the global set, no matter which list's Manage Categories screen was used to do it.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Users can create a new Shopping List and begin adding Items to it in under 15 seconds.
- **SC-002**: Switching the active Shopping List updates the displayed Items in under 1 second, with no perceptible lag.
- **SC-003**: 100% of Items remain correctly scoped to their own Shopping List — no Item ever appears on, or is editable from, a list it wasn't added to.
- **SC-004**: 100% of existing users retain all pre-existing Shopping List Items, intact and unmodified, as their first list after upgrading to this feature.
- **SC-005**: Users can rename or delete a Shopping List in under 10 seconds without needing external help.
- **SC-006**: A Shopping List's Category display order remains independently customizable per list, verified by setting two different orders on two lists and confirming both persist correctly across app restarts.
- **SC-007**: From any screen in the app, a user can reach Settings in no more than 2 taps, matching the ease of the dedicated tab it replaces.
- **SC-008**: Users can duplicate an existing list and start editing the copy in under 15 seconds, without needing to re-enter any Items by hand.
- **SC-009**: A brand-new install always presents at least one usable, named list immediately on first open, with zero setup steps required before the user can start adding Items.
- **SC-010**: A user can identify which of their lists are shared at a glance from Lists Home, without opening any of them, and distinguish "shared by me" from "shared with me by someone else" 100% of the time by icon alone.
- **SC-011**: A list's owner can remove a member and have that member's device lose access within a few seconds of the owner's device reconnecting, matching the propagation speed already established for owner-deletion.
- **SC-012**: A non-owner can leave a shared list in under 10 seconds, with zero effect measurable on the owner's or any other member's device.
- **SC-013**: A user can redeem a 5-digit share code by pasting it once, without manually correcting any digit, in under 5 seconds from opening "Accept shared list."

## Assumptions

- Existing users with one Shopping List will have it automatically migrated to become their first list, named "Shopping List" (there was no name field to preserve pre-feature — the single implicit list had no stored name), with no manual migration step required (FR-009). A genuinely new install with no existing list instead gets one default list named "My List" (FR-023) — the two cases are distinct and use different default names.
- There is no fixed upper limit on the number of Shopping Lists a user can create; performance at very large counts (e.g. hundreds of lists) is out of scope for this feature.
- Duplicate Shopping List names are permitted; lists are distinguished internally rather than requiring unique names.
- Categories remain global in identity and assignment (per the user's explicit choice), so the Manage Categories screen's add/rename/delete controls act on the global Category set; only the per-list ordering control is scoped to a single list.
- Per-list sharing (per the user's explicit choice) builds on the existing household-sharing mechanism from the list-sharing feature, applied to an individual Shopping List rather than to the whole device.
- The existing list-sharing feature's data model (Household/Membership) has no owner concept today — it treats all household members as equal peers. This feature introduces list ownership (FR-020) as a new, minimal concept: whichever member shared a given list is recorded as its owner, used to gate the "Delete list" action, member removal (FR-026/FR-028), "Manage categories" (FR-032), member-list visibility (FR-025/FR-035), and generating further share codes (FR-035/FR-013's invite flow). It deliberately supersedes only the member-removal half of 005-list-sharing's FR-015 exclusion, and only for the owner acting on someone else — ownership transfer remains unsupported, and it does not add any broader role/permission system beyond this single owner/non-owner distinction; every owner-gated action listed here is a specific, named exception to that distinction, not a general permissions framework.
- "Leave list" (FR-033/FR-034) is a new capability with no 005-list-sharing precedent to supersede — 005 had no multi-list concept, so there was never a "the list I'm on isn't mine, let me detach from it" scenario for it to have addressed either way. It is purely local to the leaving device (removes a Membership and the local list copy) and never propagates to, or otherwise affects, the owner or other members.
- The app still has no user-account, email, or verified-identity system — membership remains anonymous and per-device (`deviceId`) underneath. What changes is a lightweight, owner-assigned label (FR-029/FR-030): a plain string the owner types when generating a share code, carried onto whichever device redeems that code, shown in the members drawer instead of a raw device identifier. This is a display label, not an identity — it isn't verified, isn't tied to an email or account, and is only as trustworthy as the owner's own bookkeeping (e.g. nothing stops two different people from redeeming codes the owner both happened to label the same thing).
- The three-tab bottom navigation (Shopping List / Categories / Settings) is being deliberately removed as part of this feature (per the user's explicit choice) in favor of the Lists Home-rooted stack described in FR-014; this is a breaking navigation change to the existing app shell, not an additive one.
- The `CONTEXT.md` ubiquitous-language statement "There is only ever one list per device" reflects pre-feature reality and will need updating once this feature ships; that documentation update is a follow-up housekeeping task, not a functional requirement of this spec.
