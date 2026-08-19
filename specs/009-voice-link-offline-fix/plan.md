# Implementation Plan: Voice-Link Offline Fix

**Branch**: `009-voice-link-offline-fix` | **Date**: 2026-08-18 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/009-voice-link-offline-fix/spec.md`

## Summary

Shared and voice-linked shopping lists hang on an infinite loading spinner when opened offline, because `HouseholdRepository.fetchVoiceLinkStatus()` is awaited unguarded inside `ShoppingListPage._load()` and `ListsHomePage._openActions()` — a network failure there skips the `setState` that clears the loading flag. The fix makes the voice-link status check a non-blocking background operation at both call sites: local list data (already loaded from on-device JSON) renders immediately regardless of network state, a small spinner in the relevant app bar/menu row reflects the in-flight background check, and a tap-to-reveal failure icon with a friendly retry dialog replaces it if the check fails. `SettingsPage._loadAlexaStatus()` already implements this pattern correctly (try/catch + snackbar) and is left unchanged, serving as the existing precedent the other two sites are brought in line with.

## Technical Context

**Language/Version**: Dart (Flutter SDK ^3.3.0)

**Primary Dependencies**: Flutter Material widgets only (`AppBar`, `PopupMenuButton`, `AlertDialog`, `CircularProgressIndicator`) — no new pub packages

**Storage**: N/A — no data model or persistence changes; reuses existing `HouseholdRepository.fetchVoiceLinkStatus()` and local JSON-backed repositories unchanged

**Testing**: `flutter_test` widget tests in `src/FoodManager.Flutter/test`, mirroring `lib/pages/`

**Target Platform**: Android (existing app scope, no platform-specific work)

**Project Type**: Mobile app (Flutter) — single-project structure, no backend change

**Performance Goals**: Local list render must not be delayed by network latency under any condition (offline, timeout, slow response)

**Constraints**: Offline-capable by construction (local render never depends on network); no new dependencies; no new shared/reusable widget introduced (each page keeps its own inline `AppBar`/menu, per spec Assumptions)

**Scale/Scope**: Three call sites reviewed, two changed — `lib/pages/shopping_list_page.dart` (`_load`, plus its own AppBar `PopupMenuButton` designate/unlink actions), `lib/pages/lists_home_page.dart` (`_openActions`, rendered via `lib/pages/list_actions_sheet.dart`). `lib/pages/settings_page.dart` (`_loadAlexaStatus`) confirmed already correct, no change.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Flutter, Android-First**: Pass. Entire fix is Dart/Flutter, no other client or platform touched.
- **II. Repository/Service Separation**: Pass. `HouseholdRepository.fetchVoiceLinkStatus()` is unchanged as the domain/service call; only the *pages* that consume it change how they await and render its result (loading/success/failure state), which is UI/widget state — exactly what pages are responsible for. No new service, no state-management package, no DI framework introduced.
- **III. Test-First (NON-NEGOTIABLE)**: Gate applies. Widget tests for the new background-load/failure-icon/retry behavior in `ShoppingListPage` and `ListsHomePage`/`ListActionsSheet` must be written and failing before implementation, per Phase 2 tasks.
- **IV. Local-First by Default, Opt-In Server Sync**: Pass — this feature directly restores the principle. It does not change which lists are network-dependent (only householdId-linked lists ever call `fetchVoiceLinkStatus`); it fixes a regression where that opt-in network call was wrongly allowed to block local-first rendering.
- **V. Simplicity and YAGNI**: Pass. No new dependencies. A shared/reusable AppBar component was explicitly considered and rejected (spec Assumptions) in favor of per-page widgets, matching the current per-page inline `AppBar` pattern until a second concrete need arises.

No violations. Complexity Tracking not required.

## Project Structure

### Documentation (this feature)

```text
specs/009-voice-link-offline-fix/
├── plan.md              # This file
├── research.md          # Phase 0 output
├── data-model.md         # Phase 1 output
├── quickstart.md        # Phase 1 output
└── checklists/
    └── requirements.md
```

No `contracts/` directory: this feature has no external interface (no new/changed API endpoint, CLI, or public contract) — it changes only client-side widget behavior around an existing, unchanged repository method.

### Source Code (repository root)

```text
src/FoodManager.Flutter/
├── lib/
│   ├── pages/
│   │   ├── shopping_list_page.dart      # _load(): background voice-link fetch + AppBar status icon
│   │   │                                 # _designateVoiceList/_unlinkVoiceList: same guarded-fetch pattern
│   │   ├── lists_home_page.dart         # _openActions(): background voice-link fetch, best-effort sheet open
│   │   ├── list_actions_sheet.dart      # inline trailing status icon + failure dialog on voice-link menu row
│   │   └── settings_page.dart           # unchanged — existing correct pattern (reference only)
│   └── services/
│       └── household_repository.dart    # fetchVoiceLinkStatus() unchanged — consumed differently, not modified
└── test/
    └── pages/
        ├── shopping_list_page_test.dart      # new/extended widget tests
        └── lists_home_page_test.dart          # new/extended widget tests (or list_actions_sheet_test.dart)
```

**Structure Decision**: Single Flutter project, no new files. Changes are confined to existing page widgets in `lib/pages/` plus their mirrored test files in `test/pages/`, consistent with the "pages own UI state, services own domain logic" separation — no new service or shared widget is introduced.

## Complexity Tracking

*No Constitution Check violations — this section is not applicable.*
