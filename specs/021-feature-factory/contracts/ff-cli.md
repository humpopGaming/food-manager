# Contract: `ff` helper CLI

Invoked by the skill as `dart run .claude/skills/feature-factory/ff/bin/ff.dart <command>`.
The skill never reimplements these rules in prose.

## Conventions

- Output: **one JSON object on stdout**, always. Human text only inside JSON fields.
- Exit codes: `0` ok · `2` blocked (JSON has `blocked`) · `3` config/doctor failure ·
  `1` bug in `ff` (JSON has `error`, `stack`).
- Global flags: `--issue <n>`, `--dry-run` (print intended external writes as
  `plannedWrites[]`, perform none), `--repo-root <path>` (default: `git rev-parse
  --show-toplevel`).
- Every command that changes state updates `PIPELINE.state.json`, re-renders
  `PIPELINE.md`, and syncs the status comment, in that order. Commit and push are done by
  `ff commit-log`, never implicitly.

## Commands

| Command | Does | Key output |
|---|---|---|
| `doctor` | Load + validate config, tools, auth, labels (see config-schema.md) | `{ok, problems[]}` |
| `setup [--write]` | Draft config from repo inspection; with `--write`, write it, create labels and `.github/ISSUE_TEMPLATE/feature-idea.yml` | `{configDraft, labelsToCreate[], files[]}` |
| `next --issue n` | Decide what to do now: read label, state, gate comments, PR state, locks | `{action, stage, reason, context}` — see below |
| `begin --issue n` | Stage 1 start: allocate `0NN`, create branch + worktree + spec folder, write initial state | `{specDir, branch, worktree}` |
| `stage-done --issue n --stage s` | Mark stage complete, move label, set `waiting-gate`/`waiting-merge` as applicable | `{label, state}` |
| `event --issue n --stage s --kind k --text t [--details-file f]` | Append a timeline event | `{}` |
| `block --issue n --code c --reason r --next "…" [--details-file f]` | Set blocked, add `factory:blocked` | `{blocked}` |
| `unblock --issue n` | Clear block | `{}` |
| `gate --issue n` | Parse owner comments since the gate; return decision or `none` | `{decision: go|revise|drop|none, notes, commentUrl}` |
| `findings --issue n --add-file f` | Merge triaged findings (JSON) into the fix loop; apply stall + cap | `{round, fixNow[], stalled[], capped: bool}` |
| `round --issue n` | Start the next fix round | `{round}` |
| `lock acquire|release|show --kind device|run --issue n` | Lock handling (research R5) | `{held, holder?, stale?}` |
| `unlock` | Break the device-test lock; return the restore-dev command to run | `{broken, restoreCommand}` |
| `changed --issue n` | Diff vs merge-base: `backendChanged`, `infraChanged`, `deviceSuitesRequired`, unit commands to run | `{…}` |
| `release-check --issue n` | Release lock: other merged-unreleased factory issues on `main`; prod-deploy status | `{others[], prodDeploy}` |
| `commit-log --issue n -m msg` | Commit feature-folder changes and push the branch | `{sha}` |
| `status` | All in-flight features + locks | `{features[], locks[]}` |
| `comment --issue n --kind k --body-file f` | Post-or-edit the marked comment of kind `k` (`research`, `spec`, `status`) | `{commentId, url}` |

## `next` actions

`setup-needed` · `begin` · `run-stage` (with `stage`) · `wait-gate` (with what is awaited) ·
`revise-stage` (with notes) · `drop` · `wait-merge` · `release` · `blocked` (with the
recorded block) · `done` · `held-by-other-session`.

The skill's main loop is: `doctor` → `next` → act → repeat until the action is a wait,
`blocked`, `done` or `held-by-other-session`, then print the status line and stop.

## Status line (printed by the skill at every stop)

```
#42 per-store lists — stage: review (round 2/3) — BLOCKED: same finding survived 2 rounds
  why:  ux: "Delete button has no semantics label" still present after fix round 2
  next: look at PIPELINE.md#round-2, then /feature-factory 42 after fixing or /feature-factory 42 --stage fix
```
