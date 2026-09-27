# Quickstart: Verifying the Production Alexa Voice Path

## 0. Prerequisites

- Owner-authorised access to the linked Alexa device/app and the Food Manager
  internal-testing Play build (per spec's Dependencies & Assumptions).
- ASK CLI (`ask`) authenticated against the Amazon developer account that owns the skill.
- AWS CLI authenticated for the prod account (read-only checks: CloudWatch logs, Lambda
  config) — agent is blocked from `aws`/`terraform` mutating commands per repo policy;
  read-only diagnosis commands run by the maintainer.

## 1. Task 1 — live diagnosis (maintainer-run)

1. `ask smapi get-skill-status --skill-id amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4`
   — check `manifest`/`interactionModel` stage state and last-build status.
2. Compare the skill's configured endpoint (console or
   `ask smapi get-skill-manifest --skill-id <id> --stage live`) against
   `arn:aws:lambda:eu-west-1:328996809020:function:lambda-foodmgr-alexa-prod-euw1`.
3. Tail CloudWatch logs for `lambda-foodmgr-alexa-prod-euw1` while saying "Alexa, ask Food
   Manager to add milk" on the linked device — look for: no invocation at all (routing/stage
   issue), an invocation that errors (runtime issue), or a clean invocation+response that
   still doesn't reach the app (client/sync issue, unlikely given FR-009 scope).
4. Record findings in `diagnosis.md` (SC-005) — which of FR-002's candidate causes it was,
   with evidence.

## 2. Apply the fix

- If the deploy-path stage issue (research.md §1) is confirmed: fix
  `deploy/alexa/deploy-skill.ps1` so a prod deploy actually reaches the live stage (either
  by submitting for certification after `development` update, or — if the skill is
  enabled via self-testing against `development` — documenting that `development` *is* the
  effective "live" stage for this skill's distribution model, whichever the diagnosis
  shows).
- Apply the interaction-model + `AlexaController` changes from
  `contracts/alexa-interaction-model-and-controller.md` regardless of the diagnosis
  outcome (independent quality-pass requirement).
- Redeploy: `./deploy/alexa/deploy-skill.ps1 -Env prod`.

## 3. Re-verify live (maintainer-run, real device)

Say each phrase on the linked device and confirm against the Food Manager app:

- "Alexa, ask Food Manager to add milk to my shopping list" → item "milk" appears on the
  Food Manager list within seconds; Alexa speaks "Added milk." (not Amazon's own
  confirmation); item is **not** on Amazon's native shopping list.
- "Alexa, ask Food Manager to add 2 milk" → "Added 2 milk."
- "Alexa, ask Food Manager to change milk to 2 on my list" → quantity becomes 2; response
  names "milk".
- "Alexa, ask Food Manager to remove milk from my shopping list" → item removed; response
  names "milk".
- "Alexa, ask Food Manager what's on my list" → items read back (or "Your shopping list is
  empty.").
- An item not on the list, edited/removed → "I couldn't find {item} on your shopping list."
- No list designated → existing prompt to designate one in the app (regression-guard).

## 4. Automated checks (run before and alongside the above)

```powershell
dotnet test tests/FoodManager.Api.Tests --filter "FullyQualifiedName~AlexaControllerTests"
dotnet test FoodManager.slnx
flutter test
```

`integration_test/` on the `FoodManager_API35` emulator is required by the repo's
definition of done whenever a change touches the Alexa/voice path — run the existing
Alexa-related suites (`alexa_voice_list_option_test.dart`) even though this feature's
Flutter-side surface is unchanged, as a regression guard.
