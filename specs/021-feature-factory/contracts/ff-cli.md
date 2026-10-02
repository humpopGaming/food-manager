# Contract: `ff` helper CLI

Invoked by the skill as `dart run .claude/skills/feature-factory/ff/bin/ff.dart <command>`.
The skill never reimplements these rules in prose.

## Conventions

- Output: **one JSON object on stdout**, always. Human text only inside JSON fields.
- Exit codes: `0` ok · `2` blocked (JSON has `blocked`) · `3` config/doctor failure ·
  `1` usage error or bug in `ff` (JSON has `error`; a bug also has `stack`).
- Global flags: `--issue <n>`, `--dry-run` (print intended external writes as
  `plannedWrites[]`, perform none), `--repo-root <path>` (default: `git rev-parse
  --show-toplevel`), `--session <id>`.
- Every command that changes state updates `PIPELINE.state.json`, re-renders
  `PIPELINE.md`, and syncs the status comment, in that order. Commit and push are done by
  `ff commit-log`, never implicitly.
- Nothing in `ff` deploys, dispatches a workflow, merges, or runs Promote to Prod.

## Commands

| Command | Does | Key output |
|---|---|---|
| `doctor` | Validate config, tools (incl. the `local_api.start` tool), auth, labels, issue form | `{ok, problems[]}` |
| `setup [--write]` | Draft config from the repo (workflows found by `name:`); with `--write`, write it, the issue form and missing labels | `{configDraft, todo[], labelsToCreate[], files[]}` |
| `next --issue n` | Decide what to do now (see below); records a gate `/go` or `/revise` first | `{action, stage, reason, notes, run, qa?, resumeTask?, mainRegression?}` |
| `begin --issue n [--fix]` | Create worktree, branch `0NN-<slug>`, spec folder, state. `--fix`: a fix run for a `factory:main-regression` issue, starting at `code`, with `fix.md` | `{created, specDir, branch, worktree, kind, stage}` |
| `stage-done --issue n --stage s [--pr n]` | Mark the stage complete. Refuses (exit 2): `code` without the feature suite; `pr` without a full-suite pass at HEAD; `release` before the handoff is ready | `{stage, state}` |
| `event --issue n --stage s --kind k --text t [--details-file f]` | Append a timeline event | `{}` |
| `block --issue n --code c --reason r --next "…" [--details-file f]` | Set blocked, add `factory:blocked` | `{blocked}` (exit 2) |
| `unblock --issue n` | Clear a block | `{state}` |
| `gate --issue n` | Read the gate decision, change nothing | `{decision, notes, commentUrl, ignored[], rejected[]}` |
| `comment --issue n --kind k --body-file f [--on-pr]` | Post-or-edit the marked comment of kind `k` | `{commentId, target}` |
| `commit-log --issue n -m msg` | Commit the feature folder and push the branch | `{sha}` |
| `drop --issue n --reason r` | Close the issue, record why, remove worktree and branch | `{dropped, reason}` |
| `lock acquire\|take-over\|release\|show --kind device\|run --issue n` | Lock handling (research R5); device lock held by another issue → exit 2 | `{acquired, holder?}` |
| `changed --issue n` | Diff vs merge-base with `origin/main` | `{backendChanged, infraChanged, affectedAreas[], unitCommands[], base}` |
| `device --issue n` | Running emulator, or boot the AVD and wait (never a phone) | `{serial}` |
| `local-api start\|stop\|status --issue n` | The branch's API on this machine (research R11); port already answering → exit 2 | `{ok, url, reused}` / `{stopped}` / `{running}` |
| `regression --issue n --target pre-merge\|dev [--budget-minutes 8] [--fresh]` | The **full** device suite (research R17). Needs the device lock; pre-merge needs the local API, dev needs `dev-run` first. Dev results set/clear main health | `{result: pass\|fail\|incomplete, sha, url, build, suites[], remaining[], totalMinutes, failed[{suite, failure, lastPassedOnMain}], mainRegression?}` |
| `evidence --issue n` | Feature suite in 4 variants with screenshots + a11y dumps (research R9) | `{available, reason, variants, failure}` |
| `round --issue n` | Start the next fix round; at the cap, says so and does not move | `{round, cap, capped}` |
| `findings --issue n --add-file f` | Merge triaged findings; stall → exit 2; a failing test triaged as anything but fix-now → exit 1 | `{round, fixNow[], stalled[], capped}` |
| `open-pr --issue n --title t --body-file f` | Open (or find) the PR and post the Gate 3 summary on it; refused without a full pass at HEAD | `{pr}` |
| `dev-run --issue n` | Find the dev build containing the merge; check out its commit (research R12) | `{state: ready\|watch\|waiting\|failed\|nothing-to-release, build, sha, runUrl, runId, cached, result}` |
| `release-check --issue n` | Is the Promote to Prod handoff ready? (research R13) | `{ready, reason, build, sha, prs[], lastProdTag, command}` |
| `main-health --issue n` | The open `factory:main-regression` issue, if any | `{mainRegression}` |
| `status` | Every feature in flight, ideas not started, main health, locks | `{mainRegression, deviceLock, localApi, features[], ideas[]}` |
| `unlock` | Break the device lock; stop a local API left running | `{broken, localApiStopped}` |
| `cleanup --issue n` | Remove a released or dropped feature's worktree and local branch | `{removed}` |

## `next` actions

`setup-needed` · `begin` · `run-stage` (with `stage`) · `revise-stage` (with notes) ·
`wait-gate` (with what is awaited) · `wait-merge` · `held` (main has a known regression:
a ready PR is not invited to merge, and a feature whose dev run failed waits for the fix;
never for the fix run itself) · `release` (PR merged → stage 7) · `drop` · `blocked` (with
the recorded block) · `done` · `held-by-other-session`.

The skill's main loop is: `doctor` → `next` → act → repeat until the action is a wait,
`held`, `blocked`, `done` or `held-by-other-session`, then print the status line and stop.

## Status line (printed by the skill at every stop)

```
#42 per-store lists — stage: fix (round 2/3) — BLOCKED: same finding survived 2 rounds
  why:  ux: "Delete button has no semantics label" still present after fix round 2
  next: look at PIPELINE.md#…, then /feature-factory 42 after fixing or /feature-factory 42 --stage fix
```
