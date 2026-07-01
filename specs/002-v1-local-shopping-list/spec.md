# Feature Specification: Smart Shopping List v1 (Local-Only)

**Feature Branch**: `002-v1-local-shopping-list`

**Created**: 2026-06-30

**Status**: Draft

**Input**: User description: "Smallest shippable slice of the food manager app for an initial Google Play Store release. Local-only shopping list with on-device AI categorisation, no backend, no auth, no voice. Voice and AI-linked features described in 001-voice-shopping-list are deferred to a later spec; this spec narrows scope to ship quickly and supersedes 001 for the v1 release."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Add and Auto-Categorise an Item (Priority: P1)

A user types the name of an item they want to buy. The app adds it to the shopping list and automatically places it under the category it believes the item belongs to, using an on-device AI model.

**Why this priority**: This is the core loop of the app — without it, there is no shopping list. Auto-categorisation is the key differentiator from a plain list app.

**Independent Test**: Fully testable by typing an item name and verifying it appears on the list under a sensible category without any further input. Delivers a complete, usable shopping list app on its own.

**Acceptance Scenarios**:

1. **Given** the user is on the shopping list screen, **When** they type "Milk" and confirm, **Then** "Milk" appears on the list under the category the on-device model assigns (e.g. "Dairy") without any confirmation step.
2. **Given** an item name the model has not seen before (e.g. "Oat milk"), **When** it is added, **Then** the model still assigns it to the best matching existing category rather than failing or leaving it uncategorised.
3. **Given** the list has items in multiple categories, **When** the user views the list, **Then** items are grouped under category headings shown in the user-defined category order.

---

### User Story 2 - Correct a Category by Dragging (Priority: P2)

A user disagrees with the category the AI assigned to an item and drags the item into a different category.

**Why this priority**: Auto-categorisation will sometimes be wrong; the user must have an immediate, low-friction way to fix it for the app to feel trustworthy.

**Independent Test**: Testable by adding an item, dragging it to a different category, and confirming it now displays under the new category.

**Acceptance Scenarios**:

1. **Given** an item is shown under category A, **When** the user drags it onto category B, **Then** the item moves to and persists under category B.
2. **Given** an item has been manually moved to a category, **When** the app is restarted, **Then** the item remains under the manually assigned category.
3. **Given** an item is moved to a different category, **When** later items with the same name are added, **Then** the AI model is unaffected by the correction (no learning in v1 — see Assumptions).

---

### User Story 3 - Tick Off or Remove an Item While Shopping (Priority: P1)

A user is in the shop and wants to either mark an item as noted without losing it from the list (tap), or remove it entirely (swipe).

**Why this priority**: This is the moment-of-use interaction that makes the app usable as an actual shopping companion, not just a list editor.

**Independent Test**: Testable by tapping an item to see a strike-through applied, and swiping an item to see it deleted with an undo option, both without any additional confirmation tap.

**Acceptance Scenarios**:

1. **Given** an item is on the list, **When** the user taps it, **Then** a strike-through is applied and the item remains visible on the list in its category.
2. **Given** an item already has a strike-through, **When** the user taps it again, **Then** the strike-through is removed.
3. **Given** an item is on the list, **When** the user swipes it left or right, **Then** the item is deleted immediately with no intermediate confirmation button.
4. **Given** an item has just been deleted by swipe, **When** the undo affordance is shown, **Then** tapping it restores the item to its previous category and position within the undo display window.
5. **Given** the undo affordance times out without being tapped, **When** the timeout elapses, **Then** the deletion becomes permanent.

---

### User Story 4 - Manage Categories (Priority: P2)

A user adds, edits, deletes, and reorders their categories to match how they think about their shopping.

**Why this priority**: Categories are user-owned in this app; without management the auto-categorisation has nowhere meaningful to place items.

**Independent Test**: Testable entirely within the existing Categories screen by creating, renaming, deleting, and reordering categories and confirming the shopping list reflects the changes.

**Acceptance Scenarios**:

1. **Given** the user is on the Categories screen, **When** they create a new category, **Then** it becomes available for items to be categorised into (by AI or by drag).
2. **Given** multiple categories exist, **When** the user reorders them, **Then** the shopping list screen displays categories in the new order.
3. **Given** a category is deleted, **When** it previously contained items, **Then** the user is prompted to confirm before the items are reassigned or affected (exact reassignment behaviour matches existing Categories screen behaviour, which is unchanged in this spec).

---

### User Story 5 - View an Empty List (Priority: P3)

