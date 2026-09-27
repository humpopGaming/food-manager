# Status — Production Alexa Voice Path

_Last updated 2026-09-27._

## 2026-09-27 update

Merged `origin/main` into this branch (main had advanced through specs 018/020, the
2026-09-26 device QA fix pass, and CI workflow bumps since this branch paused). Resolved a
large conflict set — mostly Flutter redesign/QA-fix files this branch never intentionally
touched (took `main`'s side), plus two real `main`-and-`017` overlapping edits
(`settings_page.dart`'s "Disconnect Alexa" dialog copy and `category_management_page.dart`'s
banner removal — `main` already carried both, so took `main`'s side there too), plus
`FoodManager.AlexaLambda/Function.cs` and `Program.cs` gaining spec 018's DynamoDB error-sink
wiring (additive, no 017 conflict). One auto-merge produced a duplicate `const _categories`
declaration in `edit_item_sheet_test.dart` (not a real conflict, just a bad 3-way merge) —
fixed in a follow-up commit. Post-merge: `dotnet test FoodManager.slnx` 378/378,
`flutter test` 620/620, `AlexaControllerTests` 21/21 — all green (T022/T023 now done).

The `FoodManager_API35` emulator turned out to be available in this environment (unlike
2026-09-14), so **T024 is now done**: `alexa_voice_list_option_test.dart` 1/1 pass, confirming
the client-side "Sync with Amazon Alexa" toggle. (Needed a throwaway dummy
`android/app/src/debug/google-services.json` — gitignored, maintainer's real one wasn't
present here — to get the debug APK to build at all; harmless, Firebase just reports nowhere
useful with it.)

**Still outstanding**: T010/T016/T020/T021 all require a real Alexa device with a linked
account and testing against the live production Lambda/skill — genuinely can't be done from
this environment regardless of emulator access. Per `CLAUDE.md`'s definition of done, the
branch is still not PR-ready until a maintainer runs those on a real device.

**⚠️ EXPLICIT RECORD (2026-09-27): T010, T016, T020, and T021 were NOT run before this branch
was merged to `main` and deployed.** The owner (Tony Simpson) made the explicit call to merge
and deploy without first completing this live-device verification, overriding
`CLAUDE.md`'s definition-of-done requirement that these suites be run before calling
Alexa/voice-path work PR-ready. This is a deliberate, acknowledged risk acceptance, not an
oversight — recorded here so it isn't mistaken for a completed verification later. All three
user stories' actual voice behaviour against the real production skill (add/edit/delete
confirmations, list query, the no-list-designated prompt, and `AMAZON.FallbackIntent`
handling) remains unverified on a real device as of the merge.

## Where this stands

**Paused by owner decision, one click away from starting the Beta Test.** All Alexa-side
work (diagnosis, code, interaction model, deploy pipeline) is done, committed, deployed,
and verified. The owner chose to pause **immediately before clicking "Start Test"** in the
Alexa Developer Console, in order to redesign the app first — so that when testers are
invited, the app they see matches what they'll actually be testing, rather than testing a
UI that's about to change underneath them. This is a deliberate sequencing choice, not a
blocker on the Alexa side.

## DONE

| Area | Result |
|---|---|
| Diagnosis (T001–T002) | Root cause confirmed: the skill had never been submitted for any distribution (not even Beta) — `ask smapi --stage live` 404s. Endpoint/Lambda wiring was always correct. Full writeup: [diagnosis.md](./diagnosis.md). |
| Scope decision | Amazon **Beta Test** chosen over full public certification — real skill, real OAuth linking, real prod Lambda, no human reviewer, up to 90 days, shareable link/email invite. |
| Code (T003–T006, T011–T015, T017–T019) | `AlexaController.cs`: Add/Edit/Delete confirmations now speak the resolved item + quantity; new `ListQueryIntent` reads back the list (capped, empty-list handling). Test-first, 21/21 `AlexaControllerTests` green. |
| Interaction model (T004, T005, T012, T013, T018) | Carrier-phrase samples added to all three item-bearing intents (bounds `{item}` for phrases like "add milk **to my shopping list**"); `ItemName` sample set expanded; new `ListQueryIntent` utterances added. |
| Locale (T008) | N/A — device and skill locale both en-GB, no mismatch found. |
| Console eligibility fixes | Export compliance certified, testing instructions added, skill icons uploaded — Certification → Validation went from "4 Fixes Required" to **zero errors**. |
| Deploy script hardening (T007, unplanned) | Two real recurring bugs found and fixed at the source during redeploy verification: `update-skill-manifest` was silently **wiping** (a) the console-set export-compliance/testing-instructions fields and (b) the uploaded skill icons, on every single redeploy. Both fixed: `skill.json` now tracks `isExportCompliant`/`testingInstructions` directly; the script now fetches and preserves the live icon URIs before pushing. Verified by re-running validation after a fix-inclusive redeploy — zero errors, twice. |
| Redeploy (T009) | `deploy-skill.ps1 -Env prod` run successfully with all fixes; confirmed via `ask smapi get-interaction-model` that the live development-stage content matches source. |
| Beta Test eligibility | Confirmed **eligible** — the Availability page shows a live "Start Test" button. **Not yet clicked** (see below). |
| Google Play side | Independently ready: internal testing track active, build `0.1.012` live, tester list exists, join-on-web link retrieved: `https://play.google.com/apps/internaltest/4701524687773885313`. |

## PAUSED (owner decision, not blocked)

- **Click "Start Test"** on the Availability page (Distribution → Availability → Beta Test)
  to actually generate the shareable invite link and start the up-to-90-day window. This is
  a real, semi-irreversible action (a fresh Beta Test can't reuse the same link once
  restarted) — deliberately left for the owner to click, not the agent.
- Everything downstream of that click (T010, T016, T020, T021 live verification; T024
  emulator suite) is waiting on this, and on the app redesign the owner wants to do first.

## NEXT STEPS (when resuming)

1. Complete the app redesign (separate work, not part of spec 017).
2. Click "Start Test" in the Alexa Developer Console.
3. Retrieve the resulting Beta Test invite link/email-invite mechanism.
4. Build the tester onboarding experience (in progress when this pause happened — a
   step-by-step guide covering both the Google Play internal-testing opt-in and the Alexa
   Beta Test invite, using the same Google account across both, per DESIGN.md's visual
   system since onboarding is explicitly an "Experience" surface there).
5. Run T010/T016/T020/T021 live verification on a real device against the redesigned app.
6. Run T024 (`integration_test/alexa_voice_list_option_test.dart` on `FoodManager_API35`).
7. T022/T023: full `dotnet test`/`flutter test` — note the current environment's `dotnet
   test FoodManager.slnx` shows unrelated pre-existing DynamoDB Local connectivity failures
   (112 failures, all `DynamoDbTestFixture.DisposeAsync`) because this sandbox doesn't run
   the `dynamodb-local` service container CI provides — not a regression from this work; the
   dedicated `AlexaControllerTests` filter run is green (21/21).
8. T025: close out `diagnosis.md`'s Fix Applied section with commit references once the PR
   is opened.

## Key references

- Skill ID: `amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4`
- Prod Lambda: `lambda-foodmgr-alexa-prod-euw1`
- Prod API base: `https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com`
- Play package: `com.humpopgaming.foodmanager`
- Play internal-testing join link: `https://play.google.com/apps/internaltest/4701524687773885313`
- Full task list: [tasks.md](./tasks.md)
- Root cause + fix history: [diagnosis.md](./diagnosis.md)
