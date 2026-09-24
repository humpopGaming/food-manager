# Handover: spec 018 analytics & error visibility (018-minimal)

**Status as of 2026-09-24**: Code complete, fully tested (automated + real device), pushed.
**Blocking item**: real AWS Terraform rollout — needs a human, not an agent (see below).

## Where things are

- **Branch**: `worktree-018-analytics-error-visibility`, pushed to `origin`, no PR opened yet.
- **Worktree**: `C:\repos\food-manager.worktrees\018-analytics-error-visibility` (separate
  checkout from the main `C:\repos\food-manager` repo — this is a git worktree; see
  CLAUDE.md's "Workflow: one spec per branch").
- **Full task-by-task record**: [`tasks.md`](./tasks.md) — every task marked `[x]` has a note
  on what actually happened, including deviations from the original plan and bugs found.
- **Design docs**: [`plan.md`](./plan.md), [`research.md`](./research.md),
  [`data-model.md`](./data-model.md), [`contracts/`](./contracts/) — all written, all still
  accurate against the shipped code.
- **Spec**: [`spec.md`](./spec.md) — Clarifications sections dated 2026-09-10 and 2026-09-22
  record every design decision and why.

## What's built and verified

Two independent pieces (both P1, both "018-minimal" per spec.md):

**User Story 1 — error persistence**: a new dedicated DynamoDB table
(`infra/error-table.tf`) with raw `ErrorEvent` rows + deduplicated `ErrorSignature` rows,
written via `CompositeTelemetryEventSink` (fans out to the pre-existing CloudWatch sink +
the new DynamoDB one). Opt-in via `Storage:DynamoDbErrorsTableName` config, independent of
`Storage:Backend`. The Alexa Lambda (`FoodManager.AlexaLambda`) writes directly too, since it
bypasses `Program.cs`/DI entirely.

**User Story 2 — core-loop analytics**: four new GA4 events — `onboarding_milestone`,
`categorisation_outcome`, `item_added`, `add_abandoned` — via two new services
(`OnboardingMilestoneTracker`, `CategorisationOutcomeTracker`), documented in
`specs/012-alexa-connect-experience/contracts/analytics-events.md`'s "Core-loop events
(spec 018...)" section.

**Verification**: `dotnet test FoodManager.slnx` 354/354, `flutter test` 549/549, `flutter
analyze` clean. All four GA4 events AND the DynamoDB write path (raw + signature rows,
correct dedup/occurrence-counting) were verified on the maintainer's real connected Pixel 8
Pro — the DynamoDB half via a throwaway local stand-in (`dotnet run` + `dynamodb-local`, real
AWS untouched). Full account in `tasks.md`'s T030.

**Three real bugs found and fixed during on-device verification** (none caught by unit
tests — this is why the device pass mattered):
1. `item_added` silently dropped on every call — `firebase_analytics` requires
   `String`/`num` parameters, `quantity_touched` was a bare `bool`. Fixed by sending it as
   `'true'`/`'false'`; hardened the test fake to catch this class of bug going forward.
2. `add_abandoned` could never fire — Flutter doesn't unfocus a `TextField` on an outside
   tap by itself, and the page had no handler that did. Fixed with a standard
   tap-to-dismiss `GestureDetector` wrapping the page body.
3. (Not a product bug, but cost real time) DynamoDB Local partitions tables by
   access-key+region — the AWS CLI's default profile credentials didn't match the app's
   dummy ones, giving a false `ResourceNotFoundException` during local verification setup.

## What's NOT done — the actual blocker

**The real AWS dev/prod Terraform rollout.** The new DynamoDB error table doesn't exist in
AWS yet (dev or prod) — this session (and every agent session) is explicitly blocked from
running Terraform against real AWS per CLAUDE.md ("agent blocked from aws/terraform"). This
needs a human to run it.

**The exact commands to run are already written out** — see the message just before this
one in the conversation that produced this handover (copy-paste-ready PowerShell, dev then
prod, matching `infra/README.md` + `RELEASE-CHECKLIST.md` §2's documented order). If that
conversation isn't available, `RELEASE-CHECKLIST.md` §2's `018-minimal` entry has the same
steps in checklist form — start there.

After the human runs it, remaining agent-doable work:
1. Update `RELEASE-CHECKLIST.md` §2 and `tasks.md` to mark the rollout done.
2. Open a PR from `worktree-018-analytics-error-visibility` (branch already exists, pushed,
   nothing uncommitted — a PR is just `gh pr create` at this point).
3. Spec.md's `Backlog / Follow-on` section has one deferred item not part of 018-minimal:
   detecting a user disabling the Alexa skill in the Alexa app (own scope, own spec work,
   not blocking this PR).

## Working conventions this branch follows (for a fresh agent)

- One spec per branch/worktree (CLAUDE.md) — do not mix other work into this branch.
- Commit logical units as you go, push after each commit (standing authorization per
  CLAUDE.md — no need to ask).
- `dotnet test FoodManager.slnx` and `flutter test` must be green before calling anything
  PR-ready (CLAUDE.md Definition of Done).
- Never point a dev/debug build at the prod API (`imdefmjo6a...`) — dev is
  `https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com`.
- This worktree's `android/app/src/debug/google-services.json` is gitignored
  (maintainer-supplied) — it was copied in from the main `C:\repos\food-manager` checkout
  during this session so on-device Firebase testing worked. If it's missing in a future
  session, copy it the same way rather than asking the maintainer to re-supply it.
