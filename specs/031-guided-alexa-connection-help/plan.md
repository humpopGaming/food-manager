# Implementation Plan: Guided Alexa Connection Help

**Branch**: `worktree-alexa-guided-connection-help` | **Date**: 2026-10-19 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/031-guided-alexa-connection-help/spec.md`

## Summary

Replace the generic tip list on `AlexaTroubleshootingPage` with one diagnosis card chosen from `ConnectFailureReason`, collapse the old tips under "Still stuck?" with a copy-able diagnostics code, and make the page detect a successful relink on its own: a small `LinkRecheckSession` re-runs a quiet by-account link check on app resume and on a capped timer, and on success drives the existing `succeeded` flow state so the page pops and the connect page beneath shows Connected. Client-only. No server, contract, infrastructure or Terraform change. The "LinkAccount card" spike is observation-only: the skill already sends one (`AlexaController.BuildLinkAccountResponse`, `TellWithLinkAccountCard`).

## Technical Context

**Language/Version**: Dart (SDK ^3.3.0) / Flutter, Android-first

**Primary Dependencies**: none new (`package_info_plus`, `connectivity_plus`, `flutter/services` clipboard already present)

**Storage**: none (nothing persisted; recheck state is in memory)

**Testing**: `flutter_test` unit + widget tests under `test/` mirroring `lib/`; device suite `integration_test/multi_provider_sign_in_and_identity_test.dart` (scenario 5, connect flow) updated for new wording and auto-detect

**Target Platform**: Android (emulator `FoodManager_API35` + the maintainer's Pixel 8 Pro for wording)

**Project Type**: mobile-app (client only for this feature)

**Performance Goals**: auto-detect shows Connected within 10 s of the user being back on the help page (SC-002); at most 24 automatic checks per foreground stretch

**Constraints**: slow or no connection fails quietly (CLAUDE.md); connectivity errors never reported, other swallowed errors reported; no personal data in the diagnostics code or analytics; DESIGN.md styling

**Scale/Scope**: one page reworked, one new service class, one new copy/model file, one method added to `AlexaConnectionService`

## Constitution Check

*GATE: pass before research; re-checked after design.*

| Principle | Result |
|---|---|
| I. Flutter, Android-first | Pass: Dart/Flutter only. |
| II. Repository/service separation | Pass: card copy and selection live in `lib/services/alexa_diagnosis.dart`; timing in `lib/services/link_recheck_session.dart`; the quiet check in `AlexaConnectionService`. The page only binds and forwards app-lifecycle events. |
| III. Test-first | Pass: tasks order tests before implementation (diagnosis mapping, recheck session with fake timer, service quiet check, page widget tests). |
| IV. Local-first / opt-in sync | Pass: no list data involved; the by-account link check is the call "Check connection" already makes. |
| V. YAGNI | Pass: no dependency, no new endpoint, no deep link; the spike adds no code. One small session class is justified by testable timing/cap logic that would otherwise sit in a widget. |

Post-design re-check: unchanged, still pass. No Complexity Tracking entries.

## Project Structure

### Documentation (this feature)

```text
specs/031-guided-alexa-connection-help/
├── plan.md
├── research.md          # decisions + spike protocol/findings
├── data-model.md        # AlexaDiagnosis, DiagnosticsCode, recheck session states
├── quickstart.md        # how to verify on emulator / phone
├── contracts/
│   └── help-page-ui.md  # per-reason card copy, actions, code format, a11y
├── checklists/requirements.md
└── tasks.md             # /speckit.tasks
```

### Source Code (repository root)

```text
src/FoodManager.Flutter/
├── lib/
│   ├── services/
│   │   ├── alexa_diagnosis.dart          # NEW: reason + methods + offline -> card model; DiagnosticsCode
│   │   ├── link_recheck_session.dart     # NEW: timer + cap + resume, calls the quiet check
│   │   └── alexa_connection_service.dart # EDIT: recheckQuietly(); extract the linked-success path from confirmLink
│   └── pages/
│       └── alexa_troubleshooting_page.dart # EDIT: render card, collapsed "Still stuck?", lifecycle observer
├── test/
│   ├── services/{alexa_diagnosis,link_recheck_session,alexa_connection_service}_test.dart
│   └── pages/alexa_troubleshooting_page_test.dart   # EDIT: new expectations
└── integration_test/multi_provider_sign_in_and_identity_test.dart # EDIT: scenario 5
docs/ALEXA-TROUBLESHOOTING.md   # EDIT: §4 fixes table, note on the help page
RELEASE-CHECKLIST.md            # EDIT: re-verify Alexa-app step wording on release day
```

**Structure Decision**: Client-only change in the existing Flutter app; follows the page-binds / service-owns-logic split. `connectivityService.isOffline` and the analytics service are passed to the page through the same constructor path the connect flow page already uses (`alexa_connect_flow.dart`).

## Design notes

1. **Card choice** (`AlexaDiagnosis.forReason`): a pure function of `ConnectFailureReason?`, the user's sign-in provider names, and offline state. Offline overrides the card with the no-connection card whenever `isOffline` is true. `signInFailed` gets a sixth, small "Sign in again" card (spec says "at least five"). A null reason (opened from Settings) gives the general "How connecting works" card.
2. **Quiet check** (`AlexaConnectionService.recheckQuietly()`): reads the session token (or an existing Google id token, never prompting sign-in); skips if a check is already in flight or the flow is `confirming`; calls the same link-status request as `confirmLink` with the same originating list; on linked, runs the shared success path (token store, designation, `refresh`, `succeeded`, existing analytics); on not-linked, 401, server error or connectivity error it changes nothing the user can see. Connectivity errors are ignored; other exceptions go to `onError` (the reporter dedupes).
3. **Recheck session** (`LinkRecheckSession`): `start()` checks every 5 s (injectable timer factory), up to 24 checks (about 2 min) per foreground stretch; `resume()` resets the count and checks immediately; `stop()` cancels. It does not tick while offline. Page `initState` starts it only when a service is present and the flow is `failed`; `dispose` stops it; `didChangeAppLifecycleState(resumed)` calls `resume()`.
4. **Success**: the page already pops on `ConnectFlowState.succeeded`, revealing `AlexaConnectFlowPage`'s Connected screen; the page announces "Connected" to assistive technology just before popping.
5. **Diagnostics code**: `FM-<reason code>-<version>-<build>-<UTC yyMMddHHmm>`, built from `PackageInfo` (already used by `feedback_service.dart` and `error_reporting_service.dart`). No identifiers.
6. **Copy**: all Alexa-app step text lives in `AlexaDiagnosis` so one file is re-verified against the real app at release time. Existing `_relinkSteps` wording ("Disable Skill, then Enable to Use") is kept.
7. **Spike**: no code. Protocol and findings go in `research.md`; a decision on shipping any change is made after.

## Risks

- Alexa app menu names change; mitigated by one copy file and the release-checklist item.
- Polling an endpoint that, for a linked account, mints a session token: the token store revokes the previous token for the same device, so repeated success cannot accumulate tokens, and the loop stops on first success.
- A quiet check running at the same time as a user-tapped "Try again": guarded by the in-flight flag.
