# Feature Specification: Alexa Connect Experience

**Feature Branch**: `012-alexa-connect-experience`

**Created**: 2026-08-31

**Status**: Draft

**Input**: User description: "Rework how a user connects a shopping list to Amazon Alexa, replacing spec 007's disconnected sign-in-then-link UX. One Google-identified account with two independently-displayed capabilities — signed in and Alexa connected — that are never two separate accounts; completing an Alexa link always signs the user in (identity as a byproduct via a server nonce exchanged at a new link-status endpoint that also works as a cold resume poll, minting an app session token). Primary linking uses Amazon App-to-App Account Linking launched from a list's drawer or Settings, auto-designating the originating list; a hidden fallback (skill-store deep link) runs a wizard that signs in first then polls by identity, ending in a troubleshooting screen. Identity mismatch shows a reconciliation card, never a silent failure; already-signed-in users connect with no second sign-in. All views read one source of truth. Disconnect Alexa keeps the user signed in; bare sign-out is blocked while connected. Firebase Analytics (GA4) app-wide, no PII, on-by-default with disclosure + toggle, with a connect-journey funnel. No migration. Out of scope: syncing correction/settings data. Supersedes 007's Stories 1–2; constitution bumps to v2.1.0."

## Context

Spec 007 (`007-alexa-account-linking`) shipped a working Alexa integration but with a fragmented connect experience: the user signs in with Google inside Settings, separately designates a voice list from a list's actions sheet, and separately opens the Alexa app to enable the skill and sign in with Google *again*. Nothing ties these steps together, nothing guides the user, and the two Google sign-ins (in-app and on Amazon's screen) make it feel like two accounts. Google sign-in was originally added partly to build an email list, but as a mandatory-feeling step it hurts the experience.

This feature replaces the **connect flow** — spec 007 User Stories 1 and 2, and the flow aspects of FR-001, FR-004, FR-015, FR-016. Spec 007's **voice-command behaviour** (User Stories 3, 4, 5; FR-006 through FR-013) is unchanged and out of scope here. This feature also introduces app-wide usage analytics, which the constitution is being amended (v2.0.0 → v2.1.0) to permit.

## Clarifications

### Session 2026-08-31 (design grilling, pre-spec)

