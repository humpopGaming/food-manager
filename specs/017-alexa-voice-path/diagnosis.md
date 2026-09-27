# Diagnosis: Production Alexa Voice Path (SC-005)

## Symptom

"Alexa, ask Food Manager to add milk" produced Alexa's own native-shopping-list
confirmation, and the item landed on Amazon's first-party list — the Food Manager skill
was never invoked.

## Root Cause (confirmed via `ask smapi` + the Alexa Developer Console, 2026-09-12)

The skill has **never been submitted for any form of distribution** — not certification,
not even Beta Test. Evidence:

- `ask smapi get-skill-manifest --stage live` and `get-interaction-model --stage live` both
  returned **404** — there is no live-stage content at all, not stale content.
- `ask smapi get-skill-manifest --stage development` / `get-interaction-model --stage
  development` returned healthy, successfully-built content, with the endpoint correctly
  set to `arn:aws:lambda:eu-west-1:328996809020:function:lambda-foodmgr-alexa-prod-euw1`
  (the endpoint/Lambda wiring was never the problem).
- The Certification → Submission page showed **Skill status: "In development"**, **Last
  submitted: "Not yet submitted."**
- The Availability → Beta Test panel showed **"The Skill is not yet eligible for beta
  testing"**, listing the exact validation gate (see below).

This rules out FR-002's candidates #2 (stale/wrong endpoint) and #3 (prod Lambda erroring)
outright — the endpoint was always correct. It confirms a variant of candidates #1/#4: the
skill was never promoted out of development at all, in any form, so voice invocation
depended entirely on development-stage self-testing enablement tied to the developer's own
Amazon account — which does not extend to other testers, and evidently wasn't functioning
reliably for real-device use either.

**Locale (FR-002 candidate #5) was not the cause** — device and skill locale (en-GB)
matched; no en-US interaction model was needed (FR-007 not triggered).

## Decision: Beta Test, not full public certification

Full public certification requires a store listing (icons, screenshots), a human Amazon
review, and ongoing compliance overhead disproportionate to this app's actual need: getting
the real skill in front of a small volunteer tester cohort. Amazon's **Beta Test**
mechanism (Distribution → Availability) does exactly this — testers get the real skill
(same interaction model, same OAuth account linking, same production Lambda) via a
shareable link or email invite, no human review, active up to 90 days. This satisfies
spec 017's actual goal (US1–US3 working against production) without the scope of a public
store submission.

## Fix Applied

**Validation blockers resolved** (Certification → Validation went from "4 Fixes Required"
to "zero errors were found") via the Distribution tab, commit-tracked where the fix was a
skill-package asset:

1. **Large/small skill icons uploaded** — the PNGs already existed at
   `src/FoodManager.Alexa/skill-package/assets/images/en-GB_{small,large}IconUri.png`;
   `deploy/alexa/deploy-skill.ps1` deliberately strips their `file://` refs before pushing
   the manifest (its own comment: "Icons are set via the store package, not
   update-skill-manifest"), and they had never actually been uploaded through the store
   package UI. Uploaded manually via Distribution → Skill Preview → English (UK/IE).
2. **Export compliance certification** checked (Distribution → Privacy & Compliance).
3. **Testing instructions** (account-linking test credentials + a short OAuth-flow note)
   added (same page) — required by the validation checklist even though Beta Test has no
   human reviewer to read them.

**Code/interaction-model fixes** (independent of the above, per research.md §2–4 — needed
regardless of distribution mechanism):

- `AlexaController.cs`: `AddItemIntent`/`EditItemIntent`/`DeleteItemIntent` now speak the
  resolved item name and, when supplied, quantity (FR-006) instead of a fixed sentence; a
  new `ListQueryIntent` handler reads back the designated list, capped at 10 items for
  speech, or reports an empty list (FR-005).
- `interactionModels/custom/en-GB.json`: carrier-phrase utterance samples added to all
  three item-bearing intents so `{item}` is bounded (FR-003) — matches the actual phrasing
  testers use ("ask Food Manager to add milk **to my shopping list**"), not just the bare
  "add milk" form; `ItemName` sample values expanded (FR-004); new `ListQueryIntent`
  entry added.

**Deploy path (FR-008)**: `deploy/alexa/deploy-skill.ps1` already targets `--stage
development` for both `-Env dev` and `-Env prod` — this turned out to be **correct**, not
the bug it first appeared to be (research.md §1's hypothesis): Beta Test is built from the
development stage, so the existing deploy path is exactly what's needed to get changes into
a beta build. What was missing was the one-time store-listing setup (icons, compliance,
testing instructions) that only exists in the Alexa Developer Console UI, not in
`skill-package/` — `ask smapi` has no equivalent commands for skill-preview icon uploads,
so this remains a manual, one-time console step, documented here rather than scripted.

**Second bug found and fixed the same day**: `update-skill-manifest` REPLACES the entire
manifest rather than patching it. The script's original icon handling (unconditionally
stripping `smallIconUri`/`largeIconUri` before every push, since skill.json only has local
`file://` refs it can't resolve) turned out to silently **wipe the already-uploaded console
icons on every redeploy** — confirmed by two consecutive prod redeploys both re-triggering
"A Small/Large Skill Icon is missing" in Certification → Validation, immediately after the
icons had just been re-uploaded and verified. `isExportCompliant` and `testingInstructions`
had the identical problem (wiped by the very first redeploy after being set manually) and
are now fixed by tracking them directly in `skill.json` (see commit history). Icons can't be
fixed the same way (no hosted URL exists in source), so the script now fetches the
currently-live manifest's icon URIs via `get-skill-manifest` before every push and carries
them through instead of dropping them — a redeploy no longer undoes the one-time icon
upload. The account-linking test Username/Password fields have the same "wiped every
redeploy" problem but are deliberately left as a manual re-entry step (not put in git —
would commit real credentials to source control).

**Verified 2026-09-14**: after the icon-preservation fix, `deploy-skill.ps1 -Env prod` was
run again and Certification → Validation showed **"zero errors were found"** — the redeploy
no longer wipes icons, export compliance, or the testing-instructions note. The skill is
Beta-Test eligible and stays eligible across future redeploys.

## Remaining before Beta Test can start

- ~~Redeploy the skill with the code/interaction-model changes above~~ — done (T009).
- Click "Start Test" on the Availability page to generate the beta invite link —
  maintainer-run, deliberately not done by the agent without explicit sign-off.
- Live verification of all three user stories on a real device (T010, T016, T020).

## Commit references (T025)

- `83ce655` feat(017): speak resolved item/quantity in Alexa confirmations, add
  `ListQueryIntent` (T003, T006, T011, T014, T015, T017, T019)
- `13f0482` feat(017): carrier-phrase samples, expanded `ItemName`, `ListQueryIntent`
  (T004, T005, T012, T013, T018)
- `2020d1d` docs(017): document the Beta Test deploy model in `deploy-skill.ps1` (FR-008,
  T007)
- `2ad05fa` fix(017): stop `deploy-skill.ps1` from wiping export compliance on redeploy
  (unplanned bug found during T009)
- `e4659b5` fix(017): stop redeploy from silently wiping the uploaded skill icons
  (unplanned bug found during T009)
- Merged into `main` via PR #(pending) once the branch is opened for review.
