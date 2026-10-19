# Research: Guided Alexa Connection Help

## Decisions

### 1. Diagnosis comes from the existing `ConnectFailureReason`
- **Decision**: map `notLinked`, `relinkInAlexa`, `network`, `server`, `signInFailed` to cards; no new server field.
- **Rationale**: the app already distinguishes these (`confirmLink`, `LinkStatusResult.alexaPreviouslyLinked`). "Different sign-in" cannot be separated from "never linked" by the server because accounts are never matched by email (spec 030), so it is a secondary action on the not-linked card.
- **Alternatives**: a server hint listing other accounts with the same email: rejected (breaks the no-email-matching rule, privacy).

### 2. Automatic detection by re-polling the existing by-account check
- **Decision**: reuse `linkStatusByAccount`; 5 s interval, 24 checks (~2 min), resumed on app foreground; paused while offline.
- **Rationale**: no new endpoint; Amazon gives us no push, so polling is the only signal (docs/ALEXA-TROUBLESHOOTING.md §5). The cap limits cost and battery; resume covers the common case of returning from the Alexa app.
- **Alternatives**: push/WebSocket: infrastructure does not exist and is ruled out in CLAUDE.md. Unlimited polling: wasteful.

### 3. Quiet check does not move the visible flow state until success
- **Decision**: `recheckQuietly()` leaves `flow` untouched on every non-success outcome.
- **Rationale**: avoids flicker, spinners and repeated analytics events while the user is in the middle of the steps (FR-013).
- **Alternatives**: call `confirmLink()` on a timer: rejected, it resets the journey, shows a spinner and fires `connectStarted` each time.

### 4. Card copy lives in one service-level file
- **Decision**: `lib/services/alexa_diagnosis.dart` holds headline, steps, action labels per reason.
- **Rationale**: Alexa-app wording is the part that goes stale; one file to re-verify on a device, and unit-testable without widgets.

### 5. Diagnostics code content
- **Decision**: `FM-<NL|RL|NW|SV|SI|GN>-<version>-<build>-<yyMMddHHmm UTC>`.
- **Rationale**: lets support tell reason and build at a glance with zero personal data; matches the repo's no-PII rule for reports.

### 6. Spike: the link-account prompt already exists
- **Finding**: `AlexaController.Post` answers an unlinked intent with `ResponseBuilder.TellWithLinkAccountCard(...)` (line ~62). The spike is therefore "what does that card do for a user whose Alexa still shows the skill as Linked", not a code change.
- **Protocol** (dev skill, Pixel 8 Pro, per docs/ALEXA-TROUBLESHOOTING.md §2.1–2.2):
  1. Link dev skill to an account; in the app tap Disconnect Alexa (revokes our token rows only).
  2. In the Alexa app, Ask Alexa: "ask food manager dev to add bananas".
  3. Record: spoken reply; whether a card or notification appears in the Alexa app; its label; what tapping it does (sign-in page? error?); whether a repeat request then works; Alexa app version and date.
- **Findings** (2026-10-19, Pixel 8 Pro, Alexa app 2.2.720364.0, dev skill, our link revoked with Disconnect Alexa while Alexa still showed the skill as enabled): typing "ask food manager dev to add bananas" in the Ask Alexa bar made the Alexa app open a full-screen **"Food Manager (dev) – Account Setup: To get the most out of this skill, please link your account."** page by itself. That page has only a Close button: no "Link account" button, no sign-in link, nothing tappable, and nothing appeared after waiting 10 s. So the link-account card the skill already sends does show up, but it offers no way to relink. Not tried: whether the skill's own Settings then offers "Link Account" (docs/ALEXA-TROUBLESHOOTING.md §1 says it does after a refusal).
- **Decision**: do not ship anything. The prompt cannot replace the Disable Skill, then Enable to Use steps, so the help cards keep them. If Amazon later adds a button to that page, revisit.
- **Decision rule**: if the card completes the link, a follow-up spec shortens the `relinkInAlexa` steps; if not, nothing ships and the finding is recorded in docs/ALEXA-TROUBLESHOOTING.md.

## Open items
None blocking planning. Interval and cap are starting values; tune after a device run.
