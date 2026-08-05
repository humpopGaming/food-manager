# Contract: App-Facing User/Voice-List Endpoints (`UserAccountsController`)

Called by the Flutter app itself (not Amazon), authenticated per-request by a fresh Google ID token the app obtains from the `google_sign_in` plugin — no separate app-session token is issued; the server re-validates the ID token on every call the same way `/oauth/google-callback` does (`GoogleIdentityService`). This avoids building a second authentication mechanism for the app-to-API path.

## `POST /users/me/voice-list`

Designates one of the signed-in user's lists as their Alexa voice list (FR-002/FR-003/FR-009 — also used to *change* an existing designation, US5).

**Body**:
```json
{
  "googleIdToken": "…",
  "householdId": "guid, present only if the list is already shared",
  "listName": "string, required only when householdId is absent (never-shared list being promoted)",
  "deviceId": "the app's own local device id — becomes Household.OwnerDeviceId when a new household is created, same as today's share flow",
  "items": "…, same shape as GenerateInviteRequest.Items — only used when creating a new household",
  "categories": "…, same shape as GenerateInviteRequest.Categories — only used when creating a new household"
}
```

**Behavior**:
1. Validate `googleIdToken`; upsert `UserAccount` by subject (US2 Acceptance Scenario 4 already covers "linked with no app visit yet" — this endpoint covers the reverse order, app-first).
2. If `householdId` is absent: create the household exactly as the "new household" branch of `POST /households/invites` does (`IHouseholdRepository.CreateAsync` + `IHouseholdShoppingDataFactory.SeedAsync`), owner = `deviceId`; ensure a `Membership` row for `deviceId` (research.md §7).
3. If `householdId` is present: verify a `Membership` row exists for `deviceId` on that household (i.e., this device is actually a member — mirrors the existing `_memberships.ExistsAsync` check in `HouseholdsController`); reject otherwise (spec Edge Case: only a list's owner may designate it — enforced here by requiring `Household.OwnerDeviceId == deviceId`, not just membership, per the spec's Assumptions).
4. Ensure a `Membership` row exists for `"google:{sub}"` on the resolved household, with `Label` = the user's Google name/email (research.md §6) — create if absent, no-op if already present (idempotent; supports US5's "change list" re-calling this endpoint for a household the account was already a member of, e.g. flipping back).
5. Set `UserAccount.DesignatedHouseholdId` to the resolved household id (overwriting any prior value — US5).
6. `200 { householdId, name }`.

**Failure**: Invalid/expired `googleIdToken` → 401. `householdId` present but caller's `deviceId` isn't the household's owner → 403 (spec Edge Case). `householdId` absent and `listName` missing/blank → 400.

## `DELETE /users/me/alexa-link`

Disconnects the signed-in user's Alexa link (FR-008).

**Body**: `{ "googleIdToken": "…" }`

**Behavior**: Validate token → resolve `UserAccount` → set `RevokedAt = now` on every non-revoked `AlexaOAuthToken` row for that `UserAccountId`. Idempotent (no error if nothing was linked). Does **not** clear `DesignatedHouseholdId` — disconnecting and re-linking (US2 Acceptance Scenario 1 flow again) should immediately resume against the same list without redoing designation, matching SC-005's spirit (no repeated setup for an already-configured account) even though SC-005 itself is about changing lists, not reconnecting.

**Response**: `204 No Content`.

## `DELETE /users/me/voice-list`

Unlinks whichever list is currently designated as the Alexa voice list, without disconnecting the Alexa OAuth link itself (that's `DELETE /users/me/alexa-link`, above). Lets the user go back to "linked, no list yet" (FR-016) instead of forcing a full reconnect.

**Body**: `{ "googleIdToken": "…" }`

**Behavior**: Validate token → resolve `UserAccount` → set `DesignatedHouseholdId = null`. Idempotent (no error if nothing was designated).

**Response**: `204 No Content`.

## `GET /users/me`

Read-only status check, used by `settings_page.dart` to render the "ALEXA" section (signed-in email, whether a list is designated, whether an Alexa account is currently linked).

**Query parameter**: `googleIdToken`.

**Response**: `200 { email, name, designatedHouseholdId, designatedListName, alexaLinked: bool }` (`designatedHouseholdId`/`designatedListName` null if none chosen yet; `alexaLinked` reflects whether a non-revoked, non-expired `AlexaOAuthToken` row exists).
