# Implementation Plan: Feature Factory

**Branch**: `021-feature-factory` | **Date**: 2026-09-27 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/021-feature-factory/spec.md`

## Summary

A Claude Code skill, `feature-factory`, that runs a GitHub-issue idea through research, spec,
test-first code, device verification, parallel reviews, a triage-and-fix loop, a PR, and a
release to the Play internal track — stopping only at three maintainer decisions or at a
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

**Constraints**: Never merge, push to `main`, deploy to prod, or run Terraform `apply`
(FR-008). Dev device runs must never point at the prod API (R10). No app-specific values in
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
│   ├── 3-code.md                # Sonnet: speckit.implement + a11y guideline tests + evidence test
│   ├── 4-verify.md              # Haiku: unit tests, lock, dev deploy, device suites × 4 variants
│   ├── 5-review.md              # parallel: code (Sonnet), UX (Sonnet), security (Opus)
│   ├── 6-fix.md                 # Opus triage → Sonnet fixer → re-verify; final Opus PR review
│   ├── 7-release.md             # Haiku: release lock, prod stop, bump + release workflows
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
    │   ├── locks.dart           # device + run locks in git common dir
    │   ├── changes.dart         # backend/infra/device-suite detection from diff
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
3. **Stages 3–6 (US4)** — `changes`, `fix_loop`, device lock + dev deploy, evidence driver,
   review/fix prompts, PR + Gate 3 summary.
4. **Stage 7 (US5)** — `release-check`, prod stop + smoke check, workflow dispatch + watch.
5. **Pilots** — pilot 1, fix factory bugs, pilot 2, fix, review `PIPELINE.md`s (SC-003).
6. **Docs** — CLAUDE.md: replace `gauntlet-dev` references, add `dart test` for `ff` to the
   Definition of done; RELEASE-CHECKLIST.md unaffected (tooling only).

## Risks

| Risk | Mitigation |
|---|---|
| `api-dev` environment refuses feature-branch deploys (R11) | `doctor` checks the branch policy; fallback `deploy-code.ps1 -Env dev`; verified in pilot 2 |
| Screenshot driver flakiness on the emulator | Evidence failures are reported separately from test failures and never alone block the loop; the UX review notes missing evidence |
| Subagents ignore `ff` and write state themselves | Stage prompts end with the exact `ff` calls; the orchestrator re-reads state via `next` after every agent returns and blocks on mismatch |
| Token exhaustion mid-stage | Idempotent writes + state-before-commit ordering (R15); resume via `next` |

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|---|---|---|
| Helper CLI alongside the skill | FR-015 (tested rules), SC-003 (identical, exact messages), FR-004 (idempotence) | Pure Markdown can't be tested and varies run to run |
