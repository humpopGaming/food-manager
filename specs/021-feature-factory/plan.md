# Implementation Plan: Feature Factory

**Branch**: `021-feature-factory` | **Date**: 2026-09-27, revised 2026-10-02 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/021-feature-factory/spec.md`

> **Revision 2026-10-02.** Two things changed: the repo's release process (merge to `main`
> now auto-runs **Deploy to Dev**; prod is the manual **Promote to Prod** workflow; no version
> bump) and the testing requirement (stop regressions with automated UI tests, not manual
> testing). The factory no longer deploys feature branches to dev, no longer bumps versions,
> runs the **full** emulator regression suite before every merge and again on dev after it,
> and stops before prod. See [Revision 2026-10-02](#revision-2026-10-02) below; spec.md,
> research.md (R10–R13, R17, R18) and tasks.md are updated to match. data-model.md,
> quickstart.md and contracts/ are brought in line by tasks T036c–T036e.

## Summary

A Claude Code skill, `feature-factory`, that runs a GitHub-issue idea through research, spec,
test-first code (including a new emulator test suite per feature), the full emulator
regression suite, parallel reviews, a triage-and-fix loop and a PR. After you merge it,
it reruns the regression suite against the automatic dev deployment and hands you the
Promote to Prod command. It stops only at three maintainer decisions or at a
clearly-explained block. Judgement work lives in Markdown stage prompts run as subagents with
explicit models; every deterministic rule (config, state, labels, gates, locks, stall/cap,
log rendering, idempotent GitHub writes) lives in a small, test-first Dart CLI (`ff`) that the
skill calls and that returns JSON. See [research.md](research.md).

## Technical Context

**Language/Version**: Dart ≥ 3.3 (helper CLI); Markdown (skill + stage prompts)

**Primary Dependencies**: `args`, `yaml` (runtime); `test`, `lints` (dev). External tools
called, not linked: `gh`, `git`, `flutter`, `adb`/`emulator`, `gitleaks`, `firecrawl`.
Installed skills composed: `grilling`, `speckit.*`, `review`, `flutter-dart-code-review`,
`cso`, `security-review`, `firecrawl-search`, `firecrawl-competitive-intel`.

**Storage**: Files — `.claude/feature-factory.yml`, `specs/0NN-*/PIPELINE.state.json` +
rendered `PIPELINE.md`, lock files under `<git-common-dir>/feature-factory/`. GitHub labels
and marked comments.

**Testing**: `dart test` for `ff` (fakes for `gh`/`git`/`adb`/clock/file root), written
first. Skill Markdown validated by the quickstart scenarios and the two pilots.

**Target Platform**: Maintainer's local machine (Windows 11 here; nothing OS-specific in `ff`),
inside Claude Code.

**Project Type**: Developer tooling — a Claude Code skill plus a CLI helper.

**Performance Goals**: `ff` commands return in < 5 s excluding external calls; no targets on
stage duration (dominated by model and emulator time).

**Constraints**: Never merge, push to `main`, deploy to prod, trigger **Promote to Prod**,
or run Terraform `apply` (FR-008). Never deploy a feature branch to dev AWS: pre-merge device
runs use a locally-run API built from the branch, post-merge runs use the dev API. Neither
may point at the prod API (R10). No app-specific values in
the skill (FR-014). Works offline to the extent of reporting `blocked(no-network)` clearly.

**Scale/Scope**: One maintainer; a handful of features in flight; ~15 `ff` commands; 8 stage
prompts.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Principle | Assessment |
|---|---|
| I. Flutter, Android-first | Pass. No app code changes. The factory builds Flutter features and targets the Android emulator. The helper is Dart, keeping the toolchain Flutter-native. |
| II. Repository/service separation | Not applicable to tooling. Features the factory builds are held to it by the code-quality review and the constitution being in every stage prompt. |
| III. Test-first | Pass. `ff` is built test-first (FR-015). Features it builds use `speckit.implement` test-first. Markdown prompts are not code; they are validated by pilots. |
| IV. Local-first, opt-in sync | Pass. No user data touched. Dev-only backend use; prod API explicitly refused for dev runs. |
| V. YAGNI | Pass with one justified item: a helper CLI instead of pure Markdown — needed because FR-015 requires the rules to be testable and SC-003 needs deterministic messages. Two runtime deps (`args`, `yaml`), both required. Deferred: Device Farm, monitoring, cloud runs, `new` command, build cap. |

Workflow rules: its own spec, branch and worktree; per-task commits and pushes (CLAUDE.md).

**Post-design re-check**: Pass — design adds no dependency beyond the above; lock files and
state JSON are the minimum needed for FR-004/FR-011 and the stall rule.

## Project Structure

### Documentation (this feature)

```text
specs/021-feature-factory/
├── spec.md
├── plan.md              # this file
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── ff-cli.md
│   ├── config-schema.md
│   └── github-surface.md
└── tasks.md             # /speckit.tasks
```

### Source Code (repository root)

```text
.claude/skills/feature-factory/
├── SKILL.md                     # entry: parse args, doctor → next → act loop, stop + status line
├── stages/
│   ├── 1-research.md            # Sonnet: decision brief via firecrawl skills
│   ├── 2-spec.md                # Opus: grilling (live) → speckit specify/clarify/plan/tasks/analyze
│   ├── 3-code.md                # Sonnet: speckit.implement + new integration_test/ suite for the feature + a11y guideline tests
│   ├── 4-verify.md              # Haiku: unit/.NET tests, device lock, local API from branch, FULL integration_test/ regression + evidence
│   ├── 5-review.md              # parallel: code (Sonnet), UX (Sonnet), security (Opus)
│   ├── 6-fix.md                 # Opus triage → Sonnet fixer → re-verify; final Opus PR review
│   ├── 7-release.md             # Haiku: post-merge — wait for Deploy to Dev, full regression vs dev, fix loop on failure, Promote to Prod handoff
│   └── setup.md                 # first-run config draft + labels + issue form
├── templates/
│   ├── feature-idea.yml         # copied into .github/ISSUE_TEMPLATE/
│   ├── market-research.md
│   └── gate3-summary.md
└── ff/                          # Dart helper package
    ├── pubspec.yaml
    ├── bin/ff.dart
    ├── lib/
    │   ├── config.dart          # load + validate + doctor checks
    │   ├── run_state.dart       # PIPELINE.state.json model + transitions
    │   ├── pipeline_md.dart     # render PIPELINE.md + status block
    │   ├── gates.dart           # gate command parsing + approver check
    │   ├── labels.dart          # stage ↔ label mapping
    │   ├── fix_loop.dart        # fingerprints, stall rule, cap
    │   ├── locks.dart           # device (emulator) + run locks in git common dir; no dev-backend lock
    │   ├── main_health.dart     # "main has a known regression" hold: set on dev failure, cleared when dev passes
    │   ├── changes.dart         # backend/infra detection from diff (backend → API built + run locally pre-merge)
    │   ├── next.dart            # the next-action decision
    │   ├── github.dart          # gh-backed interface (+ marked comments, idempotent writes)
    │   ├── git.dart             # git/worktree interface
    │   └── process.dart         # command runner seam
    └── test/                    # mirrors lib/, fakes in test/fakes/

