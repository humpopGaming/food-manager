# Phase 1 Data Model: Alexa Connect Experience

Two new server tables in the existing `households.db` (same `sqlite-net-pcl` file and lazy
`CreateTableAsync<T>()`-on-first-use pattern as `Household`/`Invite`/`AlexaOAuthToken`). **No
existing table's schema changes** — `UserAccount`, `AuthorizationCode` and `AlexaOAuthToken` from
spec 007 are reused exactly as they are. Client-side, one existing model is extended and two small
new client-only records appear.

## ConnectAttempt (new, server)

Spec Key Entity: **Connect Attempt Correlation**. The one-time value the app mints at the start of
every connect attempt, carrying enough context to finish the job when the flow returns — or when it
doesn't return at all and the app has to poll.

| Field | Type | Notes |
|---|---|---|
| `Nonce` | `string` (PK) | 256-bit random, base64url. Sent as OAuth `state`. Never reused. |
| `CodeChallenge` | `string` | `S256(code_verifier)`; the verifier itself never leaves the device until the exchange (research.md §4) |
| `OriginatingListId` | `Guid?` | The list the flow was launched from; null when launched from Settings (FR-009 → prompt for a list) |
| `OriginatingDeviceId` | `string` | The app's local `deviceId`, needed to apply the owner-only designation rule (FR-010) without a second round trip |
| `InitiatingGoogleSubject` | `string?` | The identity the app was signed in as when the attempt started, or null if anonymous. Compared against the completing identity to detect a mismatch (FR-033) |
| `UserAccountId` | `Guid?` | Null until the flow completes; set when `POST /oauth/token` resolves the account for this nonce |
| `CreatedAt` | `DateTimeOffset` | |
| `ExpiresAt` | `DateTimeOffset` | `CreatedAt` + **15 minutes** (FR-016) |
| `ConsumedAt` | `DateTimeOffset?` | Set when `/link-status` first returns a completed result *and* mints a session token |

**Validation / rules**:

- A nonce is **consumable exactly once**, via the same atomic conditional `UPDATE`
  (`ConsumedAt IS NULL AND ExpiresAt > now`) that `SqliteInviteRepository` and
  `SqliteAuthorizationCodeRepository` already use. This is what makes "tap Connect twice quickly"
  resolve to exactly one connected state (spec Edge Cases) — the later completion supersedes,
  and neither produces a duplicate account.
- An attempt whose `ExpiresAt` has passed with `UserAccountId` still null **must not** later
  produce a connection: `/link-status` returns `expired`, and `POST /oauth/token` refuses to bind
  it. This is the "never reopened the app for days" edge case — the server holds no partial link.
- `CodeChallenge` must match the `code_verifier` presented at exchange, or the exchange fails
  (`invalid_grant`). A mismatch is a security event, not a user error, and is not retried.
- Rows are never deleted inline; expired/consumed rows are inert. (A future sweep is not built —
  YAGNI, and the table is one row per connect attempt at single-user scale.)

**State transitions**:

```text
created (UserAccountId null, ConsumedAt null)
  ├── Amazon completes -> POST /oauth/token binds UserAccountId   -> completed-unconsumed
  │      └── /link-status (either mode) mints session token       -> consumed  [terminal]
  └── 15 min elapse with UserAccountId still null                 -> expired   [terminal]
```

## AppSessionToken (new, server)

Spec Key Entity: **App Session Credential**. What lets the app act as the signed-in `UserAccount`
without re-authenticating each launch (FR-012).

| Field | Type | Notes |
|---|---|---|
| `Id` | `Guid` (PK) | |
| `UserAccountId` | `Guid` | |
| `DeviceId` | `string?` | The issuing device's local `deviceId`, when the caller supplied one. Lets `IssueAsync` revoke this device's own prior token before minting a new one (see rules below). Null when the caller didn't supply a deviceId. |
| `TokenHash` | `string` | SHA-256 of the 256-bit opaque bearer, unique index. The plaintext exists only on the device (research.md §5) — same hashing posture spec 007 chose for `AlexaOAuthToken` |
| `CreatedAt` | `DateTimeOffset` | |
| `LastSeenAt` | `DateTimeOffset` | Touched on use; supports "refreshed opportunistically" without a fixed expiry |
| `RevokedAt` | `DateTimeOffset?` | Set on sign-out, on "Disconnect Alexa & sign out", and when the account is otherwise invalidated |

**Validation / rules**:

- A bearer token authenticates only if its hash matches a row with `RevokedAt IS NULL`. There is
  deliberately **no `ExpiresAt`** — FR-012 requires the user not be re-authenticated each launch.
- Multiple live tokens per account are permitted (one per device). Adopting a new identity during
  reconciliation revokes only *this device's* token, not every device's.
