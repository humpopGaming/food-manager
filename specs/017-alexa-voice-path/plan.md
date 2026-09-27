# Implementation Plan: Production Alexa Voice Path

**Branch**: `017-alexa-voice-path` | **Date**: 2026-09-12 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/017-alexa-voice-path/spec.md`

**Note**: This template is filled in by the `/speckit.plan` command. See `.specify/templates/plan-template.md` for the execution workflow.

## Summary

Voice adds on the production ("live") Alexa skill currently fall through to Amazon's
native shopping list instead of reaching the Food Manager household list — the skill is
not being invoked at all. A static-code lead (Phase 0 research) points strongly at the
deploy path: `deploy/alexa/deploy-skill.ps1` calls `ask smapi set-interaction-model` /
`update-skill-manifest` / `update-account-linking-info` with `--stage development`
**unconditionally for both `dev` and `prod` envs** — so every "prod" skill-package deploy
to date has only ever updated the skill's development stage, never its live stage. This
must be confirmed (not assumed) via the maintainer-run live device-debug session (Task 1),
because it's the kind of thing that can only be fully verified against the real Alexa
service state (skill distribution stage, endpoint ARN, Lambda health) — but it is the
leading, and cheapest to fix, candidate. Once the true cause is confirmed, the fix is
scoped to: (a) whatever the diagnosis requires (see FR-002 candidates), and (b) a
carrier-phrase / query-intent / confirmation-wording quality pass over the interaction
model and `AlexaController`, independent of the diagnosis outcome.

## Technical Context

**Language/Version**: C# / .NET 10 (`FoodManager.Api`, `FoodManager.AlexaLambda`); Alexa
Skill interaction model is JSON (Alexa Skills Kit schema); deploy tooling is PowerShell +
the ASK CLI (`ask smapi`).

**Primary Dependencies**: `Alexa.NET` (skill request/response types, already used by
`AlexaController`/`Function.cs`); ASK CLI (`ask smapi`) for skill-package deploys; no new
package dependencies.

**Storage**: N/A — no data-model change. Household/list resolution, `IShoppingListRepository`
(DynamoDB in prod), and the designated-voice-list mechanism are unchanged (FR-009).

**Testing**: xUnit (`tests/FoodManager.Api.Tests/AlexaControllerTests.cs`, extended for the
new query intent + reworded confirmations); the diagnosis and final voice-path verification
require the real Alexa app on a linked device against the live skill (definition of done
items 2–3; SC-006) — this cannot be simulated in xUnit or `flutter test` and is
maintainer-run.

**Target Platform**: AWS Lambda (`lambda-foodmgr-alexa-<env>-euw1`, invoked via the Alexa
skill's Lambda-ARN endpoint, not API Gateway) + the Alexa skill's `development`/`live`
distribution stages (Amazon-hosted, configured via `ask smapi`).

**Project Type**: Server/voice-interface addition — no client (Flutter) code changes; single
existing project (`FoodManager.Api` + `FoodManager.AlexaLambda`) plus the
`src/FoodManager.Alexa/skill-package/` config and `deploy/alexa/deploy-skill.ps1`.

**Performance Goals**: N/A beyond the existing constraint below.

**Constraints**: Alexa's hard 8-second Lambda response timeout (existing, unchanged —
`FoodManager.AlexaLambda` stays a thin non-ASP.NET-Core Lambda for this reason). Per
project-wide guidance, any request path must fail gracefully on a slow/absent network —
this already exists (`Function.cs`'s catch-all → "Sorry, something went wrong. Please try
again."); the new query intent must follow the same pattern (never leave Alexa hanging past
the timeout, never a raw exception surfaced as speech).

**Scale/Scope**: One skill, en-GB interaction model (en-US added only if the diagnosis in
FR-002/FR-007 confirms a locale mismatch), 4 intents after this change (`AddItemIntent`,
`EditItemIntent`, `DeleteItemIntent`, new list-query intent), no change to the
household/designation data model.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Flutter, Android-First** — PASS. All code changes are in `FoodManager.Api` /
  `FoodManager.AlexaLambda` (coordination for a capability a single device can't do alone:
  reaching a shared/voice-designated list via Alexa's cloud). No Flutter changes. `Api`
  isn't gaining client-duplicating logic — confirmation wording and a read-only query
  intent are voice-interface concerns, not a second client.
- **II. Repository/Service Separation** — PASS. `AlexaController` continues to use the
  existing `IShoppingListRepository`/`ICategoryRepository` via `IHouseholdShoppingDataFactory`;
  the new query intent is a read path through the same repositories, no new
  service/DI framework.
- **III. Test-First** — Applies: xUnit tests for the new query intent handler and reworded
  confirmation strings must be written before the implementation, red-green-refactor.
  Interaction-model/skill-package changes and the live-stage deploy fix aren't unit-testable
  and are covered instead by the definition-of-done's mandatory live-device verification.
- **IV. Local-First by Default, Opt-In Server Sync** — PASS, no change. The Alexa voice
  path already only operates against a household the user has explicitly designated as
  their voice list (existing opt-in mechanism, spec 007/012) — this feature doesn't touch
  designation and doesn't route any *new* user data through the server.
- **V. Simplicity and YAGNI** — PASS. No new abstractions: the query intent reuses
  `IShoppingListRepository.GetAllAsync()` (already used by edit/delete) and formats a
  speech string; the interaction-model changes are additive utterance samples/slot values,
  not a rewrite toward Alexa's dialog model (explicitly out of scope, per spec).

No violations — Complexity Tracking table left empty.

## Project Structure

### Documentation (this feature)

```text
specs/017-alexa-voice-path/
├── plan.md              # This file (/speckit.plan command output)
├── research.md          # Phase 0 output (/speckit.plan command)
├── data-model.md        # Phase 1 output (/speckit.plan command) — N/A, no new entities
├── quickstart.md        # Phase 1 output (/speckit.plan command)
├── contracts/           # Phase 1 output (/speckit.plan command)
├── diagnosis.md         # SC-005 — filled in during Task 1 (live device-debug session)
└── tasks.md             # Phase 2 output (/speckit.tasks command - NOT created by /speckit.plan)
```

### Source Code (repository root)

```text
src/FoodManager.Alexa/skill-package/
├── skill.json                                  # manifest — example phrases only
└── interactionModels/custom/
    ├── en-GB.json                              # carrier-phrase samples, expanded ItemName,
    │                                            # new list-query intent (FR-003–005)
    └── en-US.json                               # NEW, only if FR-007's locale-mismatch
                                                   # diagnosis is confirmed

src/FoodManager.Api/Controllers/
└── AlexaController.cs                          # confirmation wording (FR-006), new query
                                                   # intent handler (FR-005), intent-name switch

src/FoodManager.AlexaLambda/
└── Function.cs                                  # unchanged unless diagnosis needs it (FR-002)

deploy/alexa/
└── deploy-skill.ps1                             # FR-008 — parameterize/extend beyond the
                                                   # hardcoded `--stage development`, or
                                                   # document the required follow-up promotion
                                                   # step to the live stage

tests/FoodManager.Api.Tests/
└── AlexaControllerTests.cs                      # new query intent + reworded confirmations
```

**Structure Decision**: Single existing project, no new services or directories. All
changes are confined to the Alexa skill package config, `AlexaController`'s intent
handling, and the Alexa deploy script — exactly the files the spec's "Key Entities" section
already names. No client (Flutter) changes.

## Complexity Tracking

No Constitution Check violations — this section intentionally left empty.
