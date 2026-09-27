# Feature Specification: Production Alexa Voice Path

**Feature Branch**: `017-alexa-voice-path`

**Created**: 2026-09-10

**Status**: Draft

**Input**: User description (grilling 2026-09-10, workstream C): "The production Alexa
skill is broken for voice adds. Saying 'Alexa, ask Food Manager to add milk' produces the
confirmation 'I've added milk to your shopping list' but the item lands on Amazon's own
native shopping list, not the Food Manager list — the skill is not handling the request.
Diagnose the production skill (interaction model / endpoint / stage), then do a broader
interaction-model quality pass: carrier-phrase utterances so item names are bounded, the
same fix for edit/delete, expanded item samples, a 'what's on my list' query, and
confirmation wording that speaks the resolved item and quantity."

Full decision rationale: [../PROGRAM-mvp-testability.md](../PROGRAM-mvp-testability.md)
§"017".

## Clarifications

### Session 2026-09-10

- Q: Exact symptom? → A: The spoken confirmation is fine, the item is added — but to
  **Amazon's native shopping list**, not the Food Manager household list. The skill is
  not being invoked; Alexa falls back to its first-party shopping-list feature.
- Q: Has voice add ever worked against the Food Manager list? → A: Only on the **dev**
  skill (where the *"milk my"* slot-capture bug was seen). The owner is now on the
  **live** skill + the internal-testing Play build, where it has likely never worked.
- Q: Skill status? → A: Live skill shows enabled + account-linked (proves OAuth only).
  Alexa app language = English (UK), matching the shipped `en-GB` interaction model.
- Q: Fix scope? → A: (b) — diagnosis + full interaction-model quality pass over
  add/edit/delete + a query intent + confirmation wording.
- Q: Owner authorises device control for the live debug session? → A: Yes (maintainer-run
  per definition of done).

### Session 2026-09-13 (post-diagnosis)

- Q: Diagnosis result? → A: The skill has never been submitted for any distribution —
  no live stage exists at all (`ask smapi ... --stage live` 404s), endpoint/Lambda wiring
  was always correct. See `diagnosis.md`.
- Q: Given that, full public certification or Amazon's Beta Test mechanism? → A: **Beta
  Test** — testers get the real skill (same OAuth linking, same production Lambda) via a
  shareable link/email invite, no human review, up to 90 days. Full public store
  certification is out of scope for getting a volunteer tester cohort running; revisit
  separately if/when a public store listing is wanted.
- Q: Does this change FR-008's "live stage" framing? → A: `deploy/alexa/deploy-skill.ps1`
  targeting `--stage development` turned out to be correct, not a bug — Beta Test builds
  from the development stage. What was actually missing was one-time store-listing setup
  (skill icons, export compliance, testing instructions) only available in the Alexa
  Developer Console UI, now completed manually and documented in `diagnosis.md` (no
  `ask smapi` equivalent exists for icon uploads).

## User Scenarios & Testing *(mandatory)*

### User Story 1 — Voice adds reach the Food Manager list (Priority: P1)

Saying "Alexa, ask Food Manager to add milk" adds "milk" to the user's designated Food
Manager list, and Alexa confirms with the Food Manager skill's own response.

**Independent Test**: On a device signed into the linked Amazon account, with a Food
Manager list designated, say the phrase. The item appears on the Food Manager list (in the
app / via sync) within a few seconds, and Alexa's spoken response is the skill's response,
not Amazon's first-party one. Confirm the item is NOT on Amazon's native shopping list.

**Acceptance Scenarios**:

1. **Given** the live skill is enabled and account-linked and a list is designated,
   **When** the user says "ask Food Manager to add <item>", **Then** the item is added to
   the designated Food Manager household list.
2. **Given** the same, **When** Alexa responds, **Then** the response is the skill's
   confirmation and names the resolved item (and quantity if given), e.g. "Added 2 milk".
3. **Given** the same, **When** the user checks Amazon's native shopping list, **Then**
   the item is not there (the skill handled it, no fallback).
4. **Given** a phrase with a trailing carrier ("add milk to my shopping list"), **When**
   spoken, **Then** the `{item}` slot resolves to "milk", not "milk to my shopping list".

---

### User Story 2 — Edit and delete by voice are equally robust (Priority: P2)

"Change milk to 2" and "remove milk" work with natural trailing phrases and never capture
a run-on item name.

**Acceptance Scenarios**:

1. **Given** "milk" is on the list, **When** the user says "change milk to two on my
   list", **Then** milk's quantity becomes 2 and the item slot is "milk".
2. **Given** "milk" is on the list, **When** the user says "remove milk from my shopping
   list", **Then** milk is removed and the item slot is "milk".
