# Data model — 030 Multi-provider sign-in and identity

Server-side only. The client stores no new user data: it keeps the app session token in `SessionTokenStore` (secure storage, existing) and a small cached `SignedInAccount {email?, name?, methods[]}` in `JsonStore` for display while offline.

## UserAccount (existing, `FoodManager.Shared/Models/UserAccount.cs`)

| Field | Change |
|---|---|
| `Id` | unchanged |
| `GoogleSubject` | **kept, readable**. Written only when an account is first created by Google sign-in, or copied to a merge target that has none. Removed in a later release (spec Open question 4). Non-Google accounts store `null` (SQLite's unique index allows many NULLs; DynamoDB omits the attribute, so no GSI3 entry). |
| `Email`, `Name` | display only, refreshed from the method used to sign in; never used for matching (FR-011) |
| `DesignatedHouseholdId`, `CreatedAt` | unchanged |

## SignInMethod (new)

| Field | Type | Rules |
|---|---|---|
| `Provider` | `google` \| `microsoft` \| `amazon` \| `email` | lower-case constant |
| `Subject` | string | Google `sub`; Microsoft ID-token `sub`; Amazon `user_id`; email = trimmed, lower-cased address |
| `UserAccountId` | Guid | the owning account |
| `Email` | string? | the address the provider showed (for `email`, the address itself); null if withheld |
| `AddedAt` | DateTimeOffset | |

- Unique on `(Provider, Subject)`: one method → at most one account.
- An account has ≥ 1 methods while it exists; removing the last is refused (FR-019).
- Deleted with the account (FR-020) and on per-method removal (deleting the row deletes its `Email`).

Storage:
- **DynamoDB**: `PK=SIGNIN#{provider}#{subject}`, `SK=META` (lookup) and `PK=USER#{accountId}`, `SK=SIGNIN#{provider}#{subject}` (listing), both written/deleted in one transaction. For `email`, `{subject}` in the key is `sha256(normalisedEmail)` hex so addresses are not in key names; the address lives only in the `Email` attribute.
- **SQLite**: table `SignInMethod`, unique index `(Provider, Subject)`, index `UserAccountId`. `Subject` for `email` is likewise the hash.

### Migration (FR-002)

1. Lazy: `GetOrCreateBySignInAsync("google", sub, …)` and `ListSignInMethodsAsync(accountId)` fall back to `UserAccount.GoogleSubject` and write the missing `google` row (conditional, idempotent).
2. Backfill: `tools/backfill-sign-in-methods` writes a `google` row for every account with a non-empty `GoogleSubject`. Maintainer-run against dev then prod after deploy; re-runnable.
3. SQLite schema: `CreateTableAsync<SignInMethod>()` on startup (existing pattern). `UserAccount.GoogleSubject` becomes `string?`; non-Google accounts store `null`, which the existing unique index permits many times.

## EmailCode (new)

| Field | Rules |
|---|---|
| `EmailHash` | sha256 of normalised address (key) |
| `CodeHmac` | HMAC-SHA256(secret, `normalisedEmail|code`) |
| `RequestId` | last client request id; same id within expiry → no resend |
| `ExpiresAt` / `ExpiresAtEpoch` | now + 10 min; DynamoDB TTL |
| `Attempts` | 0–5; at 5 the code is dead |
| `Used` | true after a successful verify (single use) |
| `SentAt` | for the 60 s resend cooldown |

DynamoDB `PK=EMAILCODE#{emailHash}`, `SK=META` (one live code per address; a new send overwrites). SQLite table `EmailCode`.

State: `sent → used` | `sent → dead (5 attempts)` | `sent → expired`. A new send replaces any prior state.

## RateCounter (new)

`PK=RATE#EMAIL#{emailHash}#{yyyyMMddHH}` / `RATE#IP#{ipHash}#{yyyyMMddHH}`, `SK=META`, `Count` (atomic `ADD`), TTL 2 h. SQLite table `RateCounter(Key, Count, ExpiresAt)`. Limits: 5 per address-hour, 20 per IP-hour.

## WebAuthHandoff (new)

One-time code that carries a completed server-side Microsoft/Amazon sign-in to the app.

| Field | Rules |
|---|---|
| `HandoffHash` | sha256 of the 256-bit handoff value (key) |
| `Provider`, `Subject`, `Email?`, `Name?` | the verified identity |
| `CodeChallenge` | PKCE S256 challenge from `/auth/web/{provider}/start` |
| `ExpiresAt` | now + 2 min, TTL |

Consumed once by `POST /auth/handoff` or `POST /users/me/sign-in-methods/web` with the matching `code_verifier`.

`WebAuthState` (the OAuth `state` round trip for `/auth/web/{provider}/start` → callback) reuses `IPendingAuthorizationRepository`'s pattern: `{purpose: app|alexa, codeChallenge?, alexaCorrelationId?}`, 10 min TTL.

## MergeTicket (new)

| Field | Rules |
|---|---|
| `TicketHash` | sha256 of 256-bit ticket (key) |
| `TargetAccountId` | the signed-in (current) account |
| `SourceAccountId` | the account the just-proved method belongs to |
| `ExpiresAt` | now + 10 min, TTL; single use |

## AppSessionToken (existing)

No schema change. New repository method `ReassignAccountAsync(fromAccountId, toAccountId)` used by merge (DynamoDB: query GSI4 for the source, update `UserAccountId` on each row).

## AlexaOAuthToken (existing)

No schema change. New `ReassignAccountAsync(from, to)` used by merge when the target has no active link; otherwise merge calls the existing `DeleteAllForAccountAsync(source)`.

## Membership (existing)

Key for an account's voice-list membership: `google:{GoogleSubject}` when set (unchanged for all existing rows), else `account:{UserAccountId}`. Merge re-keys the source's memberships to the target's key (`IMembershipRepository.RekeyAsync(oldKey, newKey)`).
