# Contract: Interaction Model + `AlexaController` Behavior Change

`POST /api/alexa` request/response envelope is unchanged (still Alexa's standard skill
request shape via `Alexa.NET`, handled by both `FoodManager.Api`'s controller route and
`FoodManager.AlexaLambda`'s direct invocation). What changes: the interaction model's
utterance samples/slot values, a new intent, and confirmation wording.

## Interaction model changes (`interactionModels/custom/en-GB.json`, and `en-US.json` only
if FR-007's locale diagnosis is confirmed)

### Carrier-phrase samples (FR-003) — applies to `AddItemIntent`, `EditItemIntent`, `DeleteItemIntent`

Each item-bearing intent's `samples` array gains trailing-carrier variants in addition to
the existing bare forms (bare forms are kept — some users will still say them):

- `AddItemIntent`: `"add {item} to my shopping list"`, `"add {item} to the list"`,
  `"put {item} on the list"`, `"add {quantity} {item} to my list"`,
  `"add {quantity} {unit} of {item} to my list"` (plus existing bare samples).
- `EditItemIntent`: `"change {item} to {quantity} on my list"`,
  `"update {item} to {quantity} on the list"`,
  `"change {item} to {newItem} on my list"` (plus existing bare samples).
- `DeleteItemIntent`: `"remove {item} from my shopping list"`,
  `"delete {item} from the list"`, `"take {item} off my list"` (plus existing bare
  samples).

### Expanded `ItemName` slot values (FR-004)

Add representative values beyond the current 19 singular-noun set: plurals (`onions`,
`tomatoes` already present; add e.g. `apples`… already present — extend with common
household items not yet listed: `washing up liquid`, `toilet roll`, `bin bags`, `soap`,
`kitchen roll`), so the slot's statistical model has broader coverage. Values remain
**samples**, not an enum — the slot still accepts arbitrary spoken text (unchanged
`ItemName` custom-slot semantics), this only improves recognition accuracy.

### New list-query intent (FR-005)

```json
{
  "name": "ListQueryIntent",
  "samples": [
    "what's on my list",
    "what's on my shopping list",
    "read my list",
    "read my shopping list",
    "what do I need to buy",
    "what's on the list"
  ]
}
```

No slots — it always reads back the caller's designated household's current list.

## `AlexaController` changes

### New `ListQueryIntent` branch

Added to the existing `intentRequest.Intent.Name switch` in `Post`, after the
household/list-designation resolution that already runs for every intent (so the existing
"unlinked" / "linked, no list" responses are inherited for free — edge case in spec.md):

- `repository.GetAllAsync()` (same call `HandleEditItemAsync`/`HandleDeleteItemAsync`
  already use).
- Empty list → `Ok(BuildSpeechResponse("Your shopping list is empty."))` (SC-004,
  Edge Case).
- Non-empty → speak item names (+ quantity when set), **capped for speech** — read at most
  the first N items (N chosen during implementation, e.g. 10) then append
  `"…and {count} more."` if the list is longer (Edge Case: "very long list").
- Grouping by category is explicitly "sensibly" per Acceptance Scenario 1, not mandated —
  simplest implementation (flat list, capped) satisfies the scenario; category grouping is
  an option, not a requirement (YAGNI: don't add it unless a flat cap reads badly in the
  live test).

### Confirmation wording changes (FR-006)

All three of `HandleAddItemAsync`/`HandleEditItemAsync`/`HandleDeleteItemAsync` change from
a fixed sentence to one that speaks the resolved slot value(s):

- Add: `"Added {itemName}."` when no quantity, `"Added {quantity} {itemName}."` when a
  quantity was supplied (matches SC-003's example, "Added 2 milk").
- Edit: speak the resolved new name/quantity, e.g. `"Updated {oldName} — now {quantity}
  {newName}."` (exact phrasing decided during implementation; must name what changed, not
  a fixed placeholder).
- Delete: `"Removed {itemName}."`

### `AMAZON.FallbackIntent` handling (Edge Case)

Currently falls into the `_ => "Sorry, I didn't understand..."` default branch of the
switch — already gives a short retry hint and never falls through to Amazon's native list
(that fallback only happens when the skill isn't invoked at all, which is FR-001/FR-002's
concern, not this branch's). Confirm during implementation that the existing default-case
wording satisfies "gives a short 'try add milk' hint" (Edge Case) — reword only if needed
for wording match, no structural change required.

## Non-goals (unchanged from spec's Out of Scope)

No change to account linking/OAuth, household/designation model, multi-list targeting, or
a move toward `AMAZON.SearchQuery`/dialog model for freeform item names.