.claude/feature-factory.yml      # Food Manager's config (written by setup)
.github/ISSUE_TEMPLATE/feature-idea.yml
src/FoodManager.Flutter/test_driver/integration_test.dart   # screenshot-capable driver (R9), added on first stage 4
```

**Structure Decision**: Everything the plugin will later carry lives under
`.claude/skills/feature-factory/`; the only files outside it are this app's config, the issue
form, and the test driver — exactly the per-app pieces the plugin will create in other repos.

## Build order (for tasks.md)

1. **Skeleton + stage 1 (US1, US2)** — `ff`: config/doctor, setup, run state, labels,
   gates, PIPELINE.md rendering, marked comments, locks, `next`, `status`; skill: SKILL.md
   loop, setup, stage 1. → usable on real ideas (quickstart 1–4).
2. **Stage 2 (US3)** — spec stage prompt; Q&A logging; `/revise` re-run.
3. **Stages 3–6 (US4)** — `changes`, `fix_loop`, device lock, local API runner, full
   regression runner, per-feature suite authoring in 3-code, evidence driver, review/fix
   prompts, PR + Gate 3 summary (blocked while `main_health` is failing).
4. **Stage 7 (US5)** — wait for the Deploy to Dev run for the merge commit, full regression
   against dev, automatic fix loop on failure (+ `main_health` hold), Promote to Prod
   handoff listing every feature in the build.
5. **Pilots** — pilot 1, fix factory bugs, pilot 2, fix, review `PIPELINE.md`s (SC-003).
6. **Docs** — CLAUDE.md: replace `gauntlet-dev` references, add `dart test` for `ff` to the
   Definition of done; RELEASE-CHECKLIST.md unaffected (tooling only).

## Revision 2026-10-02

### Goal

Don't let a change introduce a bug, and catch it with automated UI tests rather than manual
testing. Agent-driven emulator checks (adb + screenshots) are a fallback only, for a
scenario a UI test can't drive, and each one is listed in the Gate 3 summary.

### Layers that stop a regression

| Layer | When | What it catches |
|---|---|---|
| Unit, widget and .NET tests | Stage 4, every run | Logic mistakes |
| New `integration_test/` suite for the feature, written test-first in stage 3 | Stage 4, every run | The new feature not working. The suite stays in the repo and joins the regression suite |
| **Full** `integration_test/` regression suite on the emulator, against the app and a locally-run API built from the branch | Stage 4 and every fix-loop re-verify | Breaking something that already worked |
| Code, UX and security reviews | Stage 5 | Bugs tests don't find: races, missing offline handling, unreported errors |
| API backward-compatibility check | Stage 2 (spec) | New API breaking the app version users have now |
| Full regression suite against the dev deployment | Stage 7, after merge | What only real AWS shows: DynamoDB, permissions, Lambda packaging, API Gateway |

**Any failing test blocks**, including one this feature didn't cause. There's no point
keeping a test that fails, so it is fixed rather than skipped.

### Pre-merge device run (stage 4)

- Takes the device lock (emulator only; the old dev-backend lock is removed).
- Builds and runs the branch's API locally (`Storage:Backend` JSON/SQLite) for every
  pre-merge device run, because the regression suite includes server flows whatever the
  change was. The app is the `dev` flavor pointed at `https://10.0.2.2:5001`.
