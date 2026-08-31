# Contract: App Session Token Auth (`UserAccountsController`, extended)

Spec 007 authenticated every `/users/me*` call with a fresh Google ID token obtained from
`google_sign_in` — which is precisely what forced an in-app sign-in onto the critical path. This
feature **adds** an opaque bearer credential; it does **not** remove the ID-token path, which the
fallback wizard (research.md §6) and any future in-app sign-in still need.

## Authentication precedence

Every `/users/me*` endpoint accepts either, checked in this order:

1. `Authorization: Bearer {app session token}` — hashed (SHA-256) and looked up in
   `AppSessionToken`; valid iff `RevokedAt IS NULL`. `LastSeenAt` is touched on use.
2. `googleIdToken` (body field or query parameter, exactly as today) — validated via the existing
   `IGoogleIdentityService`.

Neither present, or both invalid → `401` (RFC 7807 problem, matching the existing shape). A `401`
on the bearer path is the client's signal to wipe its stored token and drop to signed-out — the
server is authoritative about validity (FR-012).

**Backwards compatibility**: no existing request shape changes. Spec 007's callers keep working
verbatim; the bearer header is purely additive. This is the "extend, do not fork" rule applied at
the wire level.

## `GET /users/me` — extended response

```json
{
  "email": "user@example.com",
  "name": "User Name",
  "designatedHouseholdId": "…",
  "designatedListName": "Groceries",
  "designatedListId": "…",
  "alexaLinked": true,
  "signedIn": true
}
```

`designatedListId` and `signedIn` are **new**. `designatedListId` lets the drawer answer "is *this*
list the voice list?" by id rather than by name comparison. `signedIn` reports whether the caller
authenticated with a live session credential — making "signed in" and "Alexa connected" two
independently readable capabilities of one account (FR-001), which is what the Settings page renders
as two separate status lines.

All other fields are unchanged from spec 007's `UserStatusResponse`. This is the single payload
`HouseholdRepository.fetchVoiceLinkStatus` reads and every view derives from (FR-023).

## Unchanged endpoints, new auth

`POST /users/me/voice-list`, `DELETE /users/me/alexa-link`, and `DELETE /users/me/voice-list`
keep their existing request/response shapes and semantics (including spec 007's owner-only rule and
the promote-to-server-authoritative behaviour) and simply gain the bearer path.

## New: `POST /users/me/sign-out`

Revokes the calling device's `AppSessionToken` (only that row — other devices keep theirs).

**Guard (FR-030)**: if the account currently has an active `AlexaOAuthToken`, the request is
refused with `409 { "error": "alexa_connected" }` unless `?disconnectAlexa=true` is passed, in
which case the Alexa link is revoked and the voice-list designation cleared in the same operation —
the combined "Disconnect Alexa & sign out". The client surfaces the combined action rather than the
error; the server-side refusal exists so the invariant holds even if a client forgets.

The account row and its preferences are **retained** so re-signing-in restores them (FR-031).

## The distinction that matters

| Action | `AlexaOAuthToken` | `DesignatedHouseholdId` | `AppSessionToken` | `UserAccount` |
|---|---|---|---|---|
| Disconnect Alexa | revoked | cleared | **kept** | kept |
| Stop using this list | kept | cleared | kept | kept |
| Sign out (not connected) | n/a | kept | revoked (this device) | kept |
| Sign out while connected | refused → offer combined | — | — | — |
| Disconnect Alexa & sign out | revoked | cleared | revoked (this device) | kept |

Row 1's "kept" in the session-token column is the whole of FR-029 and SC-006: disconnecting Alexa
never signs the user out. It gets a dedicated test.
