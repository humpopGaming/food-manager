# Contract: Link Status (`LinkStatusController`)

> **REVISED 2026-09-01.** The client now only calls `POST /link-status/poll` in **by-identity**
> mode (`googleIdToken` in the body, plus optional `originatingListId` + `deviceId` so an owned
> originating list is auto-designated). The nonce/redirect/resume-poll modes, `POST /link-status`
> (attempt creation), the PKCE check and the `409 identity_mismatch` response still exist in the
> code but are no longer exercised — dead code pending removal with the `ConnectAttempt` table.
> See spec.md "Revision 2026-09-01".

The app-facing endpoint that turns a completed Alexa link into *identity + session + designation*.
Deliberately separate from `OAuthController` (which serves Amazon's OAuth contract and must not
evolve casually) — same audience-separation reasoning spec 007 used to split `OAuthController`
from `UserAccountsController`.

## Routes

| Route | Purpose |
|---|---|
| `POST /link-status` | Register a connect attempt (`nonce` + `codeChallenge` + `deviceId` + originating context) — see `app-to-app-linking.md`. |
| `POST /link-status/poll` | Read the outcome of a connect attempt (the three modes below). |

Both take a **JSON body**. The status check is `POST` (not `GET`) with `codeVerifier` and
`googleIdToken` in the body, never the query string: RFC 7636 §4.5 requires the PKCE verifier in
the request body so it is never captured in access logs, a `Referer` header, or browser history.
Since F1 made the verifier mandatory on every nonce call, a single leaked `GET` log line would
carry `nonce` (the OAuth `state`) + `codeVerifier` together — enough to complete the exchange (F5).

## `POST /link-status/poll`

**One endpoint, three call modes.** Mode is selected by which body fields are present. All three
return the same success payload. Body: `{ nonce?, code?, codeVerifier?, googleIdToken? }`.

| Mode | Body fields | Called when |
|---|---|---|
| Redirect-exchange | `nonce`, `codeVerifier` (`code` optional, not validated) | The Android App Link fired and handed the app `code`+`state` |
| Resume-poll | `nonce`, `codeVerifier` | Every app foreground while an attempt is pending (research.md §3) |
| By-identity | `googleIdToken` (no nonce) | The fallback wizard, which has an identity but never had a nonce (research.md §6) |

### Behaviour — redirect-exchange

1. Look up `ConnectAttempt` by `nonce`. Not found → `404 { status: "unknown" }`.
2. `ExpiresAt` passed → `410 { status: "expired" }`. **No connection is ever produced from an
   expired nonce** (FR-016).
3. Verify `S256(codeVerifier) == ConnectAttempt.CodeChallenge`, before consuming the attempt or
   returning `pending`. A missing or mismatched `codeVerifier` → `400 { error: "invalid_grant" }`.
   This is a security event. `codeVerifier` is **required on every nonce-based call** (both modes):
   the nonce travels as the OAuth `state` and in redirect URLs / access logs, so it is not secret
   enough to be the sole factor. Only the originating device persists the verifier, so this does
   not weaken the resume-poll guarantee (SC-003). `code` is not validated against the attempt (the
   attempt never stored it) — it is retained only as a hint for labelling `via`.
4. Resolve the `UserAccount` bound to this attempt (bound by `POST /oauth/token` when Amazon
   redeemed the code — see `app-to-app-linking.md`). Not yet bound → fall through to the
   `pending` response below rather than failing: Amazon's server-to-server token call can land
   marginally after the browser redirect.
5. Atomically consume the attempt (`ConsumedAt IS NULL AND ExpiresAt > now`) and mint an
   `AppSessionToken`. A second call with the same nonce returns the *already-consumed* result
   idempotently rather than minting a second token — this is what makes double-tapping "Connect"
   resolve to exactly one connected state.
6. Apply designation: if `OriginatingListId` is present **and** `OriginatingDeviceId` owns that
   household, designate it (FR-008) and report `voiceListSet: "auto"`. If the list is not owned,
   link but do **not** designate, and set `designationSkipped: "not_owner"` (FR-010). If there is
   no originating list, `voiceListSet: "prompt"` (FR-009).

   If `OriginatingListId` names a list the server has never seen — a **local-only** list — the
   server designates nothing and reports `voiceListSet: "pending_local"`. It deliberately does not
   create the household itself: a `ConnectAttempt` carries no Items or Categories, so the household
   would be created empty and the client would never learn its id, leaving the list unpromoted and
   Alexa writing into a list the user cannot see. The client instead completes designation through
   `POST /users/me/voice-list` (contracts/user-voice-list-api.md), which seeds the new household
   from the list's Items/Categories and returns the household id the client records on the local
   list. FR-008 still holds — the client applies this automatically, with no prompt.

