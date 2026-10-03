# Quickstart: validating Feature Factory (021)

Run from the Food Manager repo. Each scenario says what to check. Scenarios 1–4 work with
the skeleton and stage 1; 5–9 need every stage.

## 0. Helper tests

```powershell
cd .claude/skills/feature-factory/ff
dart pub get
dart test
```
All pass. This is the test-first gate for FR-015.

## 1. First run with no config (US1 AS1)

1. On a clone with no `.claude/feature-factory.yml`, run `/feature-factory status`.
2. Expect: a drafted config shown for confirmation, with `release.dev_workflow` and
   `release.prod_workflow` found by workflow name and `local_api.*` to fill in. Confirm.
3. Check: config file written; `gh label list` shows the 9 `factory:*` labels (including
   `factory:main-regression`); `.github/ISSUE_TEMPLATE/feature-idea.yml` exists. Commit these
   to `main` via a normal PR.

## 2. Doctor failure is exact (US1 AS2)

1. Set `device.avd: NoSuchAvd`. Run `/feature-factory status`.
2. Expect one line: `device.avd: NoSuchAvd not found — run emulator -list-avds`, and no other
   action taken. Restore the value.
3. Add `dev.deploy: x` under `dev:`. Expect
   `dev.deploy: removed 2026-10-02 — feature branches are never deployed to dev; …`. Remove it.

## 3. Idea → research brief → Gate 1 (US1 AS3–5)

1. File an issue from the "Feature idea" form in the GitHub app.
2. `/feature-factory <n>`.
3. Check: worktree + branch `0NN-<slug>` exist; `market-research.md` starts with a verdict;
   the issue has exactly one research comment and one status comment; label
   `factory:research-done`; `PIPELINE.md` pushed.
4. Run `/feature-factory <n>` again → "waiting for /go, /revise or /drop"; nothing new posted.
5. Comment `/drop just testing` → run again → issue closed, `factory:dropped`, worktree and
   branch removed.

## 4. Status and locks (US2)

1. With one feature waiting at a gate, run `/feature-factory status`: one block per feature
   with stage, state, why, next; ideas not started listed; device lock and local API lines.
2. Create a fake device lock: `dart run …/ff.dart lock acquire --kind device --issue 999`.
   `status` shows it held by #999. `/feature-factory unlock` breaks it (and stops a local API
   if one was left running).

## 5. Interrupted run resumes (SC-004)

During stage 3 of pilot 1, close the session after a few task commits. Re-run
`/feature-factory <n>`. Check: `next` names the first unticked task as `resumeTask`; no
duplicate commits, comments or PR. Interrupt stage 4 during the device run: the re-run does
not repeat suites that already have a result at that commit.

## 6. Pilot 1 — app-only idea, end to end (SC-001, SC-002)

Take a new small user-facing idea through all gates. Check:
- stage 3 added `integration_test/<slug>_test.dart`, and `stage-done code` would have
  refused without it;
- stage 4 ran **every** suite in `integration_test/` on the emulator against the branch's
  API run locally (`https://10.0.2.2:5001`), never against dev AWS;
- the PR's Gate 3 summary has the full-suite table, screenshots for each scenario in 4
  variants, and triage counts;
- after merge, `/feature-factory <n>` waits for Deploy to Dev, reruns the full suite against
  that dev build (`API_BASE_URL` = the dev API), and stops with
  `gh workflow run promote-to-prod.yml -f build_number=<N> -f emulator_suites_passed=true`
  plus the list of PRs in that build. It does not run it.

## 7. Pilot 2 — backend-touching idea (SC-001)

As 6, plus check: the device suites ran against the API **built from the branch**, locally
(local API log in the git common dir), with no branch deploy to dev; the spec has a
backward-compatibility statement; the post-merge dev run is what tested the real AWS
deployment.

## 8. Main has a known regression (US5 AS3, FR-019)

If no real dev failure happens during the pilots, cause one on purpose. The factory never
opens a PR with a failing suite, so the maintainer merges a throwaway, hand-made PR that
breaks one device suite (there is no branch protection), then runs
`/feature-factory <a merged pilot> --stage release`. Revert the throwaway change afterwards
(that revert is the fix run's job if you let the factory drive it). Check:
- stage 7 reports the failure, a `factory:main-regression` issue opens with the failing
  suite's output, and a fix run starts at the code stage;
- another feature with an open PR shows `HELD — main has a known regression (#…)` in its
  status comment and is not invited to merge;
- once the fix is merged and its dev run passes, the issue closes and the held feature
  continues (reusing the passing result for the same build).

## 9. Review each pilot's `PIPELINE.md` (SC-003)

For every stop: was it a gate, a hold, or a `blocked` whose reason was understood without
asking? Any "no" is a factory bug → fix before v1 is called done.
