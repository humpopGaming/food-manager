# Contract: phase 1 Categorisation outcome (GA4 + `/events`)

Sent only while analytics consent is on. Never contains an Item name, a Category name or any identifier.

## GA4

### `categorisation_outcome` (extended; existing parameters keep their meaning)

| Parameter | Values |
|---|---|
| outcome | `accepted` \| `corrected` \| `not_sure` (new value) |
| confidence_bucket | `low` \| `medium` \| `high` (unchanged boundaries; `low` for not_sure) |
| seconds_since_add | int |
| source | `correction` \| `seed` \| `category_name` \| `none` |
| similarity | number, rounded to 0.05 |
| margin | number, rounded to 0.05; 1 = no runner-up Category, 0 = tie or no candidates |
| exact_seed | `'true'` \| `'false'` (string; firebase_analytics rejects bools) |
| model_v, seed_v | 12-hex fingerprints, or `unknown` when the model or seed dictionary did not load |
| add_path | `typed` \| `voice_sync` |
| suggested | Category key |
| chosen | Category key (only for `corrected`) |
| nearest | Category key it fell short of (only for `not_sure`; absent when there were no candidates) |
| categories | `1-5` \| `6-10` \| `11-20` \| `21+` |
| corrections | `0` \| `1-10` \| `11-50` \| `51-200` \| `201+` |

### `late_correction` (new)

Same parameters except `outcome` and `nearest`; plus `from`, `to` (Category keys) and `seconds_since_add`.

GA4 parameter names are at most 40 characters and values at most 100 — all within limits. No custom-dimension registration is required for the report (D-2).

## `/events` record type `categorisation-outcome`

Request (unchanged envelope): `{ "type": "categorisation-outcome", "payload": { ... } }`

```json
{
  "schema": 1,
  "outcome": "accepted | corrected | not_sure | late_correction",
  "source": "correction | seed | category_name | none",
  "similarity": 0.65,
  "margin": 0.2,
  "exactSeedMatch": false,
  "modelSha": "0a1b2c3d4e5f",
  "seedSha": "abcdef012345",
  "addPath": "typed | voice_sync",
  "suggestedKey": "dairy",
  "nearestKey": "bakery",        // not_sure only; absent when there were no candidates
  "fromKey": "dairy",            // corrected / late_correction only
  "toKey": "custom",             // corrected / late_correction only
  "categoriesBucket": "6-10",
  "correctionsBucket": "1-10",
  "secondsSinceAdd": 3600,
  "appVersion": "0.1.020+1230"
}
```

Responses: `201` stored; `400` invalid (unknown property, value outside closed set, missing required) — client drops; `413` too large — client drops; `5xx`/`503`/`429` from throttling — client retries later.

Server behaviour: stored in the categorisation-quality store only. **Never** written to the CloudWatch "logged-event" error line or the error table. Every other `/events` type is unchanged.
