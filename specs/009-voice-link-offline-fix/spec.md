# Feature Specification: Voice-Link Offline Fix

**Feature Branch**: `009-voice-link-offline-fix`

**Created**: 2026-08-18

**Status**: Draft — partly superseded by the spec 012 follow-up (see `specs/012-alexa-connect-experience/spec.md` → "Follow-up fixes"): for the Alexa-status path, a connectivity listener now exists and reconnection auto-retries, and the manual "Retry" control is gone from the Lists Home drawer. The core rule (local data always renders immediately; network calls never block the UI) still holds.

**Input**: User description: "Fix voice-link status fetch hanging offline on shared/linked lists. When a shared or voice-linked shopping list is opened (or its action menu is opened, or Settings loads Alexa status) while offline, the app currently shows an infinite loading spinner because the background voice-link-status network call is unguarded and blocks clearing the loading state. Local list data (categories/items/settings) already loads fine from on-device JSON and should always render immediately regardless of network state."

## Clarifications

### Session 2026-08-18

- Q: What happens if the failure dialog is dismissed via the back button or by tapping outside it, rather than tapping "OK" or "Retry"? → A: Treated the same as "OK" — dialog closes and the status icon hides.
- Q: In the list's action menu, where does the voice-link failure icon/affordance appear when the status check fails? → A: Inline on the voice-link menu item itself — a small trailing status icon on that row; tapping the row (or icon) opens the failure dialog instead of performing the designate/unlink action.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Open a shared/voice-linked list while offline (Priority: P1)

A user opens a shopping list that has previously been shared with another household member or linked for voice assistant control, while their device has no internet connection.

**Why this priority**: This is the reported bug. The list currently never finishes loading, making the app appear broken and leaving the user unable to see or edit items they already have stored on the device.

**Independent Test**: With airplane mode enabled, open a shared or voice-linked list. Verify the list's items and categories appear immediately, and the screen never gets stuck on a loading state.

**Acceptance Scenarios**:

1. **Given** a shared/voice-linked list with items stored locally, **When** the user opens it with no network connection, **Then** the list's categories and items appear immediately without waiting on any network response.
2. **Given** the list has opened and its local data is showing, **When** the background voice-link status check is in progress, **Then** a small loading indicator appears in the list's top navigation bar.
3. **Given** the background voice-link status check fails due to no connection, **When** the failure occurs, **Then** the loading indicator is replaced by a small status icon, and the list otherwise remains fully usable (items can be added, edited, checked off, deleted).
4. **Given** the failure status icon is showing, **When** the user taps it, **Then** a dialog appears explaining that the voice-link sync attempt failed due to a connection error, in plain non-technical language, offering "OK" and "Retry" actions.
5. **Given** the failure dialog is showing, **When** the user taps "OK", **Then** the dialog closes and the status icon is hidden.
6. **Given** the failure dialog is showing, **When** the user taps "Retry", **Then** the dialog closes, the loading indicator reappears, and the voice-link status check is attempted again.
7. **Given** the background voice-link status check succeeds, **When** it completes, **Then** the loading indicator simply disappears with no additional confirmation shown.

---

### User Story 2 - Open a list's action menu while offline (Priority: P2)

A user taps the per-list action menu (rename/duplicate/delete/share/voice-link options) on a shared or voice-linked list while offline.

**Why this priority**: The same unguarded network call exists here; without a fix, tapping the menu can hang indefinitely, blocking access to actions that have nothing to do with voice-link status (rename, duplicate, delete, share).

**Independent Test**: With airplane mode enabled, tap the action menu (⋮) on a shared or voice-linked list. Verify the menu opens without hanging, with non-voice-link actions fully usable.

**Acceptance Scenarios**:

1. **Given** a shared/voice-linked list, **When** the user opens its action menu with no network connection, **Then** the menu opens without delay, defaulting the voice-link designation status to "not designated."
2. **Given** the menu opened despite the voice-link status check failing, **When** the user looks at the voice-link-related menu item, **Then** that row shows a small trailing status icon in place of its normal state, and tapping the row (or icon) opens the same explanatory failure dialog pattern from User Story 1 instead of performing the designate/unlink action.
3. **Given** the action menu is open, **When** the user chooses rename, duplicate, delete, or share, **Then** the action proceeds normally, unaffected by the voice-link status failure.

---

### User Story 3 - Existing correct behavior in Settings is preserved (Priority: P3)

A user views the Settings page's Alexa/voice-link status section while offline.

**Why this priority**: Lowest priority because this already behaves correctly today; it is included to confirm no regression is introduced and to document the existing pattern this feature's fix is modeled on.

