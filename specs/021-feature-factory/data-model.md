# Data Model: Feature Factory (021)

All state is files plus GitHub. No database. Formats are in [contracts/](contracts/).
Revised 2026-10-02: no version-bump `Release` record; added the regression run, the dev
run, the run kind and main health.

## FactoryConfig — `.claude/feature-factory.yml` (committed, per app repo)

Schema: [contracts/config-schema.md](contracts/config-schema.md). Loaded and validated by
`ff doctor` at the start of every command. Immutable during a run.

## FeatureRun — `specs/0NN-<slug>/PIPELINE.state.json` (committed)

| Field | Type | Notes |
|---|---|---|
| `schema` | int | `1` |
| `issue` | int | GitHub issue number; unique per repo |
| `slug` | string | kebab-case, from issue title |
| `specDir` | string | `specs/0NN-<slug>` |
| `branch` | string | `0NN-<slug>` (fix runs too, so numbering stays unique) |
| `worktree` | string | absolute path, from `config.worktrees_dir` |
| `kind` | `feature` \| `fix` | `fix` = the run fixing a failed post-merge dev run; starts at `code`; never held. Missing in older files = `feature` |
| `stage` | Stage | current stage |
| `state` | State | see transitions below |
| `blocked` | Blocked? | set only when `state = blocked` |
| `gates` | GateDecision[] | every gate decision acted on |
| `fixLoop` | FixLoop | rounds and findings |
| `statusCommentId` | int? | the one mirrored comment |
| `prNumber` | int? | set once, looked up by branch before creating |
| `backendChanged`, `infraChanged` | bool? | from `ff changed` |
| `regression` | RegressionRun? | the latest full device-suite run (pre-merge or dev) |
| `devRun` | DevRun? | stage 7 bookkeeping |
| `timeline` | Event[] | append-only |

**Stage**: `research` → `spec` → `code` → `verify` → `review` → `fix` → `pr` → `release`.

**State**: `running` | `waiting-gate` | `waiting-merge` | `blocked` | `released` | `dropped`.
**Held** is not a stored state: `next` derives it from main health (below).

**Label ↔ stage completion** (label moves only on completion, FR-005):

| Completed | Label set |
|---|---|
| (issue filed) | `factory:idea` |
| research | `factory:research-done` |
| spec + Gate 2 `/go` | `factory:spec-approved` |
| code started | `factory:in-build` |
| PR opened, full suite green at HEAD, loop clean or capped | `factory:ready-to-merge` |
| dev build passed + Promote to Prod handed over (or a docs-only merge) | `factory:released` (issue closed) |
| `/drop` or PR closed unmerged | `factory:dropped` (issue closed) |

`factory:blocked` is **added alongside** the stage label while blocked and removed when it
clears. `factory:main-regression` is never set or removed by stage moves (see Main health).

### State transitions

```
running ──stage done, gate follows──▶ waiting-gate ──/go──▶ running (next stage)
   │                                       ├──/revise──▶ running (same stage)
   │                                       └──/drop────▶ dropped
   ├──PR opened (full suite green)─────▶ waiting-merge ──merged──▶ running (release)
   │                                       └──closed unmerged──▶ dropped
   ├──stall / cap / lock / failure─────▶ blocked ──cause cleared + rerun──▶ running
   └──dev passed + handoff─────────────▶ released

blocked ──/drop or PR closed──▶ dropped   (a blocked feature can still be abandoned)
```

## Blocked

| Field | Notes |
|---|---|
| `code` | stable id: `lock-held`, `stall`, `tests-failing`, `feature-suite-missing`, `emulator-failed`, `local-api-failed`, `local-api-port-busy`, `infra-apply-needed`, `dev-deploy-failed`, `not-ready-for-prod`, `stage-failed`, `code-stuck`, `no-network`, `not-built` |
| `reason` | one plain sentence |
| `nextAction` | what the maintainer does, with the exact command where there is one |
| `detailRef` | anchor into `PIPELINE.md` timeline |
| `since` | timestamp |

## GateDecision

`gate` (1 | 2), `command` (`go` | `revise` | `drop`), `notes`, `author`, `commentUrl`,
`commentId`, `at`. A comment id is acted on at most once.

## FixLoop and Finding

**FixLoop**: `round` (0 until the first `ff round`, then 1–cap), `findings[]`.

**Finding**: `fingerprint` (research R7), `source` (`code-quality` | `ux` | `security` |
`final-review` | `tests`), `severity`, `summary` (latest wording), `file?`, `triage`
(`fix-now` | `out-of-scope` | `false-positive`), `triageReason`, `seenInRounds[]`,
`followUp?` (issue URL or the release checklist).

Validation: a `tests` finding is always `fix-now`; `out-of-scope` needs `followUp`;
`false-positive` needs `triageReason`. A `fix-now` finding seen in `stall_rounds` rounds →
`blocked(stall)`. `round == cap` with `fix-now` left → loop ends; leftovers go in the Gate 3
summary, except failing tests, which block.

## RegressionRun (research R17)

`target` (`pre-merge` | `dev`), `sha`, `url` (the API the app used), `build?`, `suites[]`
(every `*_test.dart` under `device.suites`), `results[]` (`suite`, `passed`, `durationMs`,
`failure` ≤ 40 lines), `startedAt`. **Result**: `pass` only when every suite ran and passed;
`incomplete` while some have no result; `fail` on any failure or when there are no suites.
A run at a different commit or URL starts fresh.

## DevRun (research R12)

`mergeSha`, `build` (offset + dev workflow run number), `sha` (the build's commit),
`runUrl`, `result` (`pending` | `pass` | `fail` | `none` = docs-only merge, no dev build),
`handedOff`.

## Main health (research R18) — on GitHub

One open issue labelled `factory:main-regression`, opened by `ff regression --target dev`
on a failure (body: build, commit, failing suites and output, the feature that found it) and
closed by the next passing dev run. While it is open, every feature run except the fix run
is held at Gate 3, and features whose dev run failed wait for it.

## Event (timeline entry)

`at`, `stage`, `kind` (`started` | `step` | `gate` | `qa` | `finding` | `blocked` |
`unblocked` | `done`), `text`, `details?` (command, exit code, output excerpt ≤ 40 lines,
links).

## Shared files — `<git-common-dir>/feature-factory/` (never committed)

- **DeviceTestLock** `device-test.lock.json`: `issue`, `sessionId`, `since`. Emulator only.
  Stale after `config.locks.stale_after_minutes` (default 120): reported, not broken.
- **RunLock** `run-<issue>.lock.json`: `issue`, `sessionId`, `since`. Released on every exit
  path of `/feature-factory <issue>`.
- **LocalApi** `local-api.json` (+ `local-api.log`): `pid`, `issue`, `worktree`,
  `startedAt` of the branch API started by `ff local-api start`.
- **DevRuns** `dev-runs.json`: per build — `sha`, `passed`, `issue`, `at`; per suite — the
  last build and commit on `main` where it passed (`lastPassedOnMain`). Lets features in the
  same build reuse one run.
