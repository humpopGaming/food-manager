# Feature Specification: Guided Alexa Connection Help

**Feature Branch**: `worktree-alexa-guided-connection-help`

**Created**: 2026-10-19

**Status**: Draft

**Input**: User description: "Guided Alexa connection help: replace the generic tip list on the Alexa help page with a diagnosis-first card per failure reason (not linked, disconnected here but still enabled in Alexa, different sign-in, no network, our server) showing a headline, numbered steps for the current Alexa app layout and one primary action; collapse the old tips into 'Still stuck?' with a copy-diagnostics code; while the help page is open, re-check the Alexa link when the app is resumed and on a capped interval so a successful relink in Alexa is detected automatically and the page closes itself showing Connected (quiet on slow or no connection). Include a spike, not shipped by default, on having the Alexa skill return a link-account prompt when it refuses an unlinked request, to see whether it removes the disable/enable trip. Out of scope: changing what Disconnect Alexa does; deep links into the Alexa app."

## Background

When "Check connection" does not find an Alexa link, the user lands on a help page that shows the same five generic tips (check the skill name, skill already enabled, same sign-in method, region, contact support), with at most one hint card above them. Several causes are outside our control: Alexa keeps the credentials it was given earlier, so the only way back is to leave the app, disable and re-enable the skill in the Alexa app, sign in, return, leave the help page and notice that the app now says Connected. Users must work out which tip applies to them, and must discover for themselves that the fix has worked.

The app already tells these situations apart internally (not linked, disconnected here but still enabled in Alexa, no network, our server failed, sign-in failed). This feature makes the help page say so, and makes success noticeable without a manual step.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - See the one thing to do next (Priority: P1)

A user whose Alexa check failed opens the help page and sees a single card for their situation: a plain-language headline saying what is wrong, two to four numbered steps, and one primary action. They are not asked to read a list of tips to find the relevant one.

**Why this priority**: This is the core complaint — a wall of text where the user must diagnose themselves. Delivering only this story already removes most of the confusion.

**Independent Test**: For each failure reason, put the connect flow into that failed state and open the help page. Confirm exactly one diagnosis card is shown, it matches the reason, and the old tips are not shown expanded.

**Acceptance Scenarios**:

1. **Given** the check found no link and this account has never had one, **When** the help page opens, **Then** it shows a card headed for "Alexa isn't linked yet" with numbered steps to enable the skill and sign in with the same sign-in method used in Food Manager, and a primary action to check again.
2. **Given** the user disconnected Alexa in Food Manager and the skill is still enabled in the Alexa app, **When** the help page opens, **Then** it shows a card explaining that Alexa still thinks it is connected, with numbered steps to disable and re-enable the skill and sign in with the user's own sign-in method (named, e.g. "Amazon"), and a primary action to check again.
3. **Given** the check found no link, **When** the not-linked card is shown, **Then** it also tells the user that if they signed in to Alexa with a different sign-in method, they can add that method (secondary action) and check again; the primary action stays "Check again".
4. **Given** the device has no usable connection, **When** the help page opens, **Then** it shows a card saying there is no connection, with no steps that involve Alexa, and a retry action; the check also retries by itself when the connection returns.
5. **Given** our server failed to answer, **When** the help page opens, **Then** it shows a card saying the problem is on our side and not caused by the user, with a retry action, and no Alexa steps.
6. **Given** any diagnosis card is shown, **When** the user reads it, **Then** each numbered step names screens and buttons as they appear in the current Alexa app layout.

---

### User Story 2 - Connected is detected for me (Priority: P1)

After doing the steps in the Alexa app, the user returns to Food Manager. Without tapping anything, the app notices the link now exists, shows Connected, and closes the help page.

**Why this priority**: This is the specific test-time pain: after fixing things in Alexa the user has to guess to leave the screen and look. Detection removes that dead end and confirms the fix worked.

**Independent Test**: With the help page open on a failed check, create the link on the server side (or relink in Alexa), bring the app back to the foreground, and confirm the page closes showing Connected without any tap.

**Acceptance Scenarios**:

1. **Given** the help page is open after a failed check, **When** the user returns to the app from the Alexa app and the account is now linked, **Then** the app shows Connected and the help page closes without user action.
2. **Given** the help page stays in the foreground, **When** the link appears, **Then** it is detected within the re-check interval and the same result occurs.
3. **Given** the help page is open and the link is still missing, **When** re-checks run, **Then** the page does not flicker, does not show new error messages for each unsuccessful check, and keeps the current card.
4. **Given** the connection is slow or absent during a re-check, **When** the check cannot complete, **Then** nothing is shown to the user beyond the existing card (or, if offline, the no-connection card) and checking resumes when conditions allow.
5. **Given** the help page has been open for a long time, **When** the re-check limit is reached, **Then** automatic checking stops, the card remains, and the "Check again" action still works; returning the app to the foreground resumes checking.
6. **Given** the user leaves the help page, **When** it is closed, **Then** no further background checking from that page happens.

---

### User Story 3 - Still stuck? Get help with a code (Priority: P2)

If none of the cards solved it, the user opens a collapsed "Still stuck?" section that holds the previous general tips (skill name, region, and so on) and a short diagnostics code they can copy and send to support.

**Why this priority**: Keeps the existing safety net without cluttering the main view, and gives support something concrete to work from. It is secondary to being told the right step.

**Independent Test**: Open the help page, expand "Still stuck?", confirm the old tips are there, tap Copy code and confirm the clipboard holds a code that contains no personal information.

**Acceptance Scenarios**:

1. **Given** the help page is open, **When** it first renders, **Then** "Still stuck?" is collapsed and the old tips are not visible.
2. **Given** "Still stuck?" is expanded, **When** the user taps Copy code, **Then** the code is on the clipboard and the user sees a confirmation.
3. **Given** the help page was reached from Settings with no failed check, **When** it opens, **Then** it shows a general "how connecting works" card (enable the skill, sign in with the same method, check) followed by "Still stuck?"; no failure diagnosis is implied.
4. **Given** a diagnostics code, **When** it is inspected, **Then** it identifies the failure reason, app version and build, and the time, and contains no email address, name, token, list name or other personal data.

---

### User Story 4 - Spike: can Alexa prompt the relink for us? (Priority: P3)

A time-boxed observation on a real device to learn whether the link-account prompt the Alexa skill already sends when it refuses an unlinked request lets a user whose Alexa still shows the skill as linked relink from within Alexa, without the disable/enable trip. No change to the skill is expected; if the prompt needs changing to work, that is a separate follow-up decision, not part of this feature.

**Why this priority**: Possible large payoff, but uncertain; it must not block the guided help or its detection.

**Independent Test**: On a real device with a dev skill that Alexa still shows as linked but whose token was revoked, ask Alexa for an item; record what Alexa shows and whether the user can complete the link from that prompt.

**Acceptance Scenarios**:

