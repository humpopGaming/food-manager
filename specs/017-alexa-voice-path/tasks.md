---

description: "Task list for the production Alexa voice path fix"
---

# Tasks: Production Alexa Voice Path

**Input**: Design documents from `/specs/017-alexa-voice-path/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md (N/A — no entities),
contracts/alexa-interaction-model-and-controller.md, quickstart.md

**Tests**: Included for the xUnit-testable surface (`AlexaController`), per the
constitution's Test-First principle. Interaction-model/skill-package changes and live
verification are not unit-testable — they're covered by the maintainer-run live-device
tasks instead, per the repo's definition of done for changes touching the Alexa/voice path.

**Organization**: Tasks are grouped by user story (P1/P2/P3 from spec.md) so each is
independently testable and deliverable.

**STATUS (2026-09-14) — paused before T010, by owner decision, see
[STATUS.md](./STATUS.md)**: All code/interaction-model/deploy-script work (T001–T009,
T011–T015, T017–T019; T008 N/A) is done, committed, and deployed to the skill's development
stage. The skill passed Certification → Validation with zero errors and showed a live
"Start Test" button (Beta Test eligible). The owner chose to pause **immediately before
clicking Start Test** to redesign the app first, so testers get a more accurate experience
from day one rather than testing against a UI that's about to change. T010/T016/T020/T021
(live verification) and T024 (emulator suite) are blocked on that redesign landing, not on
any remaining Alexa-side work — the voice path itself is ready to test today.

**⚠️ UPDATE (2026-09-27) — merged to `main` and deployed WITHOUT T010/T016/T020/T021.**
`main` was merged into this branch and the full test suites re-confirmed green (T022–T024
done, see below), but the four live-device verification tasks were **explicitly not run** —
the owner (Tony Simpson) made the call to merge/deploy without them, overriding
`CLAUDE.md`'s definition-of-done requirement. This is a recorded, deliberate risk acceptance.
Voice behaviour against the real production skill (add/edit/delete confirmations, list
query, no-list-designated prompt, `AMAZON.FallbackIntent`) remains unverified on a real
device as of this deploy. See [STATUS.md](./STATUS.md) for the full note.

## Path Conventions

Single existing .NET project — no new directories. Paths below are exact, from plan.md's
Project Structure:

- `src/FoodManager.Alexa/skill-package/interactionModels/custom/en-GB.json` (+ `en-US.json`
  conditionally)
- `src/FoodManager.Api/Controllers/AlexaController.cs`
- `src/FoodManager.AlexaLambda/Function.cs` (touched only if diagnosis requires it)
- `deploy/alexa/deploy-skill.ps1`
- `tests/FoodManager.Api.Tests/AlexaControllerTests.cs`
- `specs/017-alexa-voice-path/diagnosis.md` (SC-005)

---

## Phase 1: Setup

**Purpose**: Scaffolding for the diagnosis writeup; no code changes yet.

- [x] T001 Create `specs/017-alexa-voice-path/diagnosis.md` with section headers
  (Symptom, Candidate Causes Checked, Root Cause, Evidence, Fix Applied) ready for Task 1's
  findings (SC-005).

---

## Phase 2: Foundational (Blocking Prerequisite)

**Purpose**: The live diagnosis. Per the spec's own Execution Notes, this is "Task 1" and
must run before the FR-002-specific deploy-path fix (T007 below) is written — the exact
fix depends on what this finds. It does **not** block the interaction-model quality-pass
tasks (carrier phrases, query intent, confirmation wording), which are needed regardless
of the diagnosis outcome (research.md §2–4) and may proceed in parallel.

**⚠️ MAINTAINER-RUN**: requires live Alexa device/app access and `ask`/`aws` CLI calls the
agent is blocked from per repo policy (Dependencies & Assumptions in spec.md).

- [x] T002 Run the live diagnosis per `quickstart.md` §1 (maintainer-run): check
  `ask smapi get-skill-status` for the live skill, compare the live-stage endpoint ARN
  against `lambda-foodmgr-alexa-prod-euw1`, tail CloudWatch logs while speaking "Alexa, ask
  Food Manager to add milk" on the linked device, check device/skill locale. Record the
  confirmed root cause (interaction model not on live stage / stale endpoint / prod Lambda
  erroring / skill stuck in Development distribution / locale mismatch) in
  `specs/017-alexa-voice-path/diagnosis.md` (depends on T001).

**Checkpoint**: Root cause confirmed and documented — the deploy-path fix (T007) and any
locale-specific work (T008) can now be scoped precisely.

---

## Phase 3: User Story 1 — Voice adds reach the Food Manager list (Priority: P1) 🎯 MVP

**Goal**: "Alexa, ask Food Manager to add milk" (with or without a carrier phrase) adds
"milk" to the designated household list, Alexa speaks the skill's own confirmation naming
the resolved item + quantity, and the item never lands on Amazon's native list.

**Independent Test**: Per spec.md's Independent Test for US1 — say the phrase on the
linked device with a list designated; the item appears on the Food Manager list within
seconds via the skill's own confirmation, and is absent from Amazon's native list.

### Tests for User Story 1 ⚠️

- [x] T003 [P] [US1] Add failing xUnit tests in
  `tests/FoodManager.Api.Tests/AlexaControllerTests.cs` for `HandleAddItemAsync`: (a) no
  quantity → response is `"Added milk."`; (b) quantity supplied → response is
  `"Added 2 milk."` (Acceptance Scenario 2 / SC-003). Confirm they fail against current
  wording (`"I've added milk to your shopping list."`).

### Implementation for User Story 1

- [x] T004 [US1] Add carrier-phrase utterance samples to `AddItemIntent` in
  `src/FoodManager.Alexa/skill-package/interactionModels/custom/en-GB.json` per
  `contracts/alexa-interaction-model-and-controller.md` (e.g. "add {item} to my shopping
  list", "add {item} to the list", "put {item} on the list", quantity/unit carrier
  variants) — bounds the `{item}` slot so it resolves to "milk", not "milk to my shopping
  list" (Acceptance Scenario 4, FR-003).
- [x] T005 [US1] Expand the `ItemName` slot's sample values in the same `en-GB.json` per
  research.md §3 / contracts doc (FR-004).
- [x] T006 [US1] Update `HandleAddItemAsync` in
  `src/FoodManager.Api/Controllers/AlexaController.cs` to speak the resolved item name and,
  when supplied, quantity (e.g. `"Added {itemName}."` / `"Added {quantity} {itemName}."`)
  instead of the fixed sentence — makes T003 pass (FR-006).
- [x] T007 [US1] Fix `deploy/alexa/deploy-skill.ps1` per the confirmed root cause from T002
  (FR-002, FR-008): if the stage-deploy gap (research.md §1 — every call hardcoded to
  `--stage development`) is confirmed, add the missing promotion-to-live step (or, if the
  skill's distribution model means `development` already is the effective live stage for
  this skill, add a code comment + a short section in the script's own doc header
  explaining why, so this "works in dev, not prod" class of bug cannot silently recur
  again). If the diagnosis instead points to the endpoint ARN or a Lambda runtime error,
  fix that instead and note it in `diagnosis.md`'s "Fix Applied" section (depends on T002).
  **Turned out to be correct as-is (Beta Test builds from development, no live stage
  exists)** — but two unplanned real bugs were found and fixed during T009's redeploys:
  `update-skill-manifest` was silently wiping the console-set export
  compliance/testing-instructions AND the uploaded skill icons on every redeploy. Both
  fixed at the source (`skill.json` now tracks `isExportCompliant`/`testingInstructions`;
  the script now fetches and preserves the live icon URIs). See diagnosis.md.
- [ ] T008 [US1] **N/A** — T002's diagnosis did not confirm a locale mismatch (device and
  skill locale both en-GB); skipped per the task's own condition. See diagnosis.md.
- [x] T009 [US1] **Maintainer-run**: redeploy the prod skill
  (`./deploy/alexa/deploy-skill.ps1 -Env prod`) with the T004–T008 changes (depends on
  T004, T005, T006, T007, T008).
- [ ] T010 [US1] **Maintainer-run**: verify Acceptance Scenarios 1–4 live on the linked
  device + internal-testing Play build per `quickstart.md` §3 — voice add reaches the Food
  Manager list, confirmation names the item/quantity, item absent from Amazon's native
  list, carrier-phrase item resolution is bounded (SC-001, SC-002, SC-003; depends on T009).
  **NOT RUN — explicitly skipped by owner decision 2026-09-27**, merged/deployed without it.

**Checkpoint**: User Story 1 fully functional and independently verified live — this alone
unblocks the tester invite dependency on the voice path (per PROGRAM-mvp-testability.md).

---

## Phase 4: User Story 2 — Edit and delete by voice are equally robust (Priority: P2)

**Goal**: "Change milk to 2 on my list" and "remove milk from my shopping list" resolve
the `{item}` slot to "milk" (never a run-on phrase), and the skill reports "couldn't find"
for an item that isn't on the list.

**Independent Test**: With "milk" on the list, speak each edit/delete carrier phrase and
confirm the resolved item slot and outcome; then try editing/deleting an absent item and
confirm the not-found response.

### Tests for User Story 2 ⚠️

- [x] T011 [P] [US2] Add failing xUnit tests in
  `tests/FoodManager.Api.Tests/AlexaControllerTests.cs` for `HandleEditItemAsync` /
  `HandleDeleteItemAsync`: reworded confirmations naming the resolved item (+ new
  quantity for edit), and the existing not-found path for an absent item (Acceptance
  Scenario 3).

### Implementation for User Story 2

- [x] T012 [US2] Add carrier-phrase utterance samples to `EditItemIntent` in
  `src/FoodManager.Alexa/skill-package/interactionModels/custom/en-GB.json` per the
  contracts doc (e.g. "change {item} to {quantity} on my list") (FR-003 applied to edit).
- [x] T013 [US2] Add carrier-phrase utterance samples to `DeleteItemIntent` in the same
  `en-GB.json` (e.g. "remove {item} from my shopping list") (FR-003 applied to delete).
- [x] T014 [US2] Update `HandleEditItemAsync` in
  `src/FoodManager.Api/Controllers/AlexaController.cs` to speak the resolved item name and
  new quantity/value instead of the fixed sentence — makes the edit half of T011 pass
  (FR-006).
- [x] T015 [US2] Update `HandleDeleteItemAsync` in the same file to speak the resolved
  item name (`"Removed {itemName}."`) — makes the delete half of T011 pass (FR-006).
- [ ] T016 [US2] **Maintainer-run**: verify Acceptance Scenarios 1–3 live per
  `quickstart.md` §3 (depends on T012, T013, T014, T015, and US1's T009 redeploy having
  already landed — bundle into the same redeploy if still pending).
  **NOT RUN — explicitly skipped by owner decision 2026-09-27**, merged/deployed without it.

**Checkpoint**: User Stories 1 and 2 both independently functional and live-verified.

---

## Phase 5: User Story 3 — Ask what's on the list (Priority: P3)

**Goal**: "Alexa, ask Food Manager what's on my list" reads back the designated list's
items (capped for speech), or says the list is empty.

**Independent Test**: With items on the designated list, ask the query phrase and confirm
the read-back; then clear the list and confirm the empty-list response.

### Tests for User Story 3 ⚠️

- [x] T017 [P] [US3] Add failing xUnit tests in
  `tests/FoodManager.Api.Tests/AlexaControllerTests.cs` for a new `ListQueryIntent`
  handler: non-empty list reads back items (+ quantities), empty list says "Your shopping
  list is empty.", and a list longer than the speech cap appends "...and N more."
  (Acceptance Scenarios 1–2, Edge Case "very long list").

### Implementation for User Story 3

- [x] T018 [US3] Add the `ListQueryIntent` (no slots, sample utterances per the contracts
  doc: "what's on my list", "read my shopping list", etc.) to
  `src/FoodManager.Alexa/skill-package/interactionModels/custom/en-GB.json` (FR-005).
- [x] T019 [US3] Implement `HandleListQueryAsync` in
  `src/FoodManager.Api/Controllers/AlexaController.cs` using the existing
  `repository.GetAllAsync()` (same call the edit/delete handlers already use), wire it into
  the `Post` method's intent-name switch, cap the spoken list and append "...and N more."
  when needed — makes T017 pass (FR-005).
- [ ] T020 [US3] **Maintainer-run**: verify Acceptance Scenarios 1–2 live per
  `quickstart.md` §3 (depends on T018, T019, and a redeploy — bundle into US1's T009 if
  still pending, otherwise a follow-up `deploy-skill.ps1 -Env prod` run).
  **NOT RUN — explicitly skipped by owner decision 2026-09-27**, merged/deployed without it.

**Checkpoint**: All three user stories independently functional and live-verified.

---

## Phase 6: Polish & Cross-Cutting Concerns

**Purpose**: Regression guards and the repo's definition-of-done gates, covering all three
stories together.

- [ ] T021 [P] **Maintainer-run**: manually verify the two remaining Edge Cases live —
  skill invoked with no list designated still prompts to designate one in the app
  (regression-guard), and `AMAZON.FallbackIntent` gives a short retry hint without falling
  through to Amazon's native list.
  **NOT RUN — explicitly skipped by owner decision 2026-09-27**, merged/deployed without it.
- [x] T022 [P] Run `dotnet test tests/FoodManager.Api.Tests --filter "FullyQualifiedName~AlexaControllerTests"`
  and then the full `dotnet test FoodManager.slnx` — all green (SC-006). **Confirmed
  2026-09-27 after merging `main` into this branch**: `AlexaControllerTests` 21/21,
  full suite 378/378 (with a local `dynamodb-local` container for the contract tests).
- [x] T023 [P] Run `flutter test` — green (SC-006; no Flutter code changed by this feature,
  confirms no regression). **Confirmed 2026-09-27 post-merge**: 620/620 green. The merge's
  auto-resolution of `edit_item_sheet_test.dart` had duplicated a `const` declaration
  (compile error, not a real conflict) — fixed in a follow-up commit.
- [x] T024 **Maintainer-run**: run the `integration_test/alexa_voice_list_option_test.dart`
  suite on the `FoodManager_API35` emulator per the repo's definition of done for any
  change touching the Alexa/voice path (SC-006). **Run 2026-09-27**: 1/1 pass (confirms the
  "Sync with Amazon Alexa" toggle appears in the edit-list sheet after session restore).
  **Scope note**: this suite only exercises the client-side voice-list designation toggle,
  not the actual "Alexa, ask Food Manager to add milk" server round trip — that still
  requires T010's real-device verification against a linked Alexa account, which this
  environment cannot do.
- [ ] T025 Finalize `specs/017-alexa-voice-path/diagnosis.md`'s "Fix Applied" section to
  reference the actual commits/PR (SC-005), and confirm `deploy/alexa/deploy-skill.ps1`'s
  in-file documentation of the live-stage deploy path is accurate (FR-008).

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies.
- **Foundational (Phase 2)**: Depends on Setup (T001). T002 (the live diagnosis) BLOCKS
  T007/T008 specifically (the deploy-path/locale fix), but does **not** block the rest of
  US1, or any of US2/US3 — those are independent quality-pass work per research.md.
- **User Stories (Phase 3–5)**: T004–T006, T011–T015, T017–T019 (interaction-model +
  controller edits) can all proceed as soon as Setup is done, in parallel with T002.
  T007/T008/T009/T010 (and their downstream live-verification tasks T016, T020) wait on T002.
- **Polish (Phase 6)**: Depends on all three user stories being complete.

### User Story Dependencies

- **User Story 1 (P1)**: Its interaction-model/controller tasks (T003–T006) have no
  dependency on other stories; its deploy-path fix (T007) depends on T002.
- **User Story 2 (P2)**: Independent of US1's code changes; its live verification (T016)
  is bundled into the same prod redeploy as US1 for efficiency, not a hard code dependency.
- **User Story 3 (P3)**: Independent of US1/US2's code changes; same bundling note for
  T020.

### Within Each User Story

- Tests (T003, T011, T017) written and failing before their corresponding implementation
  tasks (Test-First, constitution Principle III).
- Interaction-model edits and controller wording edits within a story can be done in
  either order but both must land before that story's live-verification task.

### Parallel Opportunities

- T003, T011, T017 (tests, different assertions in the same test file — coordinate to
  avoid merge conflicts, but logically independent) can be drafted in parallel.
- T002 (live diagnosis) can run in parallel with T004–T006, T011–T015, T017–T019 (none of
  the interaction-model/controller edits need the diagnosis result).
- T022 and T023 (dotnet test / flutter test) can run in parallel.

---

## Parallel Example: Foundational + User Story 1 kickoff

```bash
# These can start at the same time once Setup (T001) is done:
Task: "Run the live diagnosis per quickstart.md §1, record root cause in diagnosis.md (T002)"
Task: "Add failing xUnit tests for HandleAddItemAsync confirmation wording (T003)"
Task: "Add carrier-phrase samples to AddItemIntent in en-GB.json (T004)"
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Complete Phase 1 (T001).
2. Start Phase 2 (T002, live diagnosis) — in parallel, start US1's T003–T006.
3. Once T002 lands, complete T007–T010 (deploy-path fix + live verification).
4. **STOP and VALIDATE**: US1 live-verified end-to-end — this alone satisfies the
   tester-invite blocker for the voice path (PROGRAM-mvp-testability.md).

### Incremental Delivery

1. Setup + Foundational (diagnosis) → root cause known.
2. US1 → live-verified → voice adds work end-to-end (MVP).
3. US2 → live-verified → edit/delete equally robust.
4. US3 → live-verified → query intent available.
5. Polish → full regression + definition-of-done gates (T021–T025).

## Notes

- [P] tasks touch different files, or are independent read/verification steps — no
  dependency between them.
- Several controller edits (T006/T014/T015) and interaction-model edits
  (T004/T005/T012/T013/T018) share files across tasks in the same phase — they are
  sequenced, not parallel, to avoid merge conflicts within one file.
- Maintainer-run tasks (T002, T009, T010, T016, T020, T021, T024) require live Alexa
  device/app access or `ask`/`aws` calls the agent is blocked from (repo policy) — flagged
  explicitly per `CLAUDE.md`'s definition of done, which requires this be stated, not
  silently skipped, if the work can't be called PR-ready without them.
- Commit after each task or logical group, per the repo's one-spec-per-branch workflow
  (push routine, no need to ask first on this branch).