- Runs every suite in `integration_test/`: `flutter test --flavor dev integration_test/<suite>.dart`.
- No feature branch is ever deployed to dev AWS.

### Gate 3

Unchanged (you merge the PR), with one addition. While `main` has a known regression from
the dev run, **every** feature is held at Gate 3 and the summary says why. Merging more
changes on top of a known failure makes the next failure harder to trace.

### Stage 7 (post-merge), replacing the version-bump release

1. The factory sees the PR is merged and waits for the **Deploy to Dev** run for the merge
   commit. That run gives build number N (100 + run number). If Deploy to Dev fails, the
   factory reports it as blocked with a link to the failing run.
2. It builds the `dev` flavor from that commit, pointed at the dev API, and runs the full
   regression suite on the emulator under the device lock.
3. **If it fails**, the factory marks `main_health` failing, which holds other features at
   Gate 3. It then starts a fix loop automatically: a new fix branch, the fix loop, the
   pre-merge regression run, a PR you merge, Deploy to Dev again and this step again.
4. **If it passes**, the factory clears `main_health` and lists every feature merged since
   the last prod release, each with its dev regression result. Only when all of them pass
   does it give you the exact command and stop:
   `gh workflow run "Promote to Prod" -f build_number=N -f emulator_suites_passed=true`
5. Publishing to users (**Play Store: Update Listing or Publish to Production**) stays
   manual and outside the factory.

### Removed from the old design

- Feature-branch dev deploys, and the `api-dev` branch-policy risk (R11).
- The dev-backend lock, and "redeploy main to dev on release" / `ff unlock` redeploy.
- `bump-version.yml` dispatch, `--bump minor|major`, and the release lock / batch confirm.
  The build number comes from Deploy to Dev; the version name changes only when you edit
  `pubspec.yaml`.
- Stage 7's prod-deploy stop for backend changes. Promote to Prod ships the API and the
  app together from the same commit.

## Risks

| Risk | Mitigation |
|---|---|
| Local API (JSON/SQLite storage) behaves differently from dev AWS (DynamoDB, IAM, Lambda packaging) | Accepted (option b): DynamoDB contract tests cover storage in the Tests check; the post-merge dev regression run catches the rest before prod |
| A bug reaches `main`/dev | Never reaches prod: Promote to Prod handoff only after dev passes; fix loop starts automatically; other features held at Gate 3 until dev is green |
| Full regression suite is slow, and only one run fits the emulator at a time | Accepted for safety; the device lock queues runs and `status` shows who holds it. Suite time is reported in every run so growth is visible |
| A pre-existing failing or flaky test blocks every feature | Intended: any failure blocks. The block message names the failing test and the commit it last passed on, so it is fixed once rather than ignored |
| Screenshot driver flakiness on the emulator | Evidence failures are reported separately from test failures and never alone block the loop; the UX review notes missing evidence |
| Subagents ignore `ff` and write state themselves | Stage prompts end with the exact `ff` calls; the orchestrator re-reads state via `next` after every agent returns and blocks on mismatch |
| Token exhaustion mid-stage | Idempotent writes + state-before-commit ordering (R15); resume via `next` |

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|---|---|---|
| Helper CLI alongside the skill | FR-015 (tested rules), SC-003 (identical, exact messages), FR-004 (idempotence) | Pure Markdown can't be tested and varies run to run |