- Issuing a new token for a `(UserAccountId, DeviceId)` pair that already has a live token revokes
  that prior token first. Without this, every `/link-status/poll` by-identity call — including a
  repeated "Check connection"/"Try again" tap on an already-linked account — minted a fresh,
  non-expiring token with nothing ever revoking the ones it superseded, so repeated polling
  accumulated orphaned live credentials server-side indefinitely (found in review, fixed same PR).
- Plain **"Disconnect Alexa" does NOT revoke the session token** (FR-029: the user stays signed in).
  Only sign-out and the combined action do. This is the single most important distinction in the
  whole disconnect/sign-out design and gets its own test.
- Any `401` from a `/users/me*` call causes the client to wipe its stored token and drop to
  signed-out — the server is authoritative about validity.

## VoiceLinkStatus (existing client model — extended)

`src/FoodManager.Flutter/lib/services/household_repository.dart`. **Extended in place**, never
forked (research.md §7) — this single model is what every list drawer and Settings renders from.

| Field | Status | Notes |
|---|---|---|
| `email` | existing | The connected/signed-in account's email (FR-005 — shown wherever identity is held) |
| `name` | existing | |
| `designatedHouseholdId` | existing | |
| `designatedListName` | existing | Rendered as `"Alexa is using \"B\""` in the drawer |
| `alexaLinked` | existing | |
| `signedIn` | **new** | The app holds a valid session credential. Independent of `alexaLinked` — the two capabilities of one account (FR-001) |
| `designatedListId` | **new** | Needed to answer "is *this* list the voice list?" without a name-match hack |
| `lastFetchedAt` | **new** | Drives the offline affordance |
| `isStale` | **new** | True when the most recent refresh failed; the UI shows last-known state plus "couldn't refresh" and keeps non-Alexa actions live (FR-028, spec 009 posture) |

**Derived drawer state** (FR-024) — a pure function `drawerAlexaState(status, listId, isOwner)`,
unit-testable with no widget, returning exactly one of:

| State | Condition | Drawer shows |
|---|---|---|
| `notConnected` | `!alexaLinked` | "Connect to Alexa" |
| `thisList` | `alexaLinked && designatedListId == listId` | "Alexa connected · {email} — using this list" + "Stop using this list for Alexa" |
| `otherList` | `alexaLinked && designatedListId != null && != listId` | "Alexa is using \"{designatedListName}\"" + "Use this list instead" |
| `noListChosen` | `alexaLinked && designatedListId == null` | "Alexa connected · no list chosen yet" + "Use this list for Alexa" |

The four states are exhaustive and mutually exclusive by construction — there is no fifth branch
and no "unknown" state, which is what makes SC-002 (zero contradictions across views) structural
rather than a matter of careful coding.

## PendingConnectAttempt (new, client-only)

The device-side half of a `ConnectAttempt`, held by `AlexaConnectionService` so the resume-poll can
survive a process death.

| Field | Type | Notes |
|---|---|---|
| `nonce` | `String` | Matches the server row |
| `codeVerifier` | `String` | **Secure storage** — never `JsonStore` |
| `originatingListId` | `String?` | |
| `entryPoint` | `enum {list, settings}` | Also the `entry_point` analytics parameter |
| `startedAt` | `DateTime` | Resume-polling runs on each foreground until `startedAt + 1 hour`, then the attempt is abandoned (`alexa_connect_abandoned{last_stage}`) |
| `lastStage` | `enum` | The furthest stage reached, for the abandonment event |

## AnalyticsConsentState (new, client-only)

Spec Key Entity: **Analytics Consent State**. Two `SettingsService`/`SharedPreferences` keys — no
new store:

| Key | Default | Notes |
|---|---|---|
| `analytics_enabled` | `true` | FR-038/FR-039. Writing it calls `FirebaseAnalytics.setAnalyticsCollectionEnabled`, and `AnalyticsService` short-circuits so no event is even constructed while off |
| `analytics_disclosure_seen` | `false` | Set once the first-run one-line notice is acknowledged with "Got it" |

Per-device, never synced, never sent as an event parameter.

## Entity relationship summary

```text
UserAccount (1) ──0..n──> AppSessionToken      (one live token per device; revoked on sign-out only)
UserAccount (1) ──0..n──> ConnectAttempt       (bound at completion; historical rows inert)
UserAccount (1) ──0..1──> AlexaOAuthToken      (spec 007, unchanged — "replaced, not duplicated")
UserAccount (1) ──0..1──> Household            (DesignatedHouseholdId — spec 007, unchanged)

ConnectAttempt (1) ──0..1──> AppSessionToken   (minted when the attempt is consumed)
```

Reading it back as the spec's promise: one `UserAccount` carries *both* capabilities — "signed in"
is `AppSessionToken`, "Alexa connected" is `AlexaOAuthToken` — and they are two columns' worth of
state on one identity, never two accounts (FR-001).