### Behaviour — resume-poll

Identical to the above — including the mandatory `codeVerifier` check (F1) — except that it does
not fail when the attempt is unbound: it returns `pending` so the app keeps polling. The client
sends the verifier it persisted at `startConnect`. This is the mode that makes SC-003 true when the
redirect never arrives.

### Behaviour — by-identity

Validates `googleIdToken` via the existing `IGoogleIdentityService`, resolves the `UserAccount`,
and reports its current link state, minting a session token if an Alexa link is present. No
`ConnectAttempt` is involved. Used by the fallback wizard's "I've enabled it" check (FR-020) and
by the "already linked from the Alexa app directly" edge case.

### Success response — `200`

```json
{
  "status": "linked",
  "email": "user@example.com",
  "name": "User Name",
  "alexaLinked": true,
  "signedIn": true,
  "sessionToken": "base64url-256-bit-opaque",
  "designatedHouseholdId": "…",
  "designatedListName": "Groceries",
  "voiceListSet": "auto",
  "designationSkipped": null,
  "identityChanged": false,
  "previousGoogleSubject": null
}
```

- `sessionToken` is returned **exactly once**, at consumption. Subsequent idempotent reads of the
  same nonce omit it — the app already stored it.
- `identityChanged` is `true` when the completing account's Google subject differs from
  `ConnectAttempt.InitiatingGoogleSubject`. It is the server's contribution to FR-033; the client
  still compares locally, so reconciliation cannot be skipped by a server bug.
- `voiceListSet` ∈ `auto | prompt | pending_local | null`; `designationSkipped` ∈ `not_owner | null`.

### Other responses

| Status | Body | Meaning |
|---|---|---|
| `200` | `{ "status": "pending" }` | Attempt is live and unbound. Keep polling (up to 1 h). |
| `404` | `{ "status": "unknown" }` | No such nonce. |
| `410` | `{ "status": "expired" }` | Past 15 minutes and never bound (FR-016). |
| `400` | `{ "error": "invalid_grant" }` | `codeVerifier` missing or not matching the attempt's PKCE challenge. |
| `401` | RFC 7807 problem | By-identity mode with an invalid/expired `googleIdToken`. |

Non-OAuth failures use the codebase's usual RFC 7807 problem shape; only the PKCE/grant failure
uses the OAuth error shape, since it is part of the authorization-code exchange.

## `GET /alexa/linked` (App Link landing)

The `redirect_uri` registered with Amazon. On a device with Food Manager installed and the App Link
verified, Android intercepts it and the page is never rendered. Otherwise it serves a minimal HTML
page telling the user to reopen Food Manager, which will pick the link up on its next foreground
poll. It **must not** 404 and **must not** leak the `code` **or the `state`/nonce** into any
third-party analytics or logging — the whole query string is kept out of the request log (the
nonce is now a PKCE-paired factor, F1).

## Rate limiting / abuse

Nonces are unguessable 256-bit values and single-consumption, so enumeration is not a practical
attack. No rate limiter is added (YAGNI at single-user scale); the atomic consumption is the
correctness guarantee that matters.

## Residual confused-deputy risk — MUST resolve before `alexaSkillStage=live` (F012-1)

`POST /link-status` (create) and `POST /link-status/poll` (consume) are both **unauthenticated**.
An attacker who obtains a `nonce` + `codeVerifier` pair for an attempt they created can have a
*victim* complete the Amazon linking flow against it and then poll to mint a **session token for
the victim's account**. Two bounds currently contain this:

- **`alexaSkillStage=development`** — only the maintainer's own Amazon account can complete a link
  at all, so there is no arbitrary victim.
- **`OriginatingDeviceId` binding (F012-1)** — `/link-status/poll` now carries `deviceId`
  (`householdRepository.read().deviceId`, sent on both the redirect-exchange and resume-poll
  paths) and `TryConsumeAsync` consumes only when `OriginatingDeviceId` matches. An attacker who
  never had the victim's device cannot redeem the nonce.
- **Bound-window bound (F012-2)** — a bound-but-unconsumed attempt is consumable only while
  `CreatedAt > now − 1h`, not forever.
- **Identity-mismatch rejection (F012-3)** — when the attempt recorded an `InitiatingGoogleSubject`
  and the completing account differs, `/link-status/poll` returns `409 { error: "identity_mismatch" }`
  and mints **no** token.

**Flipping the skill to `live` (T007) requires a real fix**: an *authenticated* poll (bearer or a
fresh Google ID token proving the poller is the initiating identity) or an initiating-identity
proof carried through the attempt, so a shared/guessed `nonce`+`codeVerifier` alone cannot mint a
session for whichever account completes the flow. The `deviceId` binding is a mitigation, not that
fix.
