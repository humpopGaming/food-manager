# Phase 1 Data Model: Voice-Link Offline Fix

No persisted data shapes change. This feature adds one small piece of transient, in-memory UI state per page/widget; nothing here is serialized to JSON, SQLite, or the server.

## VoiceLinkFetchState (new, local `State` field — not a domain model)

Represents the lifecycle of a single background `fetchVoiceLinkStatus()` attempt on a given screen.

| Value | Meaning | AppBar/menu-row rendering |
|---|---|---|
| `idle` | No fetch attempted (list has no `householdId`, or user not signed in) — the existing, unaffected case | Nothing shown |
| `loading` | Fetch in flight | Small spinner (FR-003) |
| `failed` | Fetch threw/timed out | Small status icon; tap opens failure dialog (FR-005–FR-007) |

Transitions:

```text
idle --(householdId present & signed in, load starts)--> loading
loading --(success)--> idle   // spinner just disappears (FR-004); status data itself (VoiceLinkStatus) is set separately
loading --(failure)--> failed
failed --(user taps Retry, or dialog dismissed any way then user taps icon again and retries)--> loading
failed --(page/sheet closed and reopened)--> idle --> loading  // fresh attempt, no memory of prior failure (FR-008)
```

Note: `failed` does not carry error detail beyond "connection error" framing (spec Assumptions — all failure causes use the same generic message); no error-type field is needed.

## Existing entities (unchanged, referenced for context)

- **ShoppingList** (`lib/models`, via `ListRepository`): unchanged. `householdId` (nullable) continues to gate whether a voice-link fetch is attempted at all.
- **VoiceLinkStatus** (`lib/services/household_repository.dart`): unchanged response shape (`designatedHouseholdId`). Only how callers handle the *failure* to obtain it changes.

## Per-widget field additions

- `ShoppingListPage` (`_ShoppingListPageState`): add `VoiceLinkFetchState _voiceLinkFetchState = VoiceLinkFetchState.idle;` alongside existing `_isDesignatedVoiceList`, `_householdId` fields.
- `ListsHomePage` (`_openActions` caller) / `ListActionsSheet`: the fetch state for the list currently being acted on is computed at `_openActions()` time and passed into `showListActionsSheet(...)` alongside the existing `isDesignatedVoiceList` parameter, so the sheet can render the trailing status icon without needing its own fetch logic.
