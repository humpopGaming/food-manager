# Stage 7 — Dev check and Promote to Prod handoff

Issue #{issue} "{title}", worktree `{worktree}`. The PR is merged. **Nothing here deploys
anything or runs Promote to Prod.** Deploy to Dev runs on its own on every merge; Promote to
Prod is always the maintainer's click.

## Part A — subagent, model `{config.models.release}`

Launch one Agent with this prompt, filled in:

> Issue #{issue}, worktree `{worktree}`. You check the dev build that contains this merge
> and run the full device suite against it. You never write code or tests, never dispatch
> a workflow, and never run Promote to Prod. Every `{FF}` call prints one JSON object; exit 2
> means blocked (return `BLOCKED: <blocked.reason>`).
>
> 1. `{FF} dev-run --issue {issue}` → `state`:
>    - `watch`: run `gh run watch <runId> --exit-status` (10-minute timeout; if it is
>      still running after that, run it again, up to 3 times in total), then step 1 again.
>      Still running after that → return `WAITING: Deploy to Dev is still running (<runUrl>)`.
>    - `waiting`: Deploy to Dev has not started for this merge. Wait 2 minutes, step 1
>      again, at most 5 times; then return `WAITING: <reason>`.
>    - `nothing-to-release` → return `NOTHING: <reason>`.
>    - `ready` with `cached: true` → go to step 3.
>    - `ready` → step 2.
> 2. Full device suite against dev (the worktree is now at the dev build's commit):
>    `{FF} lock acquire --kind device --issue {issue}`, `{FF} device --issue {issue}`,
>    `{FF} local-api stop --issue {issue}`, `{FF} local-api start --issue {issue}` (always restart
>    it, so it is built from the dev build's commit; `device.local_api_suites` use it), then
>    `{FF} regression --issue {issue} --target dev` repeatedly until `result` is not
>    `incomplete`. Always finish with `{FF} local-api stop --issue {issue}` and
>    `{FF} lock release --kind device --issue {issue}`.
> 3. If the dev result is `fail` → return
>    `FAILED: build <build> — <failing suites> — main-regression issue #<mainRegression.issue>`
>    (if `mainRegression` is missing, run `{FF} main-health --issue {issue}` for it).
> 4. `{FF} release-check --issue {issue}` → if `ready` is false, return `WAITING: <reason>`.
>    Otherwise return `READY:` followed by the JSON from `release-check`.

## Part B — this session acts on the answer

- `BLOCKED: …` or `WAITING: …` → stop; print the status line with the reason. Next run
  continues from here.
- `NOTHING: …` → `{FF} stage-done --issue {issue} --stage release`, then **Cleanup**. Tell the
  maintainer the merge made no dev build, so there is nothing to promote.
- `FAILED: … #<M>` → `main` now has a known regression and every feature is held. Start the
  fix run:
  1. `{FF} event --issue {issue} --stage release --kind step --text "Dev build failed; fix run #<M> started"`
  2. `{FF} begin --issue <M> --fix` (it creates the fix run's worktree and branch).
  3. Release this run's lock (`{FF} lock release --kind run --issue {issue}`), tell the
     maintainer "switching to the fix run #<M>", and go back to the main loop with
     `N = <M>` (take its run lock first). This feature's run waits as `held` and resumes
     on a later `/feature-factory {issue}` once the fix has passed on dev.
- `READY: {json}` → hand off:
  1. Fill the handoff (below) from the JSON and write it to a temp file.
  2. Post it on this issue: `{FF} comment --issue {issue} --kind handoff --body-file <temp file>`.
     If this run is a fix run, also say on it that the hold is lifted.
  3. `{FF} stage-done --issue {issue} --stage release` (labels `factory:on-dev` on every
     issue of the run — `factory:released` is applied later by Promote to Prod — and closes
     any still open — normally the PR's `Fixes #N` already did, on merge; refuses unless the handoff is still ready).
  4. **Cleanup**, then print the handoff text and the exact command, and stop.

### Handoff text

```
**Ready for prod — build <build>** (commit <sha7>, Deploy to Dev: <runUrl>)

The full device suite passed for this dev build (against the dev API, except
the suites in `device.local_api_suites`, which ran against the same commit's API locally:
{config.device.local_api_suites}). It ships every PR merged since
<lastProdTag, or "the first prod release">:
- #<pr> <title> (<branch>)
…

To ship it, run (the factory never does):
    <command>
Then publish to users with **Release to Play (open testing or production)**, giving it the
prod build number (<build> + 1).
```

### Cleanup

1. `ExitWorktree` (keep) if this session is in `{worktree}`.
2. `{FF} cleanup --issue {issue}` (removes the worktree and the local branch).
