# Phase 0 Research: Production Alexa Voice Path

No `NEEDS CLARIFICATION` markers remain in Technical Context — the spec's own
Clarifications session already resolved the open questions. This document instead records
the static-analysis findings gathered from the existing codebase ahead of Task 1 (the
live device-debug session), so that session starts with a ranked hypothesis rather than a
blank slate.

## 1. Deploy path only ever touches the `development` stage

**Decision**: Flag `deploy/alexa/deploy-skill.ps1` as the primary suspect for FR-002's
diagnosis, to be confirmed (not assumed) live.

**Finding**: Every `ask smapi` call in the script — `update-skill-manifest`,
`set-interaction-model`, `update-account-linking-info` — is hardcoded to
`--stage development`, for **both** `-Env dev` and `-Env prod`:

```powershell
Assert-Native ask @('smapi', 'update-skill-manifest', '--skill-id', $SkillId, '--stage', 'development', ...)
Assert-Native ask @('smapi', 'set-interaction-model', '--skill-id', $SkillId, '--stage', 'development', ...)
Assert-Native ask @('smapi', 'update-account-linking-info', '--skill-id', $SkillId, '--stage', 'development', ...)
```

There is no call anywhere in the script (or elsewhere in `deploy/`) that submits the skill
for certification or otherwise promotes `development` → `live`. If the live/production
skill (`amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4`, per the script's own
hardcoded prod `$SkillId`) has ever been enabled for real use without a separate,
undocumented promotion step, then **every prod skill-package deploy to date has silently
only updated the development stage** — matching candidate cause #1 in the spec exactly
("interaction model never deployed to the live stage").

**Rationale**: This is directly inspectable in source, costs nothing to flag, and — if
confirmed — is the single highest-leverage fix (FR-008 requires the deploy path be fixed
regardless of what else the diagnosis finds, "so this class of works-in-dev-not-prod
cannot silently recur").

**What Task 1 (live session) must still establish, because it cannot be determined from
source alone**:
- Whether the live skill is actually in "live"/certified distribution, or was enabled for
  the owner's own account via development-stage self-testing (in which case the skill
  *would* work off the development stage the script already updates, and the true bug is
  elsewhere — endpoint ARN, Lambda health, or locale).
- The skill's current endpoint ARN as seen via `ask smapi get-skill-manifest` /
  the Alexa developer console, compared against `lambda-foodmgr-alexa-prod-euw1`.
- Whether `lambda-foodmgr-alexa-prod-euw1` is deployed and healthy (CloudWatch logs for
  invocation errors during a live test).
- Device locale vs. skill locale (FR-002 candidate #4 / edge case).

**Alternatives considered**: Assuming the diagnosis outright and skipping Task 1 — rejected
per the spec's explicit sequencing ("Task 1 is the live diagnosis — the fix scope may
narrow or widen based on what it finds") and per `CLAUDE.md`'s definition-of-done, which
requires live verification for any change touching the Alexa/voice path.

## 2. Interaction model has zero carrier-phrase samples today

**Decision**: Confirmed defect, independent of the stage-deploy finding above — fix per
FR-003/FR-004 regardless of Task 1's outcome.

**Finding**: `src/FoodManager.Alexa/skill-package/interactionModels/custom/en-GB.json`'s
only samples are bare, item-first phrases (`"add {item}"`, `"delete {item}"`,
`"remove {item}"`, `"update {item} to {quantity}"`, …). There is not a single sample with a
trailing or leading carrier phrase. Yet `skill.json`'s own published example phrase is
`"Alexa, ask Food Manager to add bread to my shopping list"` — a phrase the interaction
model has no matching sample for today, so Alexa's NLU has to freely extend the `{item}`
slot to consume the trailing words, which is exactly the "milk to my shopping list"
failure mode the spec describes (and the related "milk my" dev-skill bug already observed).

**Rationale**: Custom slots with a free-text-like NLU fallback need carrier phrases to
bound where a slot starts/ends. This is a known Alexa interaction-model best practice
independent of any AWS/live-stage issue.

## 3. No query intent exists; `ItemName` slot has a small, narrow sample set

**Finding**: The intents list is `AddItemIntent`, `EditItemIntent`, `DeleteItemIntent`, and
the standard `AMAZON.*` built-ins only — no "what's on my list" intent. `ItemName` has 19
sample values, all singular grocery nouns (no plurals, no non-food or user-added item
coverage) — FR-004 requires expansion.

## 4. Confirmation wording never speaks quantity

**Finding**: `AlexaController.HandleAddItemAsync` always responds
`"I've added {itemName} to your shopping list."` regardless of whether a `quantity`/`unit`
slot was supplied — the quantity is captured and persisted (`CreateItemAsync`) but never
read back to the user. `HandleEditItemAsync`/`HandleDeleteItemAsync` have the same
shape (item name only, no quantity in the edit confirmation). FR-006 requires speaking the
resolved item and quantity, e.g. "Added 2 milk".

## 5. `FoodManager.AlexaLambda` reuses `AlexaController` directly — confirmed safe extension point

**Finding**: `Function.cs` constructs `AlexaController` directly (no HTTP/ASP.NET Core
hosting) and switches on `result` shape, falling back to a generic "something went wrong"
`Tell` on anything other than `OkObjectResult { Value: SkillResponse }`. A new query intent
handled inside `AlexaController.Post`'s existing `switch` on `intentRequest.Intent.Name`
requires no `Function.cs` changes — it flows through unchanged, and the existing
catch-all/timeout-safety behavior (graceful "something went wrong" rather than a raw
exception or a hang past Alexa's 8s timeout) automatically covers it.

## 6. No new dependencies needed

**Decision**: No new NuGet/npm/pip packages. `Alexa.NET` already models everything needed
for a read-only query-response intent (`PlainTextOutputSpeech`, same as existing
`BuildSpeechResponse`).
