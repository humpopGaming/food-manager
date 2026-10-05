# Stage 6 — Fix loop, final review and PR (this session drives it)

Issue #{issue} "{title}", worktree `{worktree}`, branch `{branch}`, feature folder
`{specDir}`. The loop ends when the full device suite passes at HEAD and no fix-now finding
is left, or when `ff` stops it (stall → blocked; cap → leftovers go in the Gate 3 summary).
If the run's stage is already `pr`, start at **PR**.

## The loop — repeat until clean

Start with the newest `{specDir}/findings/round-<r>.raw.json` (`r` = `fixLoop.round` in
`{specDir}/PIPELINE.state.json`).

1. **Triage** — Agent, `model: {config.models.triage}`:
   > Triage the review findings for issue #{issue} in `{worktree}`. Raw findings:
   > `{specDir}/findings/round-<r>.raw.json`. Earlier findings, with fingerprints:
   > `fixLoop.findings` in `{specDir}/PIPELINE.state.json`. For each raw finding decide
   > `triage`:
   > - `fix-now` — a real problem in the changed code, **or a consequence of the change**:
   >   anything the change made wrong, stale, dead or oversized (a layout sized for removed
   >   content, a doc/fallback describing removed behaviour, an unreachable branch, a test
   >   built on the old shape). Also any failing test (source `tests` is always fix-now, even
   >   if pre-existing — there is no point keeping a failing test). If the finding would
   >   disappear were the change reverted, it is a consequence: fix-now, never an issue;
   > - `out-of-scope` — real, and it would exist even with the change reverted (so it is
   >   independent of the diff). Say in `triageReason` why it is independent. Set `followUp`: if it must be
   >   fixed before release, append one line to `{config.app.release_checklist}` and set
   >   `followUp` to that file's name; otherwise create an issue with
   >   `gh issue create --title "<summary>" --body "<details, found by Feature Factory #{issue}>"`
   >   and set `followUp` to its URL. A new bug issue then needs triage like any other: run
   >   the `bug-triage` skill on it yourself (you hold the context), put any question for
   >   the maintainer to them directly, and leave the approval label to them;
   > - `false-positive` — not a problem. Set `triageReason` to one sentence saying why.
   > If a raw finding is an earlier finding reworded, set `sameAs` to that fingerprint.
   > Write the raw findings plus your fields as a JSON array to
   > `{specDir}/findings/round-<r>.json`, commit it (and the release checklist if changed)
   > and push `{branch}`. Return the file path.
2. `{FF} findings --issue {issue} --add-file {specDir}/findings/round-<r>.json`
   - exit 2 (`stall`): the same finding survived the rounds. Stop; the block says what.
   - exit 1: the triage broke a rule (e.g. a test triaged as false positive). Send the
     error back to the triage agent once, then run this step again.
   - otherwise note `fixNow` and `capped`.
3. If `fixNow` is empty, go to **Final review**.
4. If `capped`: the remaining findings go in the Gate 3 summary, in full. If any of them is
   a failing test, the PR cannot be opened (step PR.3 refuses). Stop with
   `{FF} block --issue {issue} --code tests-failing --reason "the fix loop hit its cap with failing tests: <names>" --next "fix them by hand or adjust the spec, then /feature-factory {issue} --stage fix"`.
   Otherwise go to **Final review**.
5. **Fix** — Agent, `model: {config.models.fixer}`:
   > Fix these findings for issue #{issue} in `{worktree}` (branch `{branch}`): <paste the
   > fixNow list, with each finding's file and, for tests, the failure output from
   > `PIPELINE.md`>. Follow `CLAUDE.md` and `{config.app.constitution}`. When behaviour
   > changes, write the failing test first. Never weaken, skip or delete a test to make it
   > pass. One commit per finding (`fix({issue}): <what>`), push `{branch}`. Return what you
   > changed, one line per finding.
6. `{FF} round --issue {issue}` → the new round `r`.
7. **Re-verify** — run `stages/4-verify.md` as a subagent exactly as in stage 4, with
   `{reverify}` = yes (it skips its final `stage-done`).
8. **Re-review** — run only the reviewers from `stages/5-review.md` step 3 that reported
   fix-now findings last round, plus the tests findings from step 7 (`5-review.md` step 4).
   Write them to `{specDir}/findings/round-<r>.raw.json`. Go back to step 1.

## Final review

1. Agent, `model: {config.models.final_review}`:
   > Review the whole PR for issue #{issue}: `git diff origin/main...HEAD` in `{worktree}`,
   > against `{specDir}/spec.md` if it exists (does it do what the spec says, all acceptance
   > scenarios covered by tests?) — for a `fix`/`bug` run with no `spec.md`, against
   > `{specDir}/fix.md` instead (does it fix what fix.md describes, with a regression test?)
   > — the constitution, and `CLAUDE.md`. Use the `review` skill in report-only mode. Return
   > only a JSON array of findings as in `5-review.md`, with source `final-review`.
2. If it reports anything and the cap allows another round: `{FF} round --issue {issue}`,
   write `round-<r>.raw.json`, and go to the loop's step 1 for one more pass.
3. When clean (or capped without failing tests): `{FF} stage-done --issue {issue} --stage fix`.

## PR

For a batch, `{FF} open-pr` adds a `Fixes #N` line for every bug on the branch, so the merge
closes them all. Do not add them by hand, and do not close issues yourself before the merge.

1. `{FF} main-health --issue {issue}`. If `mainRegression` is set and this run's kind is not
   `fix`, the summary starts with the HELD note from the template.
2. Fill `templates/gate3-summary.md` (main checkout) from `PIPELINE.md`, the stage 4 summary,
   the findings files and `spec.md` — for a `fix`/`bug` run with no `spec.md`, section 1
   ("What changed") summarizes `fix.md`'s root cause and the commit instead of user stories.
   Write it to a temp file.
3. `{FF} open-pr --issue {issue} --title "<issue title>" --body-file <temp file>` → `pr`.
   It refuses (exit 2) unless the full device suite passed at HEAD.
4. `{FF} stage-done --issue {issue} --stage pr --pr <pr>`
5. `{FF} commit-log --issue {issue} -m "docs({issue}): PR #<pr> ready for Gate 3"`
