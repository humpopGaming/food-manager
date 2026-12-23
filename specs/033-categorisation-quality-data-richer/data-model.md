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
              pending --(Delete, auto-delete or list Delete)--> resolved [outcome accepted]
              resolved --(first move)--> moved           [late_correction; shared name `corrected`]
uncategorised: notSure (outcome not_sure at add)
              notSure --(first filing)--> filed          [late_correction from uncategorised; shared name `not_sure_filed`]
              notSure --(a Strike-through, a Delete, the auto-delete of collected Items or the Delete of its Shopping List, while Uncategorised)--> unfiled [shared name `unfiled`]
moved / filed / unfiled: terminal, nothing further recorded
undo of a Delete: the Item keeps the settled state, so nothing is recorded again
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

- `name`: string, after cleaning 1–80 UTF-16 code units. The rule says what MAY appear; the app (`SharedNameCleaner`) removes everything else and the server (`CategorisationRecordValidator`) refuses it. Both test suites loop over every code point against `tests/fixtures/shared-name/`.
  1. **Categories**: letters (L*), marks (M*), numbers (N*), punctuation (P*), symbols (S*) and the plain space U+0020. Nothing else: no control, format, private-use or unassigned code point, line or paragraph separator, or unpaired surrogate. Any other space separator (Zs) becomes U+0020 in the app and is refused by the server. The app trims the name; the server refuses one that starts or ends with a space.
  2. **Not invisible**: no character with `Default_Ignorable_Code_Point`, and none of the blanks U+2800, U+1D159, U+13441, U+13442, U+16FE4. .NET lacks the property, so the server lists what it covers in those categories: U+034F, U+115F–1160, U+17B4–17B5, U+180B–180D, U+180F, U+3164, U+FE00–FE0F, U+FFA0, U+E0100–E01EF.
  3. **The only exceptions**, judged on the neighbours left once 1 and 2 are applied, never two in a row except (b) after its own selector: (a) U+200D or U+200C between two letters or marks that are both in U+0600–0DFF, U+0F00–109F or U+1780–18AF; (b) U+200D between two emoji (non-ASCII symbols), the left one optionally followed by its own U+FE0F; (c) U+FE0E or U+FE0F directly after a non-ASCII symbol or U+203C, U+2049, U+2139, U+3030, U+303D, or after 0–9, # or * when U+20E3 comes next.
  4. At least one letter, number, punctuation mark or symbol is left. The app applies the 80 cap and then checks 3 again, so a cut never leaves a dangling joiner or selector.
  Emoji flags spelt with tag characters lose their tags. A text or emoji selector after a symbol is kept even where it does not change the drawing (accepted).
- keys: one of the 11 Category keys (`custom` included); `toKey` required for `corrected`/`not_sure_filed`, absent for `unfiled`.
- `similarity`, `margin`: number 0–1 in steps of 0.05.
- `modelSha`, `seedSha`: `^[0-9a-f]{12}$`, or the literal `unknown` (the model or seed dictionary did not load). `appVersion`: `^[0-9A-Za-z.+-]{1,32}$`.
- Unknown properties → reject (400), so no identifier can be smuggled in.
