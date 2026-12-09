# Pipeline — #123 Items added by voice through Alexa often land in Uncategorised

<!-- Rendered by feature-factory from PIPELINE.state.json. Do not edit by hand. -->

| | |
|---|---|
| **Stage** | pr |
| **State** | WAITING for you to merge |
| **Why** | — |
| **Next** | Review and merge PR #128, then run `/feature-factory 123` |
| **Device-test lock** | not held |
| **Links** | [issue #123](https://github.com/humpopGaming/food-manager/issues/123) · [PR #128](https://github.com/humpopGaming/food-manager/pull/128) |

## Gate decisions

None yet.

## Fix loop

| Finding | Source | Triage | Rounds |
|---|---|---|---|
| A voice Item can now be auto-assigned a custom Category (or a seeded one another member has deleted) and sent to the server, and since joining never imports Categories and _groupedItems only renders locally known Category ids, the Item disappears from other members' unchecked list (typed Items already behave this way, but voice Items previously stayed on server-seeded ids). | code-quality | fix-now | 1 |
| _categoriseVoiceItems PUTs the full Item snapshot taken before the (possibly multi-second cold-model) categorisation, or later from the outbox, so an unprompted background write can revert another member's or Alexa's newer quantity/purchased/name change, or recreate a deleted Item through UpdateItem's upsert path. | code-quality | fix-now | 1 |
| reconcile now awaits categorisation and a whole-outbox flush() (10s timeouts per request step) before returning, so on a slow connection or cold model the page does not reload the freshly saved server Items until those finish and keeps showing, and letting the user act on, a stale in-memory list. | code-quality | fix-now | 1 |
| The new background caller can overlap a typed add on first use, and AiCategorizationService sets _cachedCategoryKey before awaiting _recomputeLabelResolution, so the second caller can match with no seed-dictionary neighbours and leave an Item such as eggs Uncategorised or misfiled. | code-quality | false-positive | 1 |
| The test plan in fix.md requires Flutter tests that a correction beats the seed dictionary and a custom Category can be chosen, but the new tests stub categoriseVoiceItem and nothing exercises the AppServices closure that wires it to AiCategorizationService and CategoryRepository. | code-quality | fix-now | 1 |
| The Alexa skill description still says voice-added or changed Items appear right away already sorted into the matching Category, but they are now Uncategorised until a phone opens and syncs that list. | code-quality | fix-now | 1 |
| The syncListWithServer doc comment still describes flush as running first and reconcile as only overwriting local state, but reconcile now also categorises voice Items, writes them back and calls flush itself. | code-quality | fix-now | 1 |
| CLAUDE.md now says the server never categorises, yet its FoodManager.Shared bullet still lists IAiCategorizationService/EmbeddingCategorizationService as services consumed by FoodManager.Api. | code-quality | fix-now | 1 |
| CategoriseItem calls UpdateAsync without catching KeyNotFoundException, so a delete landing after the read returns a 500 that trips the alarm and is retried. | final-review | fix-now | 2 |
| onCategorised runs only after every waiting Item has gone through the model, so a user edit in that window saves the old Uncategorised copy and undoes the filing. | final-review | fix-now | 2 |
| Drag-reorder uses the raw categoryId of an Item shown under Uncategorised, moving the dragged Item into a Category this phone does not have. | final-review | fix-now | 2 |
| The new category endpoint and shopping-item-categorise outbox type are missing from the household sync contract. | final-review | fix-now | 2 |

## Timeline

### 2026-12-08 22:17 UTC — code · started

Bug-fix run started on issue #123: Items added by voice through Alexa often land in Uncategorised

### 2026-12-08 22:27 UTC — code · step

server and app fix done; unit tests added; household_sync_test extended

### 2026-12-08 22:27 UTC — code · done

code complete

### 2026-12-08 22:33 UTC — verify · blocked

the device-test lock is held by #82 (held by #82 since 2026-10-11 22:46 UTC — STALE, see /feature-factory unlock)

### 2026-12-08 22:49 UTC — verify · unblocked

Block cleared

### 2026-12-08 23:01 UTC — verify · step

Full device suite (pre-merge): pass — 8 suites, 11.9 min

### 2026-12-08 23:01 UTC — verify · step

all unit and 8/8 device suites passed

```text
dotnet test: 859 passed. flutter test: 1678 passed (two voice-list-gap dialog tests failed once and passed on rerun: #125, #126).
Device suites against the branch API run locally: 8/8 passed, including household_sync_test with the new voice step (eggs filed to Dairy and sent back) and categorization_accuracy_test.

```

### 2026-12-08 23:01 UTC — verify · done

verify complete

### 2026-12-08 23:02 UTC — review · started

Fix round 1 of 3

### 2026-12-08 23:10 UTC — review · step

Round 1: 8 code-quality, 0 security, 0 tests

### 2026-12-08 23:10 UTC — review · done

review complete

### 2026-12-08 23:11 UTC — fix · started

Fix round 2 of 3

### 2026-12-08 23:23 UTC — fix · step

Full device suite (pre-merge): pass — 8 suites, 11.4 min

### 2026-12-08 23:30 UTC — fix · started

Fix round 3 of 3

### 2026-12-08 23:47 UTC — fix · step

Full device suite (pre-merge): pass — 8 suites, 13.5 min

### 2026-12-08 23:49 UTC — fix · done

fix complete

### 2026-12-08 23:50 UTC — pr · done

pr complete
