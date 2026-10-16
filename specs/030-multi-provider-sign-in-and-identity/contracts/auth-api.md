# Contract — sign-in, sign-in methods, merge (new) and link-status (extended)

All new endpoints are additive (spec "Backward compatibility"). JSON bodies, camelCase. Errors use the existing `ProblemDetails` shape plus an `error` code where the client branches on it. `deviceId` is the app's existing local device id (used by `IAppSessionTokenRepository.IssueAsync`).

Common success body for every sign-in (`SignInResponse`):

```json
{ "sessionToken": "<opaque>", "account": { "email": "a@b.com|null", "name": "…|null",
  "methods": [ { "provider": "email", "email": "a@b.com", "addedAt": "…" } ] },
  "created": true }
```

## Sign in (no bearer)

| Method | Path | Body | Result |
|---|---|---|---|
| POST | `/auth/google` | `{idToken, deviceId}` | 200 `SignInResponse`; 401 invalid token |
| POST | `/auth/email/start` | `{email, requestId}` | 202 `{resendAfterSeconds: 60}` (same body for known/unknown address); 400 malformed address; 429 `{error: "rate_limited", retryAfterSeconds}` |
| POST | `/auth/email/verify` | `{email, code, deviceId}` | 200 `SignInResponse`; 400 `{error: "code_mismatch", attemptsLeft}`; 400 `{error: "code_expired"}` (expired, used, dead or none) |
| GET | `/auth/web/{provider}/start` | query `purpose=app&codeChallenge=…` (provider: `microsoft`\|`amazon`) | 302 to the provider; 503 `{error: "provider_unavailable"}` when that provider's client id/secret is not configured (app shows "This sign-in method isn't available right now") |
| GET | `/auth/web/{provider}/callback` | provider's `code`,`state` | purpose=app: 302 `com.humpopgaming.foodmanager.auth://callback?handoff=…` (or `?error=cancelled\|failed`); purpose=alexa: 302 to Amazon with authorization code |
| POST | `/auth/handoff` | `{handoff, codeVerifier, deviceId}` | 200 `SignInResponse`; 400 `{error: "handoff_invalid"}` |

## Sign-in methods (Bearer session token required; 401 otherwise)

| Method | Path | Body | Result |
|---|---|---|---|
| GET | `/users/me/sign-in-methods` | — | 200 `{methods: [...]}` |
| POST | `/users/me/sign-in-methods/google` | `{idToken}` | 201 `{methods}`; 409 merge (below); 200 if already on this account |
| POST | `/users/me/sign-in-methods/email/verify` | `{email, code}` (code from `/auth/email/start`) | 201 / 409 / 400 as above |
| POST | `/users/me/sign-in-methods/web` | `{handoff, codeVerifier}` | 201 / 409 / 400 |
| DELETE | `/users/me/sign-in-methods/{provider}/{methodId}` | — (`methodId` = opaque id from GET) | 204; 409 `{error: "last_method"}`; 404 unknown; 503 `{error: "try_again"}` (store contention, nothing removed, retry) |

409 merge body:

```json
{ "error": "belongs_to_other_account", "mergeTicket": "<opaque, 10 min, single use>",
  "otherAccount": { "email": "…|null", "providers": ["amazon"], "alexaLinked": true, "hasVoiceList": true },
  "currentAccount": { "alexaLinked": false, "hasVoiceList": false } }
```

## Merge (Bearer required)

| Method | Path | Body | Result |
|---|---|---|---|
| POST | `/users/me/merge` | `{mergeTicket}` | 200 `{methods, alexaLinked, designatedHouseholdId}`; 400 `{error: "ticket_invalid"}` (expired, used, or issued to a different current account) |

Rule: keep the current account's Alexa link and voice list when it has them; otherwise take the other account's (spec Open question 3 to confirm).

## Link status (extended, additive)

`POST /link-status/poll` — unchanged when the body has `googleIdToken`. New: when `googleIdToken` is absent and `Authorization: Bearer <session token>` is present, the account comes from the token; response is the same `LinkStatusResponse` (`not_linked` | `linked`, `sessionToken` minted only on the Google path as today; on the bearer path `sessionToken` is null because the caller already has one). No bearer and no `googleIdToken` → 400 as today. A `not_linked` response (either path) also carries `alexaPreviouslyLinked`: true when the account had an Alexa link that was revoked here (Disconnect), so the app tells the user to use "Link Account" in the skill's settings — Alexa still shows the skill as enabled — instead of suggesting a different sign-in (added 2026-10-15).

## Alexa-facing (behaviour change behind an unchanged contract)

`GET /oauth/authorize` — same parameters and validation; on success returns `200 text/html` (method chooser) instead of `302` to Google. Chooser links: `/auth/web/amazon/start?purpose=alexa&pending=…`, `/oauth/google-start?pending=…` (redirect to Google as today, callback `/oauth/google-callback` unchanged), `/auth/web/microsoft/start?purpose=alexa&pending=…`, `/oauth/email?pending=…` (two-step server-rendered form). `/oauth/token` unchanged.

## Development only

`GET /dev/email-codes/latest?email=…` → 200 `{code}` | 404. Registered only when `ASPNETCORE_ENVIRONMENT=Development` and the email sender is `DevCodeSink`. Absent (404 via routing) in every deployed environment; a unit test asserts it is not mapped outside Development.

`POST /dev/email-codes/reset` → 204 | 404. Same guards. Clears every pending code, resend cooldown and rate counter (and the in-memory sink) so the device suite can run repeatedly from one emulator IP; only the local (SQLite) store supports it.

## Configuration

`EmailCode:PerAddressPerHour` (5), `EmailCode:PerIpPerHour` (20), `EmailCode:VerifyPerIpPerHour` (30), `EmailCode:ResendCooldownSeconds` (60), `EmailCode:MaxFailedVerifiesPerSourcePerDay` (15, wrong guesses across all codes of an address from one client IP, or IPv6 /64, so one source can only lock itself out) and `EmailCode:MaxFailedVerifiesPerAddressPerDay` (50, the backstop across every source; a caller with no resolvable IP is held by this one only). At either cap even the right code answers 429 `{error: "rate_limited", retryAfterSeconds, reason: "daily_limit"}` until the UTC day rolls over; clients show "Too many tries. Try again tomorrow, or use another sign-in method." (any other 429 carries `reason: "rate_limit"` and a short wait). Only positive values count (cooldown may be 0); in Development they default to 100000. IPv6 clients are limited per /64. `Network:TrustForwardedFor` (default false) lets the last `X-Forwarded-For` hop stand in for a missing or loopback connection address; with no client address the per-IP limits are skipped. `EmailCode:HmacKey` also keys the Alexa linking-session cookie; without it `/oauth/authorize` answers 503.
