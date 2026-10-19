# API Contract: claim the account's voice list for this device (US5)

`POST /users/me/voice-list/claim`

Authenticated exactly like the other `/users/me` calls: `Authorization: Bearer <app session token>` (or, for an install that has no token yet, `googleIdToken` as `POST /users/me/voice-list` accepts).

**Request**
```json
{ "deviceId": "49efb2f4-d9ef-4e49-b165-5b0c7f5acab4" }
```

**Behaviour**
- Looks at the caller's own `DesignatedHouseholdId`. The caller cannot name a household.
- Adds `deviceId` as a member of that household if it is not one already.
- Makes `deviceId` the household's owner (so changing the voice list, sharing and deleting work from this phone).
- Ensures the account's own membership exists (as designation does).
- Safe to repeat: a second call changes nothing and returns the same body.
- Does not change the account's designation, Alexa tokens or any item.

**Responses**
| Status | When | Body |
|---|---|---|
| 200 | claimed (or already this device's) | same shape as `POST /invites/{code}/redeem`: `{ householdId, name, ownerDeviceId, items[], categories[] }` |
| 400 | `deviceId` missing | problem details |
| 401 | no or bad credential | problem details |
| 404 | account has no voice list (`reason: "no_voice_list"`) or its household no longer exists | problem details |

**Client**: builds a local list from the 200 body with the code path join-by-invite uses; shows "Couldn't bring it here yet. Check your connection and try again." for connectivity failures and keeps the notice.
