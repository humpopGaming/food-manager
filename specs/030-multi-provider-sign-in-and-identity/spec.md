# Feature Specification: Multi-provider sign-in and identity

**Feature Branch**: `030-multi-provider-sign-in-and-identity`

**Created**: 2026-10-10

**Status**: Draft

**Input**: GitHub issue #82 "Multi-provider sign-in and identity (Microsoft, Amazon, email code)", the research brief (`market-research.md`, verdict RESHAPE), and the maintainer's Gate 1 notes (Microsoft kept; merge in the first cut; own Alexa linking page; email code via SES; infra applied by the maintainer).

## Background

Sign-in is Google-only today. A tester whose Alexa account uses a hotmail.co.uk address, and who has no Google account (or uses a different one), cannot connect Alexa or share a list. Two things hard-wire Google: (1) the account record is found by its Google identity, and (2) the Alexa linking page that the Alexa app opens signs the person in with Google, after which the app checks the connection by the *same* Google identity. The connect instructions therefore tell the user to "sign in with the same Google account you use here".

This feature makes the account independent of any one sign-in method. An account can have several sign-in methods (Google, Microsoft personal account, Amazon, or an email address confirmed with a one-time code). The Alexa linking page offers every method, Amazon first. If someone ends up with two accounts (for example, Amazon on the Alexa side and Microsoft in the app), they can merge them after proving they own both.

Signing in stays optional. It is only needed for sharing a list and for Alexa. The Shopping List, its Items, Categories and on-device Categorisation keep working fully with no account and no network (Constitution IV).

## Clarifications

### Session 2026-10-10

- Q: Scope for this feature vs later? → A: First cut = sign-in methods record + migration of existing Google accounts; Google, Microsoft (personal), Amazon (Login with Amazon) and email one-time-code sign-in; Alexa linking page offering all methods (Amazon first) linking by account; account merge with proof of both; Settings > Linked sign-in methods (add/remove, per-method deletion); updated Alexa connect instructions. Later: Apple (with iOS). Facebook is skipped.
- Q: Offline / slow-network behaviour? → A: Sign-in, add-method, merge and email-code requests need the network: show a clear non-blocking message with Retry and never block the local list. The Alexa connection check that runs in the background fails silently and retries with backoff; the user sees a message only if they tapped "Check connection". Email code resend has a cooldown and survives a slow response without sending twice. Signed-out and offline users keep the full local list and Categorisation.
- Q: How does the app version users have now keep working? → A: The backend changes, strictly additively. Old apps send a Google ID token or an existing app session token and poll the link-status endpoint by Google identity: all keep working. A Google ID token resolves through the new sign-in methods record (method = Google); existing session tokens stay valid with no re-link; existing Google accounts are backfilled by a migration (both storage backends) and the old Google-subject field stays readable until a later release removes it. New endpoints are added; none are changed or removed in this release.
- Q: What must the feature's device suite prove? → A: `integration_test/multi_provider_sign_in_and_identity_test.dart`, run against the branch's API run locally, one test per `quickstart.md` scenario: (1) email-code sign-in end to end using a dev-only code sink; (2) Settings > Linked sign-in methods lists, adds and removes a method and refuses to remove the last one; (3) merge of two accounts after proof of both; (4) offline sign-in shows the message and Retry while the list stays usable; (5) Alexa connect with a non-Google sign-in reaches connected by checking by account. Real Google/Microsoft/Amazon logins cannot be automated on the emulator: they go on the manual real-device checklist in `RELEASE-CHECKLIST.md`, with the real Alexa app test.
- Q: Is the Amazon user id the same between the Alexa linking login and the in-app Amazon login? → A: Run a time-boxed one-day spike first (task 1) and record the finding, but do not make the design depend on it. If the ids differ, the person merges the two accounts (User Story 4).
- Q: Point the Alexa skill straight at Login with Amazon? → A: No. Keep our own linking page offering every method, Amazon first. Pointing the skill at Amazon directly would force every existing Google-linked user to re-link. Existing Google users carry over with no action.
- Q: Keep Microsoft? → A: Yes. Personal-account Microsoft sign-in is a requirement (the hotmail.co.uk Alexa user is the trigger).
- Q: Account merge in the first cut? → A: Yes, kept simple: the user proves ownership of both accounts in the same session. Never match accounts automatically on email address.
- Q: Email one-time code: sender, limits, storing the email? → A: Amazon SES. Rate-limited per address and per IP, short expiry, single use. Storing the email address on the server is acceptable (sign-in is opt-in). The infrastructure (SES, secrets) is written as Terraform in `infra/` but applied by the maintainer, never by the factory.
- Q: Premium entitlements? → A: Tied to the Play account, not the sign-in. After a sign-in change only "restore purchases" is needed. (No purchase code exists in the app today, so nothing is built for this now; see Assumptions.)

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Sign in with an email address and a one-time code (Priority: P1)