A new user, or a user who has cleared their entire list, sees clear guidance on what to do next instead of a blank screen.

**Why this priority**: First impression and ongoing usability after a full shop; low cost to deliver, meaningfully improves perceived completeness.

**Independent Test**: Testable by deleting all items from the list and confirming an empty-state prompt with a clear call to action is shown.

**Acceptance Scenarios**:

1. **Given** the shopping list has no items, **When** the user views the list screen, **Then** an empty-state message and a clear way to add the first item are displayed instead of a blank list.

---

### Edge Cases

- What happens when the on-device model cannot confidently classify an item? → It is still assigned to its single best-matching category; there is no "Uncategorised" bucket in v1.
- What happens if the app is opened with no categories defined at all? → The add-item flow and categorisation have no destination category; this is not expected to occur because the app ships with a seeded default set of categories (existing seed data is retained).
- What happens to in-progress swipe-undo state if the user navigates away from the list screen? → The undo window is cancelled and the deletion is treated as permanent on navigation away.
- What happens if the user types a duplicate item name? → The item is added as a second entry; deduplication is out of scope for v1.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The app MUST allow a user to add an item to the shopping list by typing its name.
- **FR-002**: The system MUST automatically assign every newly added item to one category using an on-device AI model (TinyBERT-4 via ONNX Runtime), without requiring user confirmation.
- **FR-003**: The system MUST allow the user to override an item's assigned category by dragging the item to a different category.
- **FR-004**: The system MUST NOT use category corrections to retrain or adjust the AI model in v1; correction events MUST be stored locally for potential future use.
- **FR-005**: The shopping list screen MUST display items grouped under category headings, ordered according to the user-defined category order from the Categories screen.
- **FR-006**: Within a category, items MUST be displayed in the order they were added.
- **FR-007**: Users MUST be able to tap an item to apply or remove a strike-through visual state without removing it from the list.
- **FR-008**: Users MUST be able to swipe an item (left or right) to delete it immediately, with no intermediate confirmation step.
- **FR-009**: Following a swipe-delete, the system MUST show a temporary undo affordance that restores the item if tapped within the display window.
- **FR-010**: The Categories screen MUST continue to support creating, renaming, deleting, and reordering categories as it currently does.
- **FR-011**: The shopping list screen MUST display an empty-state message with a call to action when it contains no items.
- **FR-012**: The Settings screen MUST display only the current application version number; no other settings are present in v1.
- **FR-013**: All shopping list, category, and correction data MUST be stored locally on-device; the system MUST NOT depend on a backend API or network connection for any v1 functionality.
- **FR-014**: The app MUST NOT require user authentication or account creation in v1.
- **FR-015**: The app MUST NOT expose voice assistant integration (Alexa, Google) in v1; existing voice-related code MUST be retained but unused.

### Key Entities

- **Shopping List Item**: name, assigned Category reference, strike-through state, created timestamp/order.
- **Category**: name, display sort order, user-managed (matches existing Categories screen model — unchanged by this spec).
- **Category Correction**: item name, original category, corrected category, timestamp — stored for potential future model improvement, not consumed in v1.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A user can add an item and see it correctly grouped under a category within 1 second, with no network round-trip.
- **SC-002**: A user can delete an item via a single swipe gesture with no additional taps required.
- **SC-003**: The app functions fully with the device in airplane mode, since v1 has no backend dependency.
- **SC-004**: The app is installable from the Google Play Store as "Smart Shopping List" and usable end-to-end (add, categorise, correct, tick off, delete, manage categories) without any account sign-up.
- **SC-005**: A new user with an empty list is shown clear next-step guidance rather than a blank screen.

## Assumptions

- Voice assistant integration, multi-user sharing, authentication/SSO, weekly meal planning, and recipe suggestions described in `001-voice-shopping-list` and `thoughts.md` are explicitly out of scope for this spec and deferred to future specs.
- The existing `.NET` API and Alexa/Google webhook controllers are retained in the codebase but not built against or exercised by v1. SignalR service code and the offline banner have been removed from the mobile app as the app is fully local and never connects to a backend.
- TinyBERT-4 runs on-device via ONNX Runtime; categories are a fixed, user-managed list rather than AI-generated.
- The app supports a single local user on a single device; there is no concept of a shared or synced list in v1.
- The existing Categories screen behaviour (creation, rename, delete, reorder) is considered correct as-is and is not modified by this spec.
- App icon and Play Store listing name ("Smart Shopping List") are finalized; icon asset is `simple-basket-1024.png`.
