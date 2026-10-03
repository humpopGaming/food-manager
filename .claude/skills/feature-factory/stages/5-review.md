# Stage 5 — Reviews (this session launches three reviewers in parallel)

Issue #{issue} "{title}", worktree `{worktree}`, branch `{branch}`, feature folder
`{specDir}`. Subagents cannot start subagents, so **you** run this stage.

1. `{FF} round --issue {issue}` → note `round` (the first time, 1).
2. `{FF} changed --issue {issue}` → `base` (the merge-base with `origin/main`).
3. Launch these three Agents **in one message**, so they run at the same time. Each one
   only reports, never edits files, never asks questions, and returns **only** a JSON
   array of findings:
   `[{"source": "<code-quality|ux|security>", "severity": "<high|medium|low>", "summary": "<one sentence>", "file": "<path or null>", "rule": "<rule or check name, or null>"}]`
   (`[]` if there is nothing to report).

   - **Code quality** — `model: {config.models.review_code}`:
     > Review the diff `git diff {base}...HEAD` in `{worktree}` for issue #{issue}. Use
     > the `review` and `flutter-dart-code-review` skills in report-only mode. Check it
     > against the constitution `{config.app.constitution}` (pages bind only; logic and
     > persistence in services; test-first; YAGNI; local-first), `{specDir}/plan.md`,
     > `CLAUDE.md` (no-network behaviour, error reporting, ubiquitous language in
     > `CONTEXT.md` if present), and the spec's acceptance scenarios. Look for real bugs:
     > null handling, async races, leaks, unhandled errors, missing tests for behaviour.
     > Do not report style nits a formatter would fix. Source: `code-quality`.
   - **UX and accessibility** — `model: {config.models.review_ux}`:
     > Review the user-facing change for issue #{issue} in `{worktree}`: the diff
     > `git diff {base}...HEAD` under `{config.app.flutter_dir}/lib`, and the evidence in
     > `{specDir}/evidence/` (PNG screenshots at 1×/2× text, light/dark, and `.a11y.xml`
     > accessibility dumps). Check against `{config.app.design_doc}` (colours, type,
     > spacing, radii, components) and WCAG 2.1 AA: contrast, 48dp tap targets, labels for
     > icon buttons, text that survives 200% scale without clipping, focus order, and
     > states (loading, empty, error, offline). If evidence is missing, report that as one
     > finding and review the code alone. Source: `ux`.
   - **Security** — `model: {config.models.security}`:
     > Security review of `git diff {base}...HEAD` in `{worktree}` for issue #{issue}. Use
     > the `security-review` skill (and `cso` if available) in report-only mode. Also run
     > `{config.tests.analyze}` and `{config.tests.secret_scan}` (substitute `{base}`) and
     > include every problem they report. Check for secrets, user data in logs or error
     > reports, unauthenticated endpoints, and anything pointing at the prod API from dev
     > code. Source: `security`.

4. From stage 4's summary (or the latest `{FF} regression` output in `PIPELINE.md`), add
   one finding per failing suite or unit command:
   `{"source": "tests", "severity": "high", "summary": "<suite or command> fails: <first failing assertion>", "file": "<suite path>", "rule": null}`.
   Any failing test is fix-now, even if this change did not cause it.
5. Write all findings, unchanged, to `{specDir}/findings/round-<round>.raw.json`.
6. `{FF} event --issue {issue} --stage review --kind step --text "Round <round>: <n> code-quality, <n> ux, <n> security, <n> tests"`
7. `{FF} stage-done --issue {issue} --stage review`
8. `{FF} commit-log --issue {issue} -m "docs({issue}): review round <round> findings"`
