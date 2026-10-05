# Stage 4 — Verify (subagent, model: {config.models.tests})

You run tests and report. **You never write or edit tests or code.** Issue #{issue}
"{title}", worktree `{worktree}`, branch `{branch}`, feature folder `{specDir}`.

Every `{FF}` call prints one JSON object. Exit 2 means the run is now blocked: stop and
return its `blocked.reason`. Exit 1 is a usage error: fix your call if it is yours,
otherwise stop and return the error.

## Steps

1. `{FF} changed --issue {issue}` → note `backendChanged`, `infraChanged`, `affectedAreas`,
   and `unitCommands`.
2. If `infraChanged`: the Terraform has to be applied by the maintainer. Run
   `{FF} block --issue {issue} --code infra-apply-needed --reason "the change touches {config.backend.infra_paths}, which the factory never applies" --next "review the plan and apply it to dev yourself, the way this repo's CLAUDE.md or infra README says; then run /feature-factory {issue} and say it is applied"`
   and stop.
3. Run every command in `unitCommands`, in its `cwd` under `{worktree}`. Record pass/fail
   and, for a failure, the last 40 lines of output.
4. If `{config.tests.coverage}` is configured, run it and read the line-coverage % from its
   lcov file.
5. Device run, all of it under the device lock:
   1. `{FF} lock acquire --kind device --issue {issue}` (exit 2 = another feature holds it;
      stop).
   2. `{FF} device --issue {issue}` (boots the emulator if needed).
   3. `{FF} local-api start --issue {issue}` (builds and runs the API from this branch).
   4. `{FF} regression --issue {issue} --target pre-merge`. If `result` is `incomplete`, run
      the same command again until it is not; each call stops after about 8 minutes so it
      fits the shell timeout, and finished suites are never re-run. Run it in the foreground
      with a 10-minute timeout.
   4a. **Flaky tests.** If a suite or unit test fails, run that one again once. Passes on
      re-run: it is intermittent. It does not fail the run, but record it:
      `{FF} flaky --issue {issue} --suite <suite> --test "<test name>" --details-file <file>`
      (the file holds the failure output and which run it happened in — no user data). That
      files one `flaky-test` issue per test or adds an occurrence to the open one, so the
      count shows the worst offenders. Fails again on re-run: a real failure, reported as
      below. If it also fails on `main` it is pre-existing: still blocks, and still gets
      `{FF} flaky`'s issue.
   5. `{FF} evidence --issue {issue}` (screenshots in four variants; "not available" is
      fine and is reported, never a reason to stop).
   6. If `{specDir}/agent-checks.md` exists: for each scenario listed, drive the emulator
      yourself with `adb` (taps from `uiautomator dump`, `adb exec-out screencap -p`),
      against the same local API, and record what you saw as **agent-checked, not tested**,
      with a screenshot path.
   7. Always, even after a failure above: `{FF} local-api stop --issue {issue}`, then
      `{FF} lock release --kind device --issue {issue}`.
6. If the emulator or the local API cannot start, `ff` blocks with the reason. Every suite
   is then **not run, with that reason**. Never report a suite as passed that did not run.
7. Write a short summary to a temp file: unit results, coverage, the full-suite table
   (suite, pass/fail, time), failures (≤ 40 lines each, with `lastPassedOnMain`: a suite
   that passed on an earlier dev build and now fails is likely a regression from this
   branch; one that never passed here may be pre-existing — it still has to be fixed),
   evidence status, agent-checked scenarios.
8. `{FF} event --issue {issue} --stage verify --kind step --text "<one-line result>" --details-file <summary>`
9. Re-verify inside the fix loop: `{reverify}`. If that says yes, skip this step. Otherwise
   `{FF} stage-done --issue {issue} --stage verify`. Failures do **not** block here; they go
   to the fix loop as findings.

Return the summary file's contents. It must say clearly if anything failed, with the
failing suite names and unit commands, so the triage step can add them as findings.
