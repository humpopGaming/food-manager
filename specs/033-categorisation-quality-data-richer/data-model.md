# Data model — 033 Categorisation quality data

## Client (device only)

### CategorisationSuggestion (new, optional field `suggestion` on ShoppingItem)

| Field | Type | Notes |
|---|---|---|
| categoryKey | string | Category key of the suggestion (`uncategorised` for not sure) |
| nearestKey | string? | For not sure: key of the best Category below threshold |
| similarity | double | raw top cosine (rounded only when sent) |
| margin | double | normalised top-two score margin, 0–1: 1 when only one Category voted (no runner-up), 0 for a tie or no candidates |
| source | enum `correction` \| `seed` \| `category_name` \| `none` | winning source |
| exactSeedMatch | bool | |
| modelSha, seedSha | string(12) | from the seed asset |
| addPath | enum `typed` \| `voice_sync` | |
| addedAt | DateTime (UTC) | |
| state | enum `pending` \| `resolved` \| `moved` \| `notSure` \| `filed` \| `unfiled` | see transitions |

State transitions:

```
categorised:  pending --(move < 2 min)--> moved          [outcome corrected; shared name `corrected`]
              pending --(window expires / startup sweep)--> resolved [outcome accepted]
              resolved --(first move)--> moved           [late_correction; shared name `corrected`]
uncategorised: notSure (outcome not_sure at add)
              notSure --(first filing)--> filed          [late_correction from uncategorised; shared name `not_sure_filed`]
              notSure --(strike-through or delete while Uncategorised)--> unfiled [shared name `unfiled`]
moved / filed / unfiled: terminal, nothing further recorded
```

Older Items have no `suggestion` → nothing is recorded for them. Deleting a Category (Items moved to Uncategorised by the app) is not a move by the user and changes no state.

### Settings

- `shareCategorisationNames: bool`, default `false`, independent of `analyticsEnabled`.

### Outbox record types (in the shared outbox)

- `categorisation-outcome` — payload per `contracts/categorisation-outcome-event.md`.
- `categorisation-shared-name` — payload per `contracts/shared-names-api.md`.
Telemetry types share a cap of 50 records; oldest evicted first.

## Server

### CategorisationOutcomeRecord

`id (guid)`, `day (yyyy-MM-dd UTC)`, `receivedAt`, `expiresAtEpoch`, and the payload fields from the contract (closed sets validated). No address, no hash.

### SharedNameRecord

`id`, `day`, `receivedAt` (the UTC day only, no time of day), `expiresAtEpoch (= start of that day + 90 d)`, `senderHash (16 hex)`, `name (1–80 chars, safety-validated)`, `outcome (corrected|not_sure_filed|unfiled)`, `fromKey`, `toKey?`, `similarity`, `source`, `exactSeedMatch`, `modelSha`, `seedSha`, `addPath`, `appVersion`.

### DailySalt

`day`, `salt (32 random bytes, base64)`, `expiresAtEpoch (= end of day + 1 day)`.

### SenderDayCounter

`day`, `senderHash`, `count`, `expiresAtEpoch`.

### DynamoDB layout (table `ddb-foodmgr-catquality-<env>-euw1`, PK/SK strings, TTL `ExpiresAtEpoch`)

| Item | PK | SK |
|---|---|---|
| Outcome | `OUTCOME#<day>` | `<receivedAt ISO>#<id>` |
| Shared name | `NAME#<day>` | `<day>#<id>` |
| Salt | `SALT#<day>` | `SALT` |
| Counter | `CAP#<day>` | `<senderHash>` |

The report queries one partition per day per kind (no scans). Day partitions are small at this scale.

### JSON store (local dev)

`App_Data/categorisation-quality.json` with the same four collections; expired rows pruned on each write.

## Validation rules (server and client)

- `name`: string, after cleaning 1–80 UTF-16 code units, not trimmed-empty, and no hidden characters, judged by Unicode category: control (Cc), format (Cf: zero-width and bidi controls, soft hyphen, tags), line and paragraph separators (Zl, Zp), unpaired surrogates (Cs), and all of U+E0000–U+E007F. One exception: a zero-width joiner or non-joiner (U+200D, U+200C) stays when it sits between two visible non-ASCII characters (emoji families, Persian and Indic words). Emoji flags spelt with tag characters lose their tags.
- keys: one of the 11 Category keys (`custom` included); `toKey` required for `corrected`/`not_sure_filed`, absent for `unfiled`.
- `similarity`, `margin`: number 0–1 in steps of 0.05.
- `modelSha`, `seedSha`: `^[0-9a-f]{12}$`, or the literal `unknown` (the model or seed dictionary did not load). `appVersion`: `^[0-9A-Za-z.+-]{1,32}$`.
- Unknown properties → reject (400), so no identifier can be smuggled in.