- Q: Keep a standalone in-app Google sign-in as a required step? → A: No. Sign-in leaves the critical path. It stays *buildable* for a future cross-device preference/correction sync feature, but is not a step a user must take to connect Alexa. A future nudge may encourage never-connected users to sign in (email-list goal), but that nudge is not built here.
- Q: What identity does the user authenticate with during Alexa linking? → A: Google (the server's linking flow federates to Google, as today). Rejected: Login with Amazon — using a second provider is what creates the two-account confusion.
- Q: Primary linking mechanism? → A: Amazon App-to-App Account Linking. Fallback: skill-store deep link, kept hidden and reached only after an App-to-App failure.
- Q: How does the app learn the user's identity and linked state without an in-app sign-in? → A: As a byproduct of linking. The app generates a correlation nonce, passes it through the flow; the server associates the resulting account + link with the nonce and mints an app session token; the app retrieves it from a link-status endpoint that works both from the return redirect and a cold foreground-resume poll.
- Q: What if the returned identity differs from the identity the app is already signed in as? → A: Show a reconciliation card; never fail silently.
- Q: Disconnect vs sign-out semantics? → A: Disconnect Alexa keeps the user signed in and keeps preferences. Bare sign-out is blocked while Alexa is connected; a combined "Disconnect Alexa & sign out" is offered instead.
- Q: Analytics tool and consent model? → A: Firebase Analytics (GA4), no PII in events, collection on by default with a first-run disclosure and a Settings toggle to turn it off.
- Q: Migration for existing spec-007 users? → A: None. No active users.

### Session 2026-08-31 (/speckit.clarify)

Resolved from the completed design grilling plus reasonable defaults (run autonomously per the maintainer's instruction not to pause):

- Q: App session credential lifetime and storage? → A: A long-lived opaque bearer credential kept in the device's platform secure storage (not the app's JSON store); no fixed short expiry; refreshed opportunistically; invalidated on sign-out, on "Disconnect Alexa & sign out", and whenever the server reports the account/link no longer valid.
- Q: How long is an unconsumed connect-correlation value valid? → A: 15 minutes from the start of the attempt (consistent with spec 007's existing in-flight linking-session window).
- Q: How long does the app keep re-checking a connect attempt that never returned? → A: On every app foreground for up to 1 hour after the attempt, then it is treated as abandoned; each check resolves within 30 seconds of the app becoming active (SC-003).
- Q: What identifies a device/user in analytics? → A: Only the analytics provider's automatic pseudonymous app-instance identifier; the app sets no custom user identifier and never sets one derived from the account or email.
- Q: Is concurrent multi-device identity reconciliation in scope? → A: No — inherited out-of-scope from spec 007. This feature covers connecting on a single device; the same account used on a second device with its own local lists is not reconciled here.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Connect a list to Alexa from that list (Priority: P1)

A user viewing one of their shopping lists opens its menu, chooses "Connect to Alexa", is taken through Amazon's official enable-and-link flow, and comes back to find that list is now the one Alexa reads from and writes to — and that they are signed in, without having done a separate sign-in step.

**Why this priority**: This is the core journey the feature exists to fix. It is the shortest path from intent ("I want Alexa to use this list") to outcome, and every other story is a variation or safety net around it.

**Independent Test**: From a list's menu on a device with the Alexa app installed and a test Amazon account, tap "Connect to Alexa", complete the Amazon flow, and confirm on return that (a) the list shows as the Alexa voice list, (b) the app shows the user as connected with their email, and (c) no separate in-app sign-in screen was shown.

**Acceptance Scenarios**:

1. **Given** an anonymous user (never signed in, never connected) viewing list X, **When** they choose "Connect to Alexa" and complete Amazon's flow, **Then** the app returns showing "connected as <email>", list X is designated the voice list, and the user is signed in.
2. **Given** a user already signed in with Google but not connected to Alexa, viewing list X, **When** they choose "Connect to Alexa", **Then** the Amazon flow does not ask them to pick or re-enter an account, and on completion list X becomes the voice list.
3. **Given** a user who completes Amazon's flow but the return to the app is interrupted (Alexa app closed before redirect), **When** they reopen Food Manager, **Then** the app detects the completed link within a short period and shows the connected state without the user restarting the flow.
4. **Given** a user who starts "Connect to Alexa" and cancels on Amazon's screen, **When** they return to the app, **Then** the app shows a clear "didn't finish" state with options to try again or get help, and nothing is connected or designated.
5. **Given** a user connecting from list X they do **not** own, **When** they choose "Connect to Alexa", **Then** the flow still links their account but does not designate list X (only a list's owner may designate it), and the app explains the list was not set as the voice list.

### User Story 2 - Connect and manage Alexa from Settings (Priority: P2)

A user goes to Settings to connect Alexa, or — once connected — to see which list Alexa is using, change it, or disconnect.

**Why this priority**: Settings is the expected home for an integration's status and controls. It depends on the same connect flow as Story 1 but serves discovery and ongoing management rather than the first-run journey.

**Independent Test**: Open Settings → Alexa with no connection and connect successfully; reopen and confirm the connected email, the designated voice list with a way to change it, and a disconnect control; also confirm a separate account section shows sign-in state.

**Acceptance Scenarios**:

1. **Given** a not-connected user in Settings → Alexa, **When** they tap "Connect Alexa", **Then** the same connect flow as Story 1 runs; since no list initiated it, on success the app prompts them to choose a voice list.
2. **Given** a connected user in Settings → Alexa, **When** they view the section, **Then** it shows "Connected · <email>", the designated voice list name with a "Change" control, and a "Disconnect Alexa" control.
3. **Given** a connected user, **When** they tap "Change" and pick a different list they own, **Then** the voice list is re-pointed with no re-linking, and Settings reflects the new list.
4. **Given** a connected user, **When** they tap "Disconnect Alexa" and confirm, **Then** the link is invalidated, the voice-list designation is cleared, and the user remains signed in with preferences intact.
5. **Given** a connected user, **When** they attempt "Sign out", **Then** the app blocks a bare sign-out and offers "Disconnect Alexa & sign out" as the combined action.

### User Story 3 - See connection status accurately from any list (Priority: P2)

A user opening the menu of any list sees a truthful, consistent picture of the Alexa connection: whether it is connected, which list Alexa is using, and — when viewing a list that is *not* the voice list — that fact plus a one-tap way to switch Alexa to the current list.

**Why this priority**: Preventing the "the app looks broken / shows different things on different screens" failure mode is essential to trust, and it is the concrete payoff of having a single source of truth.

**Independent Test**: With list A designated as the voice list, open list B's menu and confirm it says Alexa is using "A" with a "Use this list instead" action; tapping it re-points to B with no re-link and updates every view.

**Acceptance Scenarios**:

1. **Given** the user is connected and list A is the voice list, **When** they open list A's menu, **Then** it shows "Alexa connected · <email> — using this list" and an option to stop using this list for Alexa (which does not disconnect).
2. **Given** the user is connected and list A is the voice list, **When** they open list B's menu, **Then** it shows "Alexa is using \"A\"" and a "Use this list instead" action that re-points the designation to B without re-linking.
3. **Given** the user is connected but no voice list is designated, **When** they open any list's menu, **Then** it shows "Alexa connected · no list chosen yet" and an action to use that list.
4. **Given** the user is not connected, **When** they open any list's menu, **Then** it shows a "Connect to Alexa" entry point.
5. **Given** the connection state changed on another screen moments earlier, **When** the user opens a list menu, **Then** the state shown matches — no stale cached value.

### User Story 4 - Recover when App-to-App linking is unavailable (Priority: P3)

A user whose device cannot complete the primary flow (Alexa app not installed, too old, or the direct hand-off fails) is guided through an alternative route to the same outcome, and then to troubleshooting if that also fails.

**Why this priority**: The primary path will not work for every user; a graceful, guided fallback is what keeps those users from concluding the feature is broken. It is lower priority only because it serves the minority case.

**Independent Test**: On a device without the Alexa app, tap "Connect to Alexa" and confirm the app detects the primary path is unavailable, walks the user through signing in and enabling the skill manually, then confirms the connection by checking with the server; force a still-failed state and confirm a troubleshooting screen appears.

**Acceptance Scenarios**:

1. **Given** a device where the primary linking hand-off cannot start, **When** the user taps "Connect to Alexa", **Then** the app does not dead-end; it starts the fallback wizard explaining the steps.
2. **Given** the fallback wizard, **When** it begins, **Then** it first has the user sign in with Google in-app so the connection can be correlated, then directs them to enable the skill.
3. **Given** the user has enabled the skill via the fallback route, **When** they return and indicate they are done, **Then** the app checks with the server and, once the link is present, shows the connected state and designates the originating list (if owned).
4. **Given** the fallback still shows no connection after the user says they finished, **When** the app re-checks, **Then** it presents a troubleshooting screen (correct skill name, same Amazon account as the user's Echo, region, contact support).
5. **Given** a user on the normal (non-fallback) flow, **When** everything works, **Then** the fallback route and its manual steps are never shown.

### User Story 5 - Reconcile a mismatched identity (Priority: P3)

A user who is signed in as one Google account but completes Alexa linking as a different Google account is shown a clear choice rather than a broken or silently wrong state.

**Why this priority**: A rare but high-confusion case; handling it explicitly is what upholds the "one account, never silently wrong" promise, but it does not block the common path.

**Independent Test**: Sign in as account A in the app, then complete Alexa linking deliberately as account B; confirm a reconciliation card appears offering to switch the device to B or to re-link as A, and that neither option leaves the app in an inconsistent state.

**Acceptance Scenarios**:

1. **Given** the app is signed in as account A, **When** linking completes as account B, **Then** a reconciliation card names both accounts and offers "use B on this device" and "re-link Alexa as A".
2. **Given** the reconciliation card, **When** the user chooses "use B on this device", **Then** the app's signed-in identity becomes B and the Alexa connection (B) is consistent with it.
3. **Given** the reconciliation card, **When** the user chooses "re-link as A", **Then** the connect flow restarts targeting account A and the prior B link is not retained for this device.
4. **Given** linking completes as the *same* account the app is already signed in as, **When** the app returns, **Then** no reconciliation card is shown.

### User Story 6 - Understand and control usage analytics (Priority: P3)

On first run the user is told the app collects anonymous usage data to improve it, and can turn that off at any time in Settings.

**Why this priority**: Required for transparency and for the analytics to be defensible, and it must ship with the analytics themselves — but it is not the connect journey and carries no functional dependency for connecting Alexa.

**Independent Test**: Fresh install shows a one-line first-run disclosure with a single acknowledgement; Settings has a "Share anonymous usage data" toggle defaulting on; turning it off stops collection; no event ever contains an email address or other personal identifier.

**Acceptance Scenarios**:

1. **Given** a fresh install, **When** the app first opens, **Then** a brief disclosure states anonymous usage data is collected to improve the app and points to the Settings toggle, dismissed with one acknowledgement (not a blocking accept/reject choice).
2. **Given** any app state, **When** the user opens Settings → Privacy, **Then** a "Share anonymous usage data" toggle is present and on by default.
3. **Given** the toggle is on, **When** the user turns it off, **Then** no further usage events are sent.
4. **Given** analytics are being collected, **When** any event is recorded, **Then** it contains no email address, name, or other personal identifier.
5. **Given** the connect journey, **When** a user moves through its steps (start, hand-off, return, confirmation, list designation, completion, or any drop-off/failure/fallback/reconciliation), **Then** each step is recorded as a distinct anonymous event enabling a funnel analysis.

### Edge Cases

- The designated voice list is deleted while still connected → any list menu and Settings show "no list chosen yet"; voice commands behave per spec 007's existing "no voice list" response. No error.
- The user connects from a list, then the return is interrupted *and* they never reopen the app for days → the pending correlation nonce expires; on next open the app shows not-connected and the user can retry cleanly (server has no partial link).
- The user taps "Connect to Alexa" twice quickly / has two in-flight attempts → only one connected state results; the later completion supersedes, no duplicate account.
- The user is offline when opening a list menu → the connection state cannot be refreshed; the menu shows the last-known state with an unobtrusive "couldn't refresh" affordance and still lets the user open non-Alexa actions (rename, share, delete).
- The user completes Amazon's flow but the skill is not yet certified/live and their Amazon account is not the developer account → Amazon's own flow fails; the app treats it as a failed attempt and routes to troubleshooting. (Certifying the skill is a release prerequisite handled outside this feature.)
- The user already linked an Alexa account directly from the Alexa app (never used the in-app button) → on next server check the app discovers the link and shows connected with "no list chosen yet".
- The user turns analytics off mid-connect-journey → in-progress journey events stop; the connect flow itself is unaffected.
- The user disconnects Alexa from a list menu vs. from Settings → identical effect; both re-read the single source of truth afterwards.

## Requirements *(mandatory)*

### Functional Requirements

#### Identity & account model

- **FR-001**: The system MUST treat "signed in" and "Alexa connected" as two capabilities of a single user account, never as two separate accounts. The account is identified by a Google identity.
- **FR-002**: Completing an Alexa connection MUST result in the user being signed in, without presenting a separate in-app sign-in step on the primary path.
- **FR-003**: The system MUST NOT require the user to perform a standalone in-app sign-in in order to connect Alexa.
- **FR-004**: The system MUST retain the ability for a user to sign in independently (for future preference sync), but MUST NOT surface it as a required step in the connect journey.
- **FR-005**: Where the app holds the user's identity, it MUST display the associated email address to the user, with a way to disconnect/sign out.

#### Connect flow — primary

- **FR-006**: The system MUST provide a "Connect to Alexa" entry point from (a) an individual shopping list's menu and (b) Settings.
- **FR-007**: The primary connect flow MUST use Amazon's official app-to-app account-linking mechanism to enable the skill and link the account in one guided hand-off.
- **FR-008**: When the connect flow is initiated from a specific list the user owns, on success the system MUST designate that list as the voice list without a further prompt.
- **FR-009**: When the connect flow is initiated without a specific list (from Settings), on success the system MUST prompt the user to choose a voice list.
- **FR-010**: When the connect flow is initiated from a list the user does not own, the system MUST complete the link but MUST NOT designate that list, and MUST tell the user the list was not set.
- **FR-011**: The system MUST correlate a connect attempt to its outcome using a one-time value it generates at the start of the flow, so that the completing user's identity and link can be attributed to that attempt.
- **FR-012**: On successful completion the system MUST obtain and store a session credential that lets the app act as the now-signed-in user. The credential MUST be held in the device's platform secure storage, MUST NOT have a fixed short expiry (the user is not re-authenticated each launch), and MUST be invalidated on sign-out, on "Disconnect Alexa & sign out", and whenever the server reports it no longer valid.
- **FR-013**: The system MUST recognise a completed connection even when the flow does not return to the app directly — by re-checking outcome each time the app becomes active for up to 1 hour after the attempt, with each check resolving within 30 seconds of the app becoming active; after 1 hour with no confirmation the attempt is treated as abandoned.
- **FR-014**: If a connect attempt is cancelled or fails, the system MUST show a clear "didn't finish" state with retry and help options, and MUST NOT leave any partial connection or list designation.
- **FR-015**: When the user is already signed in and initiates a connect, the system MUST carry the known identity into Amazon's flow so the user is not asked to choose or re-enter an account.
- **FR-016**: A one-time correlation value that is not consumed within 15 minutes of the attempt starting MUST expire, and MUST NOT produce a connection later.

#### Connect flow — fallback & troubleshooting

- **FR-017**: If the primary app-to-app hand-off cannot start or fails, the system MUST offer a guided fallback route to the same outcome; it MUST NOT dead-end.
- **FR-018**: The fallback route MUST be hidden from users on the normal path — reachable only after a failed primary attempt or an explicit "still not working" action.
- **FR-019**: The fallback route MUST have the user sign in with Google in-app first, then guide them to enable the skill through the public skill listing.
- **FR-020**: After the fallback steps, the system MUST confirm the connection by checking server-side state for the signed-in identity, then apply the same list-designation rules as the primary flow.
- **FR-021**: If the fallback still yields no connection after the user indicates completion, the system MUST present a troubleshooting screen covering at least: exact skill name, using the same Amazon account as their Echo, supported region, and how to contact support.
- **FR-022**: The troubleshooting content MUST also be reachable from Settings when connected or not (e.g. an FAQ/help entry), not only mid-flow.

#### Status display & single source of truth

- **FR-023**: All views that show Alexa connection state (every list menu, Settings) MUST derive it from one authoritative source and MUST NOT display a cached value that can contradict another view.
- **FR-024**: A list's menu MUST render the correct state among: not connected; connected and this list is the voice list; connected and another named list is the voice list (with a one-tap "use this list instead"); connected with no voice list chosen.
- **FR-025**: "Use this list instead" MUST re-point the voice-list designation without requiring re-linking.
- **FR-026**: Only a list's owner MUST be able to designate it as the voice list; designating a list MUST promote it to server-authoritative if it is not already (consistent with spec 007).
- **FR-027**: Settings MUST show, when connected: the connected email, the designated voice list with a change control, and a disconnect control; and separately, the sign-in state with a sign-out control.
- **FR-028**: When connection state cannot be refreshed (offline), views MUST show the last-known state with a non-blocking indication that it could not be refreshed, and MUST keep non-Alexa list actions available.

#### Disconnect & sign-out

- **FR-029**: "Disconnect Alexa" MUST invalidate the link and clear the voice-list designation, while keeping the user signed in with preferences intact, and MUST ask for confirmation.
- **FR-030**: The system MUST block a bare sign-out while Alexa is connected and MUST offer a combined "Disconnect Alexa & sign out" action instead.
- **FR-031**: After sign-out, server-side account and any stored preferences MUST be retained so re-signing-in restores them.
- **FR-032**: Disconnecting or re-designating from a list menu and from Settings MUST have identical effects and MUST leave every view consistent.

#### Identity reconciliation

- **FR-033**: If a completed connection's identity differs from the identity the app is currently signed in as, the system MUST show a reconciliation card naming both and offering: adopt the new identity on this device, or restart the connect targeting the current identity.
- **FR-034**: The system MUST NOT silently switch identity or silently keep a mismatched connection.
- **FR-035**: When the completed identity matches the current one, no reconciliation MUST be shown.

#### Analytics

- **FR-036**: The system MUST record anonymous product-usage events, app-wide, including automatic screen-view events.
- **FR-037**: No analytics event MUST contain an email address, name, or other personal identifier. The app MUST rely solely on the analytics provider's automatic pseudonymous app-instance identifier and MUST NOT set a custom user identifier (and never one derived from the account or email).
- **FR-038**: Analytics collection MUST be on by default, with a first-run disclosure (single acknowledgement, not a blocking accept/reject) that points to the off switch.
- **FR-039**: Settings MUST provide a "Share anonymous usage data" toggle, on by default; turning it off MUST stop all further event collection.
- **FR-040**: The connect journey MUST be instrumented end-to-end as distinct events sufficient to build a drop-off funnel: at minimum — attempt started (with entry point), intro continued, hand-off launched, hand-off returned (with result), link confirmed (with how: redirect vs. resume-check), voice list set (with auto vs. manual), completion (with entry point and whether fallback was used), fallback shown (with reason), fallback sign-in done, failure (with stage and reason), abandonment (with last stage), reconciliation shown, reconciliation resolved (with choice), disconnect (with origin), voice list changed (with origin).
- **FR-041**: Advertising identifiers and ad-personalisation signals MUST NOT be collected.
- **FR-042**: The app's published data-safety disclosure and privacy policy MUST be updated to reflect analytics collection. *(Repo artifacts updated in this feature; the live store-console equivalents are a manual follow-up.)*

#### Non-goals / retained behaviour

- **FR-043**: Spec 007's voice add/edit/delete behaviour and its unlinked/no-list voice responses MUST remain unchanged.
- **FR-044**: This feature MUST NOT implement server sync of categorisation corrections or app settings.
- **FR-045**: No migration logic for prior spec-007 users is required; the feature assumes no active user base.

### Key Entities

- **User Account**: The single persistent identity for a person, identified by a Google identity, carrying their email. Holds zero, one, or both capabilities: *signed in* (app holds a session credential for it) and *Alexa connected* (an Alexa account is linked to it). Same entity as spec 007's "User Account".
- **App Session Credential**: What the app stores after a successful connect (or in-app sign-in) to act as the User Account without re-authenticating each launch.
- **Connect Attempt Correlation**: A one-time value created when a connect flow starts, carrying the originating list (if any) and the initiating device's current identity (if any); consumed when the flow completes; expires if unused.
- **Alexa Account Link**: The association between an Amazon Alexa account and one User Account, produced by completing account linking. Replaced, not duplicated, on re-link. Same as spec 007.
- **Voice List Designation**: Which one of the connected user's own lists voice commands operate on; changeable without re-linking. Same as spec 007.
- **Analytics Consent State**: Per-device on/off setting for anonymous usage collection; defaults on.
- **Connect Journey Event**: An anonymous record of the user reaching a step (or failure/branch) in the connect flow, with non-identifying attributes only.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A user can go from tapping "Connect to Alexa" on a list they own to a confirmed connection with that list designated, in under 2 minutes, doing at most one identity confirmation and no separate in-app sign-in.
- **SC-002**: Across all views (every list menu and Settings), the displayed Alexa connection state is identical at any given moment — zero observed contradictions in testing.
- **SC-003**: When the connect flow does not return to the app directly, the app still reflects the completed connection within 30 seconds of the app next becoming active, without the user restarting the flow.
- **SC-004**: A user whose primary flow cannot proceed is presented a working alternative route 100% of the time — the flow never dead-ends on a blank or error-only screen.
- **SC-005**: A user who links as a different identity than they are signed in as is always shown the reconciliation choice — never a silently switched or silently mismatched state.
- **SC-006**: Disconnecting Alexa never signs the user out; attempting a bare sign-out while connected always surfaces the combined action instead.
- **SC-007**: 100% of recorded analytics events are free of email addresses and other personal identifiers, verified by inspection of the event schema and a captured sample.
- **SC-008**: The connect-journey funnel can be reconstructed from analytics for any completed or abandoned attempt, showing which step each attempt reached and where drop-off occurred.
- **SC-009**: A user can turn analytics off in Settings and no further events are sent from that device.

## Assumptions

- No active production users exist; no migration, backfill, or forced re-link is needed.
- Google remains the sole identity provider for v1; email/password, Apple, Amazon-as-identity, etc. are out of scope.
- The Food Manager server continues to host the OAuth authorization endpoints spec 007 introduced; this feature adds a link-status/correlation endpoint and a session-credential mechanism rather than replacing the OAuth server.
- The Alexa skill will be certified/made live by the maintainer as a release prerequisite; pre-certification testing uses the developer's own Amazon account. Fixing the known `AddItemIntent` slot-parsing bug is handled alongside certification, not in this feature's app code.
- Amazon's app-to-app account-linking mechanism is available to this skill and supports a redirect back into the Food Manager Android app.
- The analytics provider is Firebase Analytics (GA4), added to the maintainer's existing Google Cloud project; DebugView is used for low-volume verification during development.
- "Under 2 minutes" (SC-001) assumes the Alexa app is installed, the user is logged into it, and network conditions are normal.
- The device is Android (constitution Principle I); no iOS path.
- Connecting is a single-device flow. The same account used on a second device that has its own separate local lists is not reconciled by this feature (inherited out-of-scope from spec 007).
- Updating the live Play Console data-safety form and hosted privacy policy is a manual step the maintainer performs; this feature updates the in-repo equivalents and provides the text.

## Dependencies

- Spec 007 (`007-alexa-account-linking`): this feature supersedes its User Stories 1–2 and the flow parts of FR-001/004/015/016, and depends on its server OAuth endpoints, `UserAccount`, `Alexa Account Link`, and `Voice List Designation` concepts remaining in place.
- Spec 009 (`009-voice-link-offline-fix`): the offline/last-known-state posture for voice-link status is consistent with, and extended by, FR-023/FR-028 here. **Partly superseded** — see "Follow-up fixes" below.
- Constitution amendment to v2.1.0 permitting anonymous, consent-toggleable product analytics without violating Local-First (Principle IV) — list, category, and correction data still never leave the device except via explicit opt-in sharing.

## Follow-up fixes (post-implementation)

Changes made on the feature branch after the initial implementation, in response to on-device testing.

### Instant list drawer + persisted status + offline indicator

Double-tapping a list on Lists Home used to open its actions sheet only after an awaited
`GET /users/me` refresh (blocking for up to ~20s on a slow/unreachable server) and then render a
"Couldn't refresh Alexa status / Retry" row even for a user who had never connected Alexa.

- **`_openActions` now performs zero awaits before showing the sheet.** It renders synchronously
  from `AlexaConnectionService.status` and fires a background `maybeRefresh()` for the *next*
  open.
- **Last-known status is persisted locally.** New `VoiceLinkStatusStore` (`JsonStore`-backed,
  `voice_link_status.json`; the transient `isStale` flag is never written). `AlexaConnectionService.hydrate()`
  seeds `status` from it before the first frame (`main.dart`); `refresh()` and `markSignedOut()`
  write through. So a cold start renders the real last-known Alexa state immediately.
- **The "Couldn't refresh Alexa status / Retry" affordance is removed from the Lists Home drawer.**
  A network problem now shows only as (a) a quiet `Icons.cloud_off` glyph beside the "Shopping
  lists" title and (b) a muted "No network connection" caption under "Connect to Alexa" in the
  sheet when not yet connected. `shopping_list_page` / `settings_page` keep their existing
  `isStale` indicators for now — may be aligned later.
- **New `ConnectivityService`** wraps `connectivity_plus` behind an injectable `ConnectivityProbe`
  seam (no plugin symbol is reachable from `flutter test`), exposing `ValueNotifier<bool> isOffline`.
  Because `connectivity_plus` reports interface availability rather than server reachability,
  `ConnectivityService` fires `AlexaConnectionService.maybeRefresh()` on every offline→online
  transition.
- Both new services are test-overridable params on `AppServices`. New dependency: `connectivity_plus`.

**This supersedes spec 009's "no connectivity-change listener; manual Retry only; no auto-retry
on connectivity restoration" posture for the Alexa-status path** — reconnection now re-checks
automatically and the manual Retry control is gone from the Lists Home drawer. Spec 009's rule
that local list data always renders immediately and network calls never block the UI is
unchanged and is in fact strengthened here.

## Revision 2026-09-01 — App-to-App linking removed; guided redirect only

On-device testing showed the primary Amazon App-to-App ("one-tap") flow could not be made to
work: the skill's real `client_id` / ASIN were never available, the reconstructed authorize URL
was unverified against Amazon's current docs, and the `url_launcher` hand-off to
`alexa.amazon.com/spa/skill-account-linking-consent` was unreliable — every attempt fell through
to the hidden fallback wizard, whose "the Alexa app isn't available for the one-tap flow" copy
was actively misleading on a device that *did* have the Alexa app.

**The one-tap flow is removed.** There is now a single guided path (what used to be the fallback,
minus the wizard framing):

1. "Connect to Alexa" from a list drawer or Settings → intro screen.
2. Continue → the app ensures an in-app Google sign-in (silent when already signed in), then opens
   Alexa: `alexa://` if the app is installed, else `https://www.amazon.com/alexa-skills`.
3. The user enables the "Food Manager" skill in Alexa and signs in there with the **same** Google
   account.
4. Back in the app → "I've enabled it" → the app polls `POST /link-status/poll` **by Google
   identity** (sending the originating list id + device id so an owned originating list is
   auto-designated). Linked → connected + session token minted; still not linked → troubleshooting
   screen. A connect that finished in the Alexa app is also picked up by the normal
   foreground-resume `maybeRefresh()`.

**Removed** (client): the authorize-URL builder, the connect nonce + PKCE, `PendingConnectAttempt`
and its secure-storage slot, the `https://<api>/alexa/linked` App Link intent-filter +
`DeepLinkService` + `handleIncomingLink`, the resume-poll-by-nonce path, and the identity
**reconciliation card** (US5 / FR-033–FR-035) — with an explicit in-app sign-in *before* the
hand-off there is no second identity to reconcile; a user who enables the skill under a different
Google account simply gets "not linked" and retries. `crypto` and `app_links` dependencies
dropped.

**Removed / dormant** (server): the by-identity branch of `POST /link-status/poll` now applies
designation; `GET /alexa/linked` and the nonce branch of the poll (PKCE check, `409
identity_mismatch`, `ConnectAttempt` consumption) remain in the codebase but the client no longer
calls them — safe to delete in a later pass along with the `ConnectAttempt` table and
`OAuthController.ConnectNonce`.

**Affected requirements**: FR-007 (App-to-App → guided redirect), FR-011/FR-013/FR-016 (nonce
correlation → by-identity poll; the 1-hour resume window is now just the normal foreground
refresh), FR-015 (`login_hint` carried into Amazon's flow → the user picks the account on the
skill's own linking screen; the in-app Google chooser already defaults to their signed-in
account), FR-033–FR-035 (reconciliation — dropped). FR-002 still holds: completing the connect
still signs the user in, now because the in-app Google sign-in is an explicit first step rather
than a byproduct. The analytics funnel (FR-040) is trimmed to: `alexa_connect_started`,
`alexa_connect_intro_continued`, `alexa_connect_handoff_launched` (`web_fallback` bool),
`alexa_link_confirmed`, `alexa_voice_list_set` (`mode`), `alexa_connect_completed`,
`alexa_connect_failed` (`reason`: `sign_in_failed` | `launch_failed` | `network` | `not_linked`),
`alexa_connect_abandoned`, `alexa_disconnected`, `alexa_voice_list_changed`.

## Revision 2026-09-04 — No in-app Alexa launch; failure routes straight to troubleshooting

On-device testing (Pixel 8 Pro) reproduced "You didn't finish connecting" with the app and the
Alexa skill both confirmed under the same Google account — the two-screen guided journey (intro,
then "enable the skill" with an `alexa://`/web hand-off and an "Open Alexa again" button) was more
UI than the flow needs, and its account-mismatch safety net (a second, independently-chosen "Alexa
account") was considered and explicitly parked as unnecessary complexity (YAGNI) rather than built.

**The in-app launch of Alexa is removed.** The guided journey is now:

1. "Connect to Alexa" from a list drawer or Settings → a single instructions screen: enable the
   "Food Manager" skill yourself in the Alexa app, sign in there with the same Google account you
   use in Food Manager, then tap "Check connection".
2. Tapping it ensures an in-app Google sign-in (silent when already signed in), then polls
   `POST /link-status/poll` **by Google identity** exactly as before.
3. Linked → connected + session token minted, same as before.
4. Still not linked (or the poll/sign-in fails) → the app pushes straight into
   `AlexaTroubleshootingPage` instead of an inline "didn't finish" screen. That page now also
   offers **"Try again"**, which re-runs the same check without leaving the page; success pops the
   page to reveal the connected state underneath.

**Removed** (client): the `alexa://`/web hand-off (`AlexaLinkService`, the `url_launcher`
dependency), the intro screen, the separate "enable the skill" screen and its "Open Alexa again"
button, and the inline "didn't finish connecting" screen. `ConnectFlowState` drops `busy` and
`enabling` — the journey is now just `idle → confirming → succeeded | failed`.

**Unchanged**: the by-identity poll itself, session-token minting, and originating-list
designation — this revision is UI/navigation only. A real connect failure with matching Google
accounts on both sides (as reproduced during this testing) is a separate, still-open server-side
question, not something this revision addresses.

**Affected requirements**: analytics funnel (FR-040) drops `alexa_connect_intro_continued` and
`alexa_connect_handoff_launched` — see contracts/analytics-events.md.