3. **Given** an item that isn't on the list, **When** the user tries to edit/remove it,
   **Then** the skill says it couldn't find that item.

---

### User Story 3 — Ask what's on the list (Priority: P3)

"Alexa, ask Food Manager what's on my list" reads back the current items.

**Acceptance Scenarios**:

1. **Given** a designated list with items, **When** the user asks what's on it, **Then**
   the skill reads back the item names (and quantities), grouped or capped sensibly for
   speech.
2. **Given** an empty list, **When** asked, **Then** the skill says the list is empty.

---

### Edge Cases

- Skill invoked but no list designated → skill prompts the user to designate one in the
  app (existing behaviour, regression-guard).
- Very long list → speech is capped ("…and 12 more") rather than reading 40 items.
- `AMAZON.FallbackIntent` hit → skill gives a short "try 'add milk'" hint, does not fall
  through to Amazon's list.
- Locale is en-US on the device despite en-GB in the app → covered by the diagnosis; if
  confirmed, add an en-US interaction model.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The production ("live") Alexa skill MUST route `AddItemIntent`,
  `EditItemIntent`, `DeleteItemIntent`, and a new list-query intent to the production
  `FoodManager.AlexaLambda` and MUST NOT allow Alexa to fall back to its first-party
  shopping list for these phrases.
- **FR-002**: The diagnosis MUST determine and document which of these is the cause:
  interaction model not deployed to the live stage; endpoint pointing at a stale/dev
  Lambda; prod `AlexaLambda` not deployed or erroring; skill distribution stuck in
  Development stage; or device/account locale mismatch.
- **FR-003**: The interaction model MUST include carrier-phrase utterance samples for all
  item-bearing intents so the `{item}` slot is bounded (e.g. "add {item} to my shopping
  list", "add {item} to the list", "put {item} on the list", plural and quantity/unit
  variants).
- **FR-004**: The `ItemName` slot MUST have an expanded set of representative sample
  values.
- **FR-005**: A list-query intent MUST be added that reads back the designated list's
  items, capped for speech.
- **FR-006**: Skill confirmations MUST speak the resolved slot value(s) — item name and,
  when supplied, quantity — not a fixed placeholder phrase.
- **FR-007**: If the diagnosis confirms a locale mismatch, an `en-US` interaction model
  MUST be added (en-GB copy with US unit spellings) and deployed.
- **FR-008**: The deploy path for the interaction model + skill manifest to the **live**
  stage MUST be documented (or scripted) so this class of "works in dev, not prod" cannot
  silently recur — see `deploy/alexa/deploy-skill.ps1`.
- **FR-009**: No change to the household/designation model or `AlexaController` /
  `AlexaLambda` request handling beyond confirmation wording and the new query intent.

### Key Entities

None. Changes are in `src/FoodManager.Alexa/skill-package/` (interaction model, manifest),
`FoodManager.AlexaLambda` / `AlexaController` (confirmation strings, query intent handler),
and the Alexa deploy scripts.

## Success Criteria *(mandatory)*

- **SC-001**: On the owner's linked device + internal-testing Play build, a voice add
  lands on the Food Manager list and never on Amazon's native list — verified live.
- **SC-002**: "add milk to my shopping list", "change milk to 2 on the list", "remove milk
  from my list" all resolve the item slot to "milk".
- **SC-003**: The confirmation speaks the resolved item and quantity.
- **SC-004**: "what's on my list" reads back the list.
- **SC-005**: The root cause is written up in this spec's folder (a short `diagnosis.md`)
  with the fix applied, and the live-stage deploy path is documented.
- **SC-006**: `dotnet test FoodManager.slnx` green. The Alexa `integration_test/` suite
  runs on the `FoodManager_API35` emulator AND the flow is verified against the real
  Alexa app on a connected device (definition of done items 2–3).

## Out of Scope

- Google Assistant path.
- Rewriting toward Alexa's dialog model / `AMAZON.SearchQuery` for freeform item names.
- Multi-list voice targeting (still one designated list).
- Any change to account linking / OAuth.

## Dependencies & Assumptions

- Owner runs the live device-debug session (agent may drive the device with authorisation;
  final verification is maintainer-run).
- AWS/Terraform steps are maintainer-run (agent is blocked from aws/terraform per repo
  policy) — this spec produces the skill-package + code changes and the documented deploy
  steps; the owner executes the deploy.
- `src/FoodManager.Alexa/skill-package/interactionModels/custom/en-GB.json` is the current
  model; there is no en-US model.

## Execution Notes

Next: `/speckit.plan`. Third workstream. **Task 1 is the live diagnosis** — the fix scope
may narrow or widen based on what it finds. Blocks the tester invite (voice is a headline
feature) but the diagnosis may resolve quickly.