**Independent Test**: With airplane mode enabled, open Settings while signed in. Verify a friendly error message appears (not a hang), and the rest of the Settings page remains usable.

**Acceptance Scenarios**:

1. **Given** the user is signed in and offline, **When** Settings attempts to load the voice-link status, **Then** a friendly error message is shown and the page does not hang.

---

### Edge Cases

- What happens if the connection returns while the failure icon/dialog is showing but before the user taps Retry? The status remains "failed" until the user manually retries or leaves and reopens the list — no automatic background retry occurs.
- What happens if the user taps "Retry" and the retry also fails? The loading indicator reappears briefly, then reverts to the failure icon; the user can tap it again to see the dialog and retry again.
- What happens on a list that has never been shared or voice-linked? No network call is made at all; the list loads purely from local data, as it does today.
- What happens if the user is not signed in to a Google account? No voice-link status check occurs regardless of the list's sharing state; no indicator is shown.
- What happens if the request fails for a reason other than connectivity (e.g. a slow response that times out, or a server error)? The same failure icon/dialog pattern applies, using the same generic connection-error framing.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: When a shared or voice-linked list is opened, the system MUST display that list's locally stored categories and items immediately, without waiting for any network response.
- **FR-002**: The system MUST perform the voice-link status check as a background operation that cannot prevent the list screen from finishing its initial load.
- **FR-003**: The system MUST show a small loading indicator in the list's top navigation bar while the background voice-link status check is in progress.
- **FR-004**: The system MUST remove the loading indicator with no further confirmation when the background check succeeds.
- **FR-005**: The system MUST replace the loading indicator with a small status icon when the background check fails, without disrupting the rest of the list screen.
- **FR-006**: The system MUST, when the user taps the failure status icon, show a dialog with a plain-language explanation that the sync attempt failed due to a connection error.
- **FR-007**: The failure dialog MUST offer an "OK" action that dismisses the dialog and hides the status icon, and a "Retry" action that dismisses the dialog, re-shows the loading indicator, and re-attempts only the voice-link status check. Dismissing the dialog any other way (back button, tapping outside) MUST behave the same as "OK".
- **FR-008**: The system MUST NOT automatically retry the voice-link status check in the background (e.g. on connectivity restoration) — retries occur only via explicit user action (tapping "Retry") or by reopening the list, which re-runs the full load.
- **FR-009**: When the per-list action menu is opened on a shared/voice-linked list, the system MUST open the menu even if the voice-link status check fails, defaulting the voice-link designation to "not designated" so non-voice-link actions (rename, duplicate, delete, share) remain available.
- **FR-010**: The action menu MUST surface the same failure icon/dialog pattern for its voice-link-specific option when the status check fails, shown inline as a trailing status icon on that menu item; tapping the item (or icon) while in the failed state MUST open the failure dialog instead of performing the designate/unlink action.
- **FR-011**: The system MUST NOT change behavior for lists that have never been shared or voice-linked — these MUST continue to load purely from local data with no network dependency.
- **FR-012**: The system MUST preserve the existing Settings page behavior, where a failed voice-link status check shows a friendly error message without blocking the rest of the page.

### Key Entities

- **Shopping List**: A user's list of items and categories, stored locally; may optionally be associated with a shared household and/or designated for voice assistant control.
- **Voice-Link Status**: Server-held information about which list (if any) is currently designated for voice assistant control within a shared household; fetched over the network only for lists already associated with a household, while the user is signed in.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A user opening any shared or voice-linked list while offline sees that list's items and categories within the same time it takes to open a purely local list (no perceptible extra delay, no indefinite spinner).
- **SC-002**: 100% of the time a background voice-link check fails, the list screen remains fully interactive (items can be viewed, added, edited, checked off, deleted) rather than being blocked.
- **SC-003**: A user who taps "Retry" after a failed sync sees the outcome (success or another failure) reflected in the indicator without needing to leave and reopen the list.
- **SC-004**: Opening the per-list action menu offline never takes noticeably longer than opening it online, and non-voice-link actions remain available in both cases.

## Assumptions

- "Offline" covers both no network connectivity and any network failure the underlying request can raise (timeout, DNS failure, server error) — all are presented to the user using the same generic connection-error framing rather than distinguishing failure types.
- No new shared/reusable top navigation bar component is introduced; each screen keeps its own existing app bar, with the loading indicator and failure icon added independently where needed.
- No proactive background fetching of voice-link status is introduced for lists the user has not opened (e.g. from the lists-overview screen) — the check only runs when a specific list's screen or action menu is opened.
- No connectivity-change listener is introduced; retry is manual (via the dialog) or happens naturally the next time the affected screen is opened.
