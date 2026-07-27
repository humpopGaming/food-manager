# Phase 1 Data Model: Alexa Account Linking

All three new tables live in the existing `households.db` SQLite file (same file as `Household`/`Membership`/`Invite`, via `sqlite-net-pcl`, same lazy `CreateTableAsync<T>()`-on-first-use pattern as `SqliteMembershipRepository`/`SqliteInviteRepository`). No existing table's schema changes.

## UserAccount (new)

A person's persistent signed-in identity, established via Google Sign-In (spec Key Entity: "User Account").

| Field | Type | Notes |
|---|---|---|
| `Id` | `Guid` (PK) | |
| `GoogleSubject` | `string` | Google's stable `sub` claim; unique index — this, not email, is the durable identity key (an email can theoretically be reassigned by Google; `sub` never is) |
| `Email` | `string` | From the verified Google ID token; used for FR-014 members-drawer display and as a `Label` fallback |
| `Name` | `string` | From the verified Google ID token; primary FR-014 display value |
| `DesignatedHouseholdId` | `Guid?` | Null = "linked but no voice list chosen yet" (US2 Acceptance Scenario 4 / FR-015/FR-016). Set by voice-list designation (FR-002/FR-003), changeable (FR-009) |
| `CreatedAt` | `DateTimeOffset` | |

**Validation / rules**:
- `GoogleSubject` unique — a second sign-in with the same Google account resolves to the same `UserAccount` row (upsert-by-subject), never a duplicate.
- `DesignatedHouseholdId`, when non-null, must reference a `Household` the corresponding `Membership` row (§ below) actually belongs to — designation and membership are created together, never independently.

## AuthorizationCode (new)

The short-lived, single-use code minted after a successful Google sign-in on `/oauth/authorize`, redeemed by Amazon's token endpoint call. Mirrors `Invite` structurally.

| Field | Type | Notes |
|---|---|---|
| `Code` | `string` (PK) | 256-bit random, base64url-encoded (research.md §3) |
| `UserAccountId` | `Guid` | |
| `RedirectUri` | `string` | The `redirect_uri` Amazon supplied at `/oauth/authorize`; re-validated at `/oauth/token` per OAuth 2.0 §4.1.3 to prevent code-injection between requests |
| `CreatedAt` | `DateTimeOffset` | |
| `ExpiresAt` | `DateTimeOffset` | `CreatedAt` + 5 minutes |
| `RedeemedAt` | `DateTimeOffset?` | Null until redeemed; redemption is the atomic conditional `UPDATE` from research.md §1/§3 |

**Validation / rules**:
- Redeemable exactly once (`RedeemedAt IS NULL AND ExpiresAt > now`, same atomicity guarantee as `Invite.RedeemAsync`).
- `/oauth/token` MUST reject a code whose stored `RedirectUri` doesn't exactly match the `redirect_uri` parameter on the token request.

## AlexaOAuthToken (new)

The active (or revoked) access/refresh token pair for a linked Alexa account. Spec Key Entity: "Alexa Account Link."

| Field | Type | Notes |
|---|---|---|
| `Id` | `Guid` (PK) | |
| `UserAccountId` | `Guid` | |
| `AccessTokenHash` | `string` | SHA-256 hash, unique index (research.md §4) |
| `RefreshTokenHash` | `string` | SHA-256 hash, unique index |
| `AccessTokenExpiresAt` | `DateTimeOffset` | 1 hour from issuance/refresh |
| `CreatedAt` | `DateTimeOffset` | |
| `RevokedAt` | `DateTimeOffset?` | Set on explicit disconnect (FR-008) or superseded by a new link for the same `UserAccountId` (FR-005) |

**Validation / rules**:
- An incoming Alexa request's Bearer token is valid only if its hash matches a row with `RevokedAt IS NULL AND AccessTokenExpiresAt > now`.
- Re-linking the same `UserAccountId` (FR-005) revokes all prior non-revoked rows for that account before/atomically with inserting the new one — "replaced, not duplicated" per the spec's Key Entities section.
- Refreshing (`grant_type=refresh_token`) rotates the access token (new hash, new expiry) in place on the same row; it does not revoke-and-recreate, since the row's identity (which `UserAccountId` it points to) doesn't change.

## Household, Membership (existing — reused, unchanged schema)

- `Household.OwnerDeviceId` continues to mean exactly what it means today (005/006): the identity that first promoted the list to server-authoritative. For a voice-designated, never-shared list, this is the app's own local `deviceId` — the same value that would have been used had the user shared the list instead (research.md §7).
- A `Membership` row with `DeviceId = "google:{GoogleSubject}"` and `Label = UserAccount.Name` (or `.Email` if `Name` is empty) represents the Google identity's membership in the household `DesignatedHouseholdId` points to (research.md §6). Created alongside designation; not deleted when a user changes their designated list to a *different* household — the old household simply keeps a member who no longer voice-controls it (harmless; matches how existing app membership already has no "leave" semantics tied to any single feature).

## Entity relationship summary

```text
UserAccount (1) ──DesignatedHouseholdId──> Household (0..1)
UserAccount (1) ──"google:{sub}" Membership.DeviceId──> Household (0..1, same one)
UserAccount (1) ──1──> AlexaOAuthToken (0..1 active; historical revoked rows may remain)
UserAccount (1) ──1..n──> AuthorizationCode (historical; each redeemed at most once)
```

A `UserAccount` has at most one *active* `AlexaOAuthToken` at a time (FR-005's "replaced, not duplicated") and at most one `DesignatedHouseholdId` at a time (FR-002's "exactly one list").
