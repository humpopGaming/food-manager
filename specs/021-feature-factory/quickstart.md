# Quickstart: validating Feature Factory (021)

Run from the Food Manager repo. Each scenario says what to check. Scenarios 1–4 are
usable as soon as the skeleton + stage 1 phase is done; 5–8 need all stages.

## 0. Helper tests

```powershell
cd .claude/skills/feature-factory/ff
dart pub get
dart test
```
All pass. This is the test-first gate for FR-015.

## 1. First run with no config (US1 AS1)

1. On a clone with no `.claude/feature-factory.yml`, run `/feature-factory status`.
2. Expect: a drafted config shown for confirmation. Confirm.
3. Check: config file written; `gh label list` shows the 8 `factory:*` labels;
   `.github/ISSUE_TEMPLATE/feature-idea.yml` exists. Commit these to `main` via a normal PR.

## 2. Doctor failure is exact (US1 AS2)

1. Set `device.avd: NoSuchAvd`. Run `/feature-factory status`.
2. Expect one line: `device.avd: NoSuchAvd not found — run emulator -list-avds`, and no other
   action taken. Restore the value.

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

1. With one feature waiting at a gate, run `/feature-factory status`: one line per feature with
   stage, state, why, next.
2. Create a fake device lock: `dart run …/ff.dart lock acquire --kind device --issue 999`.
   `status` shows it held by #999. `/feature-factory unlock` breaks it and prints the
   restore-dev command.

## 5. Interrupted run resumes (SC-004)

During stage 3 of pilot 1, close the session after a few task commits. Re-run
`/feature-factory <n>`. Check: resumes at the next unticked task; no duplicate commits,
comments or PR.

## 6. Pilot 1 — app-only idea, end to end (SC-001, SC-002)

Take a new small user-facing idea through all gates to an internal-track release. Check the
PR's Gate 3 summary lists device suites run / not run, has screenshots for each scenario
in 4 variants, and triage counts. After merge, `/feature-factory <n>` releases it and
reports the internal-track draft link.

## 7. Pilot 2 — backend-touching idea (SC-001)

As 6, plus check: the branch was deployed to dev before the device suites (the
`deploy-aws.yml` run on the branch ref); stage 7 stopped with the exact prod deploy command;
after the maintainer ran it, the next run confirmed the deploy + smoke check and released;
dev was redeployed from `main` afterwards.

## 8. Review each pilot's `PIPELINE.md` (SC-003)

For every stop: was it a gate or a `blocked` whose reason was understood without asking?
Any "no" is a factory bug → fix before v1 is called done.
