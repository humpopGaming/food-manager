# Bug: Items added by voice through Alexa often land in Uncategorised

Issue #123, approved by the maintainer for a direct fix — no spec stage, because
the triage comment below already has the confirmed repro and root cause (file/line). Fix that
cause with a test-first regression test; do not weaken, skip or delete a test to make it pass.
If the triage turns out to be wrong once you dig in, say so in a block (`ff block`), don't
silently fix something else instead.

## Issue body

Items added by voice through Alexa often land in Uncategorised.

**Seen:** "eggs" on prod, build 1541, version 0.1.047.

**Expected:** a voice-added Item gets the same Category it would get if typed in the app. The Alexa skill description promises this.

**Actual:** many everyday Items (eggs, rice, pasta, flour, sugar) stay Uncategorised, and some are filed in the wrong Category.

## Triage findings
<!-- bug-triage:findings -->
## Triage: voice-added Items are categorised by a server keyword placeholder, and the phone never re-categorises them

**Confirmed:** code-read, plus the server categoriser run locally. No emulator, no prod access. The relevant files are unchanged between `v0.1.047+1541` and `main`.

### Root cause
1. `src/FoodManager.AlexaLambda/Function.cs:48` (and `src/FoodManager.Api/Program.cs:107`) use `MockAiCategorizationService`: a substring match against `Data/seed/category-rules.json`. It has no egg keyword, so `AlexaController.CreateItemAsync` (`AlexaController.cs:203-215`) falls back to Uncategorised. The rules file is present in a local publish of the Alexa Lambda, so this is not a packaging fault.
2. The app keeps the server's Category. `HouseholdSyncService.reconcile` (`household_sync_service.dart:186-189`) replaces the local Items with the server's, and nothing runs `AiCategorizationService` over synced Items. The on-device model never sees a voice Item.

Server categoriser output:

| Spoken | Server result |
|---|---|
| eggs, rice, pasta, flour, sugar, eggplant, grapefruit | Uncategorised |
| hamster food | Meat & Fish (matches "ham") |
| butternut squash, peanut butter | Dairy (matches "butter") |
| chocolate milk | Snacks |

The on-device seed dictionary does hold "eggs" (label `dairy`), so a typed "eggs" should land in Dairy. That was not run on a device.

### Also affected (part of the same fix)
- **"Change" overwrites the user's Category.** `AlexaController.cs:140-153` re-runs the keyword matcher even when only the quantity changes. "Change eggs to 12" moves eggs back to Uncategorised after the user filed them in Dairy. `GoogleController.cs:89-101` does the same.
- **Custom and renamed Categories can't be chosen.** The server matches by Category *name* (`GetByNameAsync`), against a copy of the Categories taken when the list was first shared; later Category changes never reach the server.
- **Writing a Category back drops fields.** `HouseholdItemsController.UpdateItem` (lines 107-124) builds a new `ShoppingItem` without `Source` or `CreatedAt`, so any app edit stores `Source = Manual` and a default `CreatedAt`.

### Repro
1. Link Alexa to a voice list (dev skill, "food manager dev").
2. "Alexa, tell food manager dev to add eggs."
3. Open the list in the app. Observed: eggs under Uncategorised. Expected: Dairy.

Without Alexa: `new MockAiCategorizationService().SuggestCategoryAsync("eggs")` returns `Uncategorized`.

### Suggested fix direction
Categorise on the phone, as typed Items are (own Categories and corrections, on-device per the constitution). Don't add keywords one at a time.

1. **Server:** stop guessing. Voice add (Alexa and Google) stores Uncategorised with `Source = Voice`. Change keeps the Category if the name is unchanged; a rename sets Uncategorised and `Source = Voice`. Delete `MockAiCategorizationService` and the rules file.
2. **App:** after reconcile (in `lib/services`, not the page), categorise each Item that is `Source = Voice` and Uncategorised. For a confident match, save it, queue an update and flush, otherwise the next poll overwrites it. Leave unsure Items alone and write nothing. A model failure or being offline must not break sync.
3. **Server:** `UpdateItem` preserves `CreatedAt`. Keep the current reset of `Source` to Manual on an app write: it stops the app re-filing an Item the user has deliberately moved back to Uncategorised.

Then the skill description's "sorted the same way" claim becomes true (once the list has been opened).

### Test plan (test-first)
- **.NET:** Alexa and Google add stores Uncategorised + Voice; quantity-only change keeps the Category; rename resets it; `UpdateItem` preserves `CreatedAt`. Remove `MockAiCategorizationServiceTests`.
- **Flutter unit:** a synced voice "eggs" is filed and an update queued; a correction wins over the seed dictionary; a custom Category can be chosen; typed Items, already-categorised Items and unsure Items are untouched; a second sync queues nothing; offline keeps the local filing queued; an embedder failure leaves sync working and is reported.
- **Emulator (`FoodManager_API35`):** `categorization_accuracy_test` with "eggs" → Dairy added to the fixture, `embedder_parity_test`, `shopping_list_crud_test`, `alexa_voice_list_option_test`. There is no sync suite yet, so add one: run the branch API locally, post an `AddItemIntent` to `api/alexa`, open the list, check the Category on the phone and on the server.
- **After merge:** voice add and quantity change on the dev skill with a real phone.

### Earlier work
A 2026-10-21 spike (90 words, indicative) measured the keyword rules at 39% and the on-device model at 72%, and chose this phone-side direction. It also recorded a pushed branch, `fix/voice-category-by-id`, that is not on `origin` or in the local clone now. Nothing from it is on `main`.

### Open questions for the maintainer
1. **Drop the server guess completely?** Recommended: yes. The cost is that an app build without this fix would show every voice Item as Uncategorised, including ones that work today such as milk. Keeping the guess avoids that, but its wrong guesses would stick and custom Categories would still lose.
2. Voice Items are filed when the app next syncs that list, not the moment they are spoken. Is that acceptable? Recommended: yes (nobody sees the Category before then).
