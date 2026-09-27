# Data Model: Feature Factory (021)

All state is files plus GitHub. No database. Formats are in [contracts/](contracts/).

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
| `branch` | string | `0NN-<slug>` |
| `worktree` | string | absolute path, from `config.worktrees_dir` |
| `stage` | Stage | current stage |
| `state` | State | see transitions below |
| `blocked` | Blocked? | set only when `state = blocked` |
| `gates` | GateDecision[] | every gate decision acted on |
| `fixLoop` | FixLoop | rounds and findings |
| `statusCommentId` | int? | the one mirrored comment |
| `prNumber` | int? | set once, looked up by branch before creating |
| `backendChanged` | bool? | computed at stage 4 from `config.backend.paths` |
| `release` | Release? | stage 7 bookkeeping |
| `timeline` | Event[] | append-only |

**Stage**: `research` → `spec` → `code` → `verify` → `review` → `fix` → `pr` → `release`.

**State**: `running` | `waiting-gate` | `waiting-merge` | `blocked` | `released` | `dropped`.

**Label ↔ stage completion** (label moves only on completion, FR-005):

| Completed | Label set |
|---|---|
| (issue filed) | `factory:idea` |
| research | `factory:research-done` |
| spec + Gate 2 `/go` | `factory:spec-approved` |
| code started | `factory:in-build` |
| PR opened, loop clean or capped | `factory:ready-to-merge` |
| release done | `factory:released` (issue closed) |
| `/drop` or PR closed unmerged | `factory:dropped` (issue closed) |

`factory:blocked` is **added alongside** the stage label while blocked and removed when it
clears, so the stage label always shows the last completed stage.

### State transitions

```
running ──stage done, gate follows──▶ waiting-gate ──/go──▶ running (next stage)
   │                                       ├──/revise──▶ running (same stage)
   │                                       └──/drop────▶ dropped
   ├──PR opened────────────────────────▶ waiting-merge ──merged──▶ running (release)
   │                                       └──closed unmerged──▶ dropped
   ├──stall / cap / lock / failure─────▶ blocked ──cause cleared + rerun──▶ running
   └──release done─────────────────────▶ released

blocked ──/drop or PR closed──▶ dropped   (a blocked feature can still be abandoned)
```

## Blocked

| Field | Notes |
|---|---|
| `code` | stable id, e.g. `lock-held`, `stall`, `tests-failed`, `config`, `prod-deploy-needed`, `smoke-missing`, `workflow-failed`, `no-network` |
| `reason` | one plain sentence |
| `nextAction` | what the maintainer does, with the exact command where there is one |
| `detailRef` | anchor into `PIPELINE.md` timeline |
| `since` | timestamp |

## GateDecision

`gate` (1 | 2), `command` (`go` | `revise` | `drop`), `notes`, `author`, `commentUrl`,
`commentId`, `at`. A comment id is acted on at most once.

## FixLoop and Finding

**FixLoop**: `round` (0–3), `cap` (from config, default 3), `findings[]`.

**Finding**: `fingerprint` (research R7), `source` (`code-quality` | `ux` | `security` |
`final-review` | `tests`), `severity`, `summary`, `file?`, `triage` (`fix-now` |
`out-of-scope` | `false-positive`), `triageReason`, `sameAs?` (fingerprint), `seenInRounds[]`,
`followUp?` (issue URL or `RELEASE-CHECKLIST.md`).

Validation: a `fix-now` finding whose `seenInRounds` has 2 entries after a fix round →
`blocked(stall)`. `round == cap` with any `fix-now` left → loop ends, left items move to the
Gate 3 summary.

## Release

`bump` (`patch` | `minor` | `major`), `batchedIssues[]` (from the release lock),
`prodDeploy` (`not-needed` | `awaiting` | `confirmed`), `mainSha`, `version`,
`releaseRunUrl`, `releaseUrl`.

## Event (timeline entry)

`at`, `stage`, `kind` (`started` | `step` | `gate` | `finding` | `blocked` | `unblocked` |
`done`), `text`, `details?` (command, exit code, output excerpt ≤ 40 lines, links).

## Locks — `<git-common-dir>/feature-factory/` (never committed)

**DeviceTestLock** `device-test.lock.json`: `issue`, `sessionId`, `since`, `branchOnDev`.
Stale after `config.locks.stale_after_minutes` (default 120): reported, not broken.

**RunLock** `run-<issue>.lock.json`: `issue`, `sessionId`, `since`. Released on every exit
path of `/feature-factory <issue>`.