1. **Given** a dev skill that Alexa shows as linked but whose link was removed here, **When** the user asks Alexa for an item and the skill refuses, **Then** the observed result (does a prompt appear in the Alexa app, can it complete the link, does a second request then work) is written up in the feature's research notes.
2. **Given** the spike, **When** it is run, **Then** it makes no change to what the skill or the servers do for users.
3. **Given** the write-up, **When** the spike worked, **Then** a follow-up decision (ship it and shorten the cards' steps, or not) is recorded rather than shipped silently.

---

### User Story 5 - Bring my Alexa list back on a new or reinstalled phone (Priority: P1)

A user whose account is already linked to Alexa signs in on a phone that does not have their voice list: a new phone, a reinstall, or cleared app data. Alexa keeps adding items to that list on the server, but the phone shows no such list, and today says "Connected" without a word about it. The app notices that the list Alexa uses is not on this phone and says so, then lets the user either bring that list onto this phone (with its items and categories) or point Alexa at a list that is already here.

**Why this priority**: Found on 2026-10-19 on a real phone: after a reinstall, "Connected" and "Default Voice List: Aldi list" were shown, Alexa added two items, and the user saw nothing in the app and had no way to find out why. This is the most damaging way for the connection to look fine and fail, and it recurs on every new phone.

**Independent Test**: Sign in on a phone whose local lists have no list matching the account's voice list, with Alexa linked and items already on the server list. Confirm the notice appears, "Bring it here" shows the list with its server items, and a new spoken item then appears in it.

**Acceptance Scenarios**:

1. **Given** the account is signed in, Alexa is linked and its voice list is not on this phone, **When** the user opens Settings or My Lists, **Then** a notice says Alexa is adding to that list by name, that it is not on this phone, and offers "Bring it here" and "Use a list on this phone instead".
2. **Given** the notice, **When** the user taps "Bring it here", **Then** the list appears in My Lists with the items and categories held on the server, is shown as the Alexa list, and the notice goes away.
3. **Given** the list was brought here, **When** the user asks Alexa to add an item, **Then** it appears in that list after the next refresh.
4. **Given** the notice, **When** the user taps "Use a list on this phone instead", **Then** they choose from the lists on this phone and Alexa is pointed at it (the existing change flow); the notice goes away.
5. **Given** the connect flow has just finished, **When** the voice list is not on this phone, **Then** the Connected screen does not claim everything is ready: it shows the same notice and choices.
6. **Given** no connection or a slow one, **When** the user taps "Bring it here", **Then** a clear message says it could not be done yet and offers retry; nothing is lost and the notice stays.
7. **Given** a voice list that is on this phone, or no voice list chosen, **When** the user opens Settings or My Lists, **Then** no notice is shown.

---

### Edge Cases

- The user is signed out when the check fails: the sign-in step comes first, and the card appears after sign-in.
- The sign-in provider names the user holds are unknown (offline cache empty): steps say "the method you use in Food Manager".
- The user relinks Alexa under a different account than the one signed in to the app: detection does not claim Connected for the wrong account; the different-sign-in card shows instead.
- Connection drops mid-way through the steps: the card switches to no connection while offline and back to the Alexa card when online again, without losing the user's place.
- App is backgrounded for hours then resumed: checking resumes, with the limit counter reset.
- Screen readers: a changed diagnosis and the move to Connected are announced.
- Copy to clipboard unavailable or refused: a short message says it could not be copied and the code stays visible for typing.
- Rapid repeated taps on the primary action do not start overlapping checks.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The help page, when reached after a failed connect check, MUST show exactly one diagnosis card matching the failure reason, ahead of any other content.
- **FR-002**: The diagnosis cards MUST cover at least: not linked, disconnected here but still enabled in Alexa, possibly a different sign-in, no connection, and a problem on our side.
- **FR-003**: Each card MUST have a headline, two to four numbered steps (none for the connection and our-side cards beyond the retry), and one primary action.
- **FR-004**: Steps that refer to the Alexa app MUST use the screen and button names in the current Alexa app layout, and the wording MUST be verified on a real device before release.
- **FR-005**: The disconnected-but-still-enabled card MUST name the user's own sign-in method(s) in the sign in step; where unknown it MUST use a general phrase.
- **FR-006**: The no-connection and our-side cards MUST NOT tell the user to change anything in Alexa or Food Manager.
- **FR-007**: The previous general tips MUST remain available inside a collapsed "Still stuck?" section, which is collapsed by default.
- **FR-008**: "Still stuck?" MUST offer a copy action for a diagnostics code and confirm when copied.
- **FR-009**: The diagnostics code MUST contain only the failure reason, app version/build and a timestamp, and MUST NOT contain any personal data, credentials, list or item content.
- **FR-010**: While the help page is open after a failed check, the app MUST re-check the Alexa link when the app returns to the foreground and at a repeating interval.
- **FR-011**: Automatic re-checks MUST stop after a fixed maximum time or number of checks while the page stays open, MUST resume on the next return to the foreground, and MUST stop when the page closes.
- **FR-012**: When a re-check finds the account linked, the app MUST show Connected and close the help page without user action.
- **FR-013**: Unsuccessful or failed automatic re-checks MUST NOT show new messages, spinners that persist, or error dialogs; only the connectivity state may change the card.
- **FR-014**: The page MUST remain usable on slow or no connection: every check has a time limit, never blocks the UI, and a lost connection is shown as the no-connection card, not as an error report.
- **FR-015**: Connectivity failures MUST NOT be reported as errors; other swallowed errors MUST be reported through the existing error-reporting path.
- **FR-016**: Automatic checking MUST NOT run while the page was opened from Settings with no failed check.
- **FR-017**: Changes of diagnosis and the move to Connected MUST be announced to assistive technology, and all actions MUST meet the existing minimum touch-target size.
- **FR-018**: The page MUST follow DESIGN.md for colour, type, spacing and radius.
- **FR-019**: This feature MUST NOT change what "Disconnect Alexa" does, and MUST NOT add any link that opens the Alexa app.
- **FR-020**: The spike (User Story 4) MUST NOT change shipped behaviour of the skill or servers; its findings MUST be recorded in the feature's research notes.
- **FR-021**: The existing analytics funnel events for the connect flow MUST keep working, and the shown diagnosis (reason only) MAY be added as an event property, with no personal data.

- **FR-022**: When the account is signed in, Alexa is linked and the account's voice list is not among this phone's lists, the app MUST say so in Settings and My Lists, naming the list, and MUST offer "Bring it here" and "Use a list on this phone instead".
- **FR-023**: "Bring it here" MUST make that list available on this phone with its items and categories as held on the server, and mark it as the Alexa list; it MUST work for a list created by an earlier install or another phone of the same account.
- **FR-024**: Only the account whose voice list it is MAY bring it to a new phone; no other account, and no one without a signed-in session, can gain access to it this way. Accounts are never matched by email address.
- **FR-025**: Bringing the list here MUST leave the list's items intact, MUST be safe to repeat, and MUST NOT create a duplicate list on this phone.
- **FR-026**: A failed or slow attempt MUST give a clear message with retry, MUST NOT be reported as an error when it is only connectivity, and MUST leave the notice in place.
- **FR-027**: The Connected screen and the Alexa section of Settings MUST NOT present the connection as ready while the voice list is missing from this phone.
- **FR-028**: Alexa's behaviour for the user MUST NOT change: items keep going to the account's voice list throughout.

### Key Entities

- **Failure reason**: why the last check did not find a link (not linked, disconnected here, possibly different sign-in, network, our server, sign-in failed). Drives which card is shown.
- **Diagnosis card**: headline, numbered steps and one primary action for a failure reason.
- **Diagnostics code**: a short, copyable string identifying reason, app version/build and time, with no personal data.
- **Missing voice list**: the state in which the account's voice list exists on the server but no list on this phone is that list.
- **Recheck session**: the period the help page is open after a failed check, with its limited number/duration of automatic checks.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In a review of each failure reason on a real phone, a person sees exactly one relevant diagnosis card on opening the help page and can state their next step without scrolling past unrelated advice (verified for all five card types).
- **SC-002**: After completing the relink steps in the Alexa app and returning to Food Manager, the app shows Connected within 10 seconds of the user being back on the help page, with zero taps.
- **SC-003**: Over the capped checking window, the page makes no more than a small fixed number of checks (as set in the plan) and stops entirely when the page closes or the limit is reached.
- **SC-004**: With airplane mode on, opening the help page and waiting through a full check cycle produces no error dialog or error report, and the page shows the no-connection card.
- **SC-005**: The diagnostics code, inspected in tests with a signed-in user, contains none of the user's email, name, tokens, list names or item names.
- **SC-006**: The spike's findings (works / does not work / works with caveats, on which device and Alexa app version) are recorded within the feature, and a ship-or-not decision exists before the feature closes.
- **SC-007**: Every Alexa-app step in the cards matches the on-device screen labels in a check done on the day of release.

- **SC-008**: On a phone that lacks the account's voice list, a user sees the notice on first opening Settings or My Lists, and after "Bring it here" the next spoken item appears in the app within one refresh, with the list's earlier server items present.
- **SC-009**: No state exists in which the app shows Connected with a voice list name and an empty or unrelated My Lists without telling the user.

## Assumptions

- Users have the Food Manager skill enabled or can enable it in the Alexa app; Amazon controls the Alexa app's layout, which can change, so step wording needs a re-check before each release.
- "Not linked" and "possibly a different sign-in" cannot be told apart by the server today (accounts are never matched by email); the app distinguishes them only by whether the user holds more than one sign-in method or the status check hints at it. Where it cannot tell, the not-linked card includes the "use the same sign-in method" step and an action to add a sign-in method.
- The existing by-account link check (already used by "Check connection") is reused for automatic re-checks; no new server endpoint is needed.
- Existing connectivity detection and error reporting are reused.
- Re-check interval and cap are set during planning (starting point: about every 5 seconds, giving up after about 2 minutes, restarting on foreground).
- The skill already answers an unlinked request with a link-account prompt; the spike only observes what that does on a device. It runs only against the dev environment and dev skill; prod is never involved.
- Out of scope: changing what Disconnect Alexa does, deep links into the Alexa app, new analytics dashboards, and server-side detection of Alexa's own state.
- A voice list belongs to the account that designated it, not to the phone that created it; bringing it to a new phone moves its working ownership (changing, sharing, deleting) to that phone. If the user has several phones, the one that last brought it here holds that ownership.
- The server already tells the app which list is the account's voice list and its name; whether that list is on this phone is decided on the phone from its own lists.
- Added to this spec on 2026-10-19 after the reinstall failure above; it is delivered on the same branch and PR as the help-page work.
