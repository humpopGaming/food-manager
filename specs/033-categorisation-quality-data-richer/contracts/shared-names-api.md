# Contract: opt-in shared Item names

## `POST /categorisation/shared-names`

Unauthenticated. Own API Gateway route, throttle rate 10 / burst 20 (same as `/events`). Sent only while "Help improve categorisation" is on.

Request body (unknown properties rejected):

```json
{
  "schema": 1,
  "name": "Oat milk 2L",               // safety-cleaned, 1–80 chars, case/digits/words kept
  "outcome": "corrected | not_sure_filed | unfiled",
  "fromKey": "drinks",                 // Category key; "uncategorised" for not_sure_filed/unfiled
  "toKey": "dairy",                    // required for corrected/not_sure_filed; absent for unfiled
  "similarity": 0.55,
  "source": "correction | seed | category_name | none",
  "exactSeedMatch": false,
  "modelSha": "0a1b2c3d4e5f",
  "seedSha": "abcdef012345",
  "addPath": "typed | voice_sync",
  "appVersion": "0.1.020+1230"
}
```

Responses:

| Code | Meaning | Client action |
|---|---|---|
| 201 | stored | ack |
| 400 | invalid (see data-model validation rules) | drop |
| 413 | body over 2 KB | drop |
| 429 (body `{"error":"sender_daily_cap"}`) | per-sender daily cap reached | drop |
| 429 from API Gateway throttle, 5xx | temporary | keep, retry next flush |

Server: computes `senderHash` (D-5) from the resolved client address, never stores or logs the address or the name in logs; stores the record with a 90-day expiry; never interprets `name`.

## Development-only endpoints (404 outside Development)

- `GET /dev/categorisation/export?days=N` → `{ "outcomes": [...], "sharedNames": [...] }` (shared names include `senderHash` and `day`). Used by the device suite and `categorisation-report.ps1 -Env local`.
- `POST /dev/categorisation/seed` → body: a shared-name request plus `senderHash`; stores it as if sent by that sender (device suite scenario 8 needs a second sender).
- `POST /dev/categorisation/reset` → clears all categorisation-quality data, salts and counters, so the device suite is repeatable.
