# Phase 0 Research: Voice-Link Offline Fix

No `NEEDS CLARIFICATION` markers remained in the Technical Context — this is a scoped bug fix against an already-explored codebase, and the spec's own Clarifications session resolved the two open UX questions (dialog dismissal, action-menu icon placement). This file records the implementation-approach decisions made from the existing codebase rather than open unknowns.

## Decision: Background-fetch state model

**Decision**: Model the voice-link status fetch per page as a small local enum on the page's `State`, e.g. `_VoiceLinkFetchState { idle, loading, failed }`, alongside the existing `VoiceLinkStatus?`/`bool _isDesignatedVoiceList` fields already present in `ShoppingListPage` and `ListActionsSheet`'s caller.

**Rationale**: Matches the existing code style in these files — plain `bool`/enum fields mutated via `setState`, no state-management package (Constitution Principle V). Three states (not just success/failure booleans) are needed because the AppBar/menu-row rendering has three distinct visuals (spinner / nothing / failure icon) per FR-003–FR-005.

**Alternatives considered**:
- A generic `AsyncValue`-style wrapper (Riverpod-style) — rejected, would pull in patterns from a state-management package the constitution says not to add without concrete need.
- Reusing `VoiceLinkStatus?` nullability alone to signal loading/failure — rejected, can't distinguish "not yet started/succeeded with null-ish data" from "failed"; an explicit enum is clearer and matches the failure-icon requirement directly.

## Decision: Guard pattern for the network call

**Decision**: Wrap each `fetchVoiceLinkStatus` call site in try/catch, updating the fetch-state enum in both branches, mirroring the pattern already used correctly in `SettingsPage._loadAlexaStatus()` (`settings_page.dart:92-103`).

**Rationale**: `SettingsPage` is existing, working, reviewed code solving the identical problem (network call that must not block sign-in-driven UI). Reusing its shape keeps the fix consistent across the codebase rather than inventing a second pattern.

**Alternatives considered**:
- A shared helper/mixin extracting the try/catch + state transitions once for reuse across three widgets — rejected for this change: three call sites with slightly different post-fetch effects (`ShoppingListPage` sets `_isDesignatedVoiceList` against `householdId`; `ListsHomePage._openActions` sets it against `list.householdId` before opening a sheet) don't yet show enough duplication to justify an abstraction (YAGNI, Constitution Principle V). Revisit if a fourth call site appears.

## Decision: Failure dialog widget

**Decision**: Use `showDialog<void>` with a Material `AlertDialog` styled like the existing delete-confirmation dialog in `list_actions_sheet.dart:58-68` (`AppColors.surfaceCard` background, `AppColors.textPrimary`/`AppColors.textMuted` text), with "OK" and "Retry" `TextButton`s.

**Rationale**: Established, already-styled pattern in the same file family; `showDialog`'s default barrier-dismissible behavior and the `AlertDialog`'s built-in back-button handling both naturally produce "dismiss any other way = same as OK" (Clarification 1) without extra code — canceling the dialog via `Navigator.pop()` with no explicit result is treated identically to the OK path.

**Alternatives considered**:
- A custom bottom sheet instead of a dialog — rejected, spec explicitly calls this a "pop-up"/dialog interaction, and `AlertDialog` is the established pattern for this kind of confirmation in the codebase.

## Decision: Status icon widget

**Decision**: A small `IconButton` (or bare `GestureDetector`-wrapped `Icon`, sized to match existing AppBar action icons) using a muted/neutral color (`AppColors.textMuted` or similar) rather than an error-red color, so it reads as "info available" rather than alarming.

**Rationale**: Spec explicitly calls for "small, subtle icon... not styled as an obvious button" (FR-005, Clarification-adjacent design decisions from the earlier interactive session) — a muted, small icon achieves this while remaining tappable and accessible.

**Alternatives considered**: A red/error-colored icon — rejected per the explicit "not obviously a button"/non-alarming framing already agreed with the user; the underlying failure is non-critical (voice-link status only) and shouldn't visually imply something is broken.

## Decision: Action-menu integration point

**Decision**: In `list_actions_sheet.dart`, the voice-link menu row (`designateVoiceList`/`unlinkVoiceList` builder) gains a trailing status-icon slot; when in the `failed` state, tapping the row opens the failure dialog instead of invoking `designateVoiceList`/`unlinkVoiceList`. `ListsHomePage._openActions()` passes the fetch state down instead of a resolved `bool isDesignatedVoiceList` alone.

**Rationale**: Directly implements Clarification 2 (inline trailing icon on the existing row, not a separate banner).