A person with no Google account (for example a hotmail.co.uk user) opens Settings, taps "Sign in", picks "Continue with email", types their address, receives a 6-digit code by email, types it in, and is signed in. They can now share a list.

**Why this priority**: It is the catch-all that unblocks every address (Hotmail, Yahoo, iCloud, work) with one method and no third-party review, and it is the method the device suite can drive end to end.

**Independent Test**: On a fresh install against the local API, sign in by email using the dev code sink; Settings shows "Signed in as <address>" and Share list works.

**Acceptance Scenarios**:

1. **Given** a signed-out user, **When** they enter a valid address and tap "Send code", **Then** a code is emailed and the screen asks for it, showing where it was sent and a "Resend code" control that is disabled for 60 seconds.
2. **Given** a code was sent, **When** they enter it within 10 minutes, **Then** they are signed in and the code can never be used again.
3. **Given** a code was sent, **When** they enter a wrong code, **Then** they see "That code didn't match. Check the email and try again." and, after 5 wrong attempts, the code stops working and they must request a new one.
4. **Given** a slow connection, **When** "Send code" is tapped and the request is still in flight, **Then** the button shows progress and cannot be tapped again, and a retry of the same request never sends a second email.
5. **Given** the address has had 5 codes in the last hour, **When** another is requested, **Then** the user sees "Too many codes sent to this address. Try again later." and no email is sent.

---

### User Story 2 - Sign in with Microsoft, Amazon or Google (Priority: P1)

The sign-in screen lists four methods: Amazon, Google, Microsoft and email. A user picks one, completes that provider's login, and is signed in to Food Manager.

**Why this priority**: Amazon is the natural method for Alexa users; Microsoft covers the triggering hotmail.co.uk user with one tap; Google keeps working for everyone already using it.

**Independent Test**: On a real device, sign in with each provider in turn on a fresh install; each reaches "Signed in as …". (Manual: real provider logins cannot be automated on the emulator.)

**Acceptance Scenarios**:

1. **Given** a signed-out user, **When** they open sign-in, **Then** they see "Continue with Amazon", "Continue with Google", "Continue with Microsoft" and "Continue with email", in that order.
2. **Given** they pick Microsoft and sign in with a personal Outlook/Hotmail/Live account, **Then** they are signed in. Work or school Microsoft accounts are not required to work.
3. **Given** they cancel the provider's login, **Then** they return to the sign-in screen with no error message.
4. **Given** a user signed in with Google before this release, **When** they update the app, **Then** they are still signed in, to the same account, with no action.

---

### User Story 3 - Connect Alexa with any sign-in method (Priority: P1)

A user enables the Food Manager skill in the Alexa app. The linking page shows the four methods (Amazon first). They sign in there with, say, Amazon, and in Food Manager tap "Check connection". Food Manager checks by *account*, not by Google identity, and shows Connected.

**Why this priority**: This is the problem in the issue: a non-Google user cannot connect Alexa today.

**Independent Test**: Device suite scenario 5 drives the linking page with the email method (dev code sink) and confirms the app reaches Connected.

**Acceptance Scenarios**:

1. **Given** the Alexa linking page opens, **Then** it offers Amazon (first), Google, Microsoft and email.
2. **Given** the user signs in on the linking page with a method that belongs to the same account as the app, **When** they tap "Check connection", **Then** the app shows Connected and the originating list becomes the Alexa voice list, as today.
3. **Given** the user signed in on the linking page with a method that belongs to a *different* account, **When** they tap "Check connection", **Then** the troubleshooting page says "Alexa is linked to a different sign-in" and offers "Add a sign-in method", which leads to merge (User Story 4).
4. **Given** the user is not signed in to Food Manager at all, **When** they tap "Check connection", **Then** they are asked to sign in first, with any method, and the check then continues.
5. **Given** a user linked Alexa with Google before this release, **Then** their link keeps working with no re-linking.
6. The connect instructions no longer say "use the same Google account". They say to sign in on the Alexa linking page with the same sign-in method used in Food Manager, and that a different one can be merged afterwards.

---

### User Story 4 - Merge two accounts after proving both (Priority: P2)

A user signed in with Microsoft adds Amazon as a sign-in method, but that Amazon login already belongs to another Food Manager account (for example the one Alexa created). The app explains this and offers to merge. Because the user is signed in to one account and has just signed in to the other, they have proved both. After they confirm, there is one account with both methods, the Alexa link and the voice list.

**Why this priority**: Without merge, a person who used different methods on the Alexa side and the app side stays stuck. It is also the fallback if Amazon ids differ between the linking page and the app.

**Independent Test**: Device suite scenario 3: two accounts are created with two email addresses; signed in as the first, the user adds the second address; the app offers merge; after confirming, Linked sign-in methods lists both.

**Acceptance Scenarios**:

1. **Given** the user is signed in to account A, **When** they add a method that belongs to account B, **Then** the app shows "This sign-in belongs to another Food Manager account" with "Merge accounts" and "Cancel", and states what moves: sign-in methods, Alexa connection, voice list, and shared lists.
2. **Given** they confirm, **Then** account B's methods, Alexa link, voice-list choice (if A has none) and list memberships move to A, B is deleted, and other devices signed in to B are signed in to A with no action.
3. **Given** both accounts have an Alexa link or a voice list, **Then** A's are kept and B's are dropped, and the confirmation says so before the user confirms.
4. **Given** they cancel, **Then** nothing changes and the added method is not attached.
5. The app never merges or links accounts because two methods share an email address.

---

### User Story 5 - Manage linked sign-in methods in Settings (Priority: P2)

Settings > Linked sign-in methods lists the account's methods (provider and the address it shows), lets the user add another one and remove one. Removing a method deletes it and the email address stored with it. The last method cannot be removed; to remove everything the user deletes the account (existing spec 020 flow).

**Why this priority**: Users need to add a method to fix a mismatch and to remove one for privacy; Play's data-deletion policy expects per-method removal.

**Independent Test**: Device suite scenario 2.

**Acceptance Scenarios**:

1. **Given** a signed-in user, **When** they open Linked sign-in methods, **Then** each method shows its provider name and the address, and an "Add a sign-in method" row.
2. **Given** two methods, **When** they remove one and confirm, **Then** it disappears and the user stays signed in.
3. **Given** one method, **Then** its Remove control is disabled and reads "Your only sign-in method. Delete your account to remove it."
4. **Given** the user removes the method they used on this device, **Then** they stay signed in (the session belongs to the account, not the method).

---

### User Story 6 - Offline and slow network never block the list (Priority: P1)

A signed-out user with no connection taps "Sign in". They see "No connection. Sign-in needs the internet." with Retry. They go back and keep adding Items, which are categorised on-device as usual.

**Why this priority**: CLAUDE.md requires every new network path to fail gracefully, and Constitution IV requires the list to work with no account and no network.

**Independent Test**: Device suite scenario 4.

**Acceptance Scenarios**:

1. **Given** no network, **When** the user tries any sign-in method, add-method, remove-method, merge or email-code step, **Then** they see a short message with Retry, nothing hangs longer than 15 seconds, and the rest of the app stays usable.
2. **Given** no network, **Then** the background Alexa connection check fails silently and retries later with backoff; no message appears unless the user tapped "Check connection".
3. **Given** any signed-out or offline state, **Then** creating lists, adding Items, Categorisation, Strike-through and Delete work exactly as before.

---

### Edge Cases

- Two requests for the same new sign-in arrive together (today's race in `RELEASE-CHECKLIST.md` §0): exactly one account is created; the other request gets that same account, not an error.
- The user removes the method that the Alexa link was made with: the link stays (it belongs to the account).
- A merge where account B is signed in on another device: that device's session token now resolves to A; its next status refresh shows A's details.
- A merge where B owns shared lists: B's list memberships move to A; lists themselves are not copied or deleted.
- Email address entered with different case or spaces: treated as the same address (trimmed, lower-cased).
- Code requested, app killed, reopened: the user can request a new code (the cooldown is remembered server-side, so the 60 s still applies).
- The provider returns no email (Amazon or Microsoft can withhold it): sign-in still works; the method shows the provider name only.
- Account deletion (spec 020) also deletes every sign-in method and stored email.
- Old app version on a merged account: it keeps working through its session token; if it sends a Google ID token for a Google method now attached to A, it reaches A.
- A user in the middle of a provider login loses the network: they return to the sign-in screen with the offline message and Retry.

## Device test suite (joins the regression suite)

The feature ships its own device suite, `src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart`, run with `flutter test --flavor dev` on the `FoodManager_API35` emulator against this branch's API run locally (`dotnet run`, `ASPNETCORE_ENVIRONMENT=Development`, never the dev or prod AWS API). It has one test per `quickstart.md` scenario:

1. Email-code sign-in end to end, reading the code from the dev-only code sink.
2. Settings > Linked sign-in methods lists, adds and removes a method, and refuses to remove the last one.
3. Merge of two accounts after proof of both.
4. Offline sign-in shows the message and Retry while the list stays usable.
5. Alexa connect with a non-Google sign-in reaches Connected by checking by account (the test drives the linking page and token exchange over HTTP, as the Alexa app would, using the email method).

The suite joins the regression suite that Feature Factory runs in full on every feature. The dev-only code sink exists only when the API runs in the Development environment; it is never reachable on dev or prod AWS.

Real Google, Microsoft and Amazon logins cannot be automated on the emulator. They, and the real Alexa app linking test, are manual real-device steps in `RELEASE-CHECKLIST.md`.

## Backward compatibility with the live app version

The backend **does** change, and every change is additive:

- The app version users have now sends a Google ID token or an existing app session token, and checks the Alexa connection by Google identity (`POST /link-status/poll` with `googleIdToken`). All of these keep working unchanged.
- A Google ID token now resolves through the new sign-in methods record (method = Google), and reaches the same account as before.
- Existing app session tokens stay valid; nobody re-signs-in or re-links Alexa.
- A one-off migration (both SQLite and DynamoDB) copies every existing account's Google identity into the sign-in methods record. The old Google-subject field on the account stays and stays readable until a later release removes it.
- New endpoints are added. No existing app-facing endpoint is changed in shape or removed in this release. `POST /link-status/poll` additionally accepts an app session token (bearer) when no `googleIdToken` is sent; requests that send `googleIdToken` behave exactly as before.
- The Alexa-facing `/oauth/authorize` keeps its URL and contract with Amazon; it now shows the method chooser instead of going straight to Google. Existing Alexa links (tokens held by Amazon) are untouched, so no existing user re-links.
- Shared-list membership records created for Google accounts keep their existing key; new non-Google accounts use an account-based key.

## Network behaviour (none, slow)

- Sign-in, add-method, remove-method, merge, and the email code send/verify steps need the network. Offline or failed: a clear, non-blocking message with Retry ("No connection. Sign-in needs the internet."), never a hang (15 s timeout), never blocking the Shopping List.
- The background Alexa connection check (on resume, connectivity restore) fails silently and retries with backoff (up to 5 minutes between tries). Only a user tap on "Check connection" shows a message.
- "Send code" is idempotent: each tap carries a request id, so a retried slow request does not send a second email; the button is disabled while in flight; resend has a 60 s cooldown.
- Connectivity failures (no connection, timeout) are not reported as errors. Any other caught failure that is swallowed is reported through the error reporter (CLAUDE.md "Error reporting").
- Signed-out and offline users keep the full local list and on-device Categorisation.

## Requirements *(mandatory)*

### Functional Requirements

**Accounts and sign-in methods**

- **FR-001**: An account MUST be able to hold one or more sign-in methods. A method is identified by provider (google, microsoft, amazon, email) plus the provider's stable user id (for email, the normalised address). One method belongs to at most one account.
- **FR-002**: Existing Google accounts MUST be carried into the sign-in methods record by a migration on both storage backends, with no user action, no re-sign-in and no Alexa re-link.
- **FR-003**: Creating the account for a first-time method MUST be race-safe: concurrent first sign-ins with the same method produce one account.
- **FR-004**: Signing in with any method MUST give the app an app session token for that account (the existing long-lived, device-bound token, revoked only on sign-out).
- **FR-005**: Signing in MUST stay optional. Signed-out users MUST keep the full local Shopping List, Categories, Items and on-device Categorisation.

**Providers**

- **FR-006**: The app MUST offer Amazon, Google, Microsoft (personal accounts) and email one-time code, in that order.
- **FR-007**: Google sign-in MUST keep working for existing users exactly as now.
- **FR-008**: Email codes MUST be 6 digits, expire after 10 minutes, be single-use, stop working after 5 wrong attempts, and be stored only as a hash.
- **FR-009**: Email code sending MUST be rate-limited: at most 5 codes per address per hour and 20 per IP address per hour, with a 60-second resend cooldown per address. A repeated request with the same request id MUST NOT send a second email.
- **FR-010**: Email codes MUST be sent through Amazon SES. In the local Development environment only, codes MUST instead go to a dev-only code sink readable by the device suite; that sink MUST NOT exist in any deployed environment.
- **FR-011**: Accounts MUST never be matched, linked or merged automatically because of a shared email address.

**Alexa**

- **FR-012**: The Alexa linking page MUST offer every method, Amazon first, and MUST link the Alexa skill to the resulting account.
- **FR-013**: The app MUST be able to check the Alexa connection by account (with its app session token), in addition to the existing check by Google identity.
- **FR-014**: When the Alexa link belongs to a different account than the app's, the troubleshooting page MUST say so and offer adding a sign-in method (leading to merge).
- **FR-015**: The connect instructions MUST no longer tell the user to use the same Google account.

**Merge**

- **FR-016**: When a signed-in user adds a method that belongs to another account, the app MUST offer to merge, and MUST merge only after the user confirms. Proof of both accounts = a valid session for the current account plus a successful sign-in with the other account's method in the same flow, consumed within 10 minutes.
- **FR-017**: A merge MUST move the other account's methods, session tokens, Alexa link (only if the current account has none), voice-list choice (only if the current account has none) and list memberships to the current account, then delete the other account.

**Manage methods**

- **FR-018**: Settings MUST show "Linked sign-in methods" for a signed-in user, listing each method's provider and shown address, with add and remove.
- **FR-019**: Removing a method MUST delete it and any email address stored with it. Removing the last method MUST be refused, in the app and on the server.
- **FR-020**: Account deletion (spec 020) MUST also delete every sign-in method and email-code record of the account.

**Network and errors**

- **FR-021**: Every new network step MUST time out within 15 seconds and fail with a clear message and Retry where the user started it, or silently with backoff where they did not.
- **FR-022**: Any caught failure that is swallowed and is not a connectivity failure MUST be reported through the error reporter, without user data (no email addresses, codes or tokens in reports or logs).

**Compatibility**

- **FR-023**: Every existing app-facing endpoint MUST keep its request and response shape. New capability MUST come from new endpoints or optional new inputs only.

**Design and accessibility**

- **FR-025**: New screens (method chooser, email code entry, Linked sign-in methods, merge confirmation) MUST follow `DESIGN.md`: one `primary` action per view, grouped settings cards, every tap target at least 48dp, and every control with an accessible label. Provider buttons use each provider's name in text ("Continue with Amazon"); provider logos are optional.

**Infrastructure**

- **FR-024**: SES sending, its IAM permission and the new provider client secrets MUST be defined as Terraform in `infra/`, and applied by the maintainer, never by the factory. The steps go in `RELEASE-CHECKLIST.md`.

### Key Entities

- **Account** (existing `UserAccount`): one person's Food Manager identity. Keeps its id, display email/name, Alexa voice-list choice. Its old Google-subject field stays readable for one release.
- **Sign-in method** (new): provider + provider user id → account. Carries the email address the provider showed (optional) and when it was added.
- **Email code** (new): hashed code for a normalised address, expiry, attempt count, used flag, request id.
- **Merge ticket** (new): short-lived proof that the caller just signed in to another account; consumed once by the merge.
- **App session token** (existing): unchanged; a merge re-points the other account's tokens.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A user with only a hotmail.co.uk address can sign in, connect Alexa and share a list, end to end on a real device.
- **SC-002**: 100% of existing Google-signed-in users and Alexa links keep working after the update with no action (verified by the migration test on both storage backends and a real-device check).
- **SC-003**: Email-code sign-in takes under 2 minutes from tapping "Sign in" to signed in, given the email arrives.
- **SC-004**: With no network, every new sign-in step shows its message within 15 seconds and the Shopping List remains fully usable.
- **SC-005**: All five device-suite scenarios pass on the `FoodManager_API35` emulator, and every pre-existing `integration_test/` suite still passes.
- **SC-006**: No email address, code or token appears in error reports or server logs.

## Assumptions

- No premium or purchase code exists in the app today. Entitlements will be tied to the Play account, so a sign-in change needs only "restore purchases" when premium is built. Nothing is built for it here.
- Microsoft support covers personal accounts (consumer tenant) only.
- Amazon and Microsoft sign-in in the app go through the server (a browser tab on the server's own login flow) so that the app and the Alexa linking page use the same provider registration; Google in the app keeps the existing native sign-in.
- The Amazon user id is expected to match between the linking page and the app because both use one Amazon security profile through the same server flow; task 1's spike confirms this, and merge covers the case where it does not.
- SES starts in sandbox for dev (verified recipient addresses only). Production SES access, the sending domain/identity and DKIM are maintainer steps.
- The email method stores the address on the server; this is acceptable because sign-in is opt-in (Gate 1).
- Apple sign-in waits for iOS; Facebook is out of scope.

## Open questions

These were not settled by the Q&A or Gate 1 notes and are left for the maintainer, not guessed:

1. **Sending address and domain for SES**: which domain and from-address (for example `no-reply@<domain>`)? The project has no custom domain today (the API is on an `execute-api` URL). Without one, SES can only send from a single verified email address.
2. **Linking page presentation**: is a plain server-rendered page styled with DESIGN.md tokens acceptable for the Alexa linking page, or should it get its own design pass?
3. **Merge conflict rule**: when both accounts have an Alexa link or a voice list, the spec keeps the current (signed-in) account's and drops the other's. Confirm that is the desired rule rather than asking the user to choose.
4. **When the old Google-subject field is removed**: which later release, and does it need its own spec?
5. **Analytics**: should the sign-in method chosen (provider name only, no identifier) and merge completion be logged as anonymous, consent-gated analytics events? Not decided, so the plan adds no new events.
6. **Provider app registrations**: the Microsoft (consumer) app registration and the Login with Amazon security profile do not exist yet. Who creates them, under which developer accounts, and which redirect URLs are registered for dev and prod? Treated as maintainer steps in `RELEASE-CHECKLIST.md` until answered.
