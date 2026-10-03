# Feature Specification: Feature Factory — idea-to-release pipeline for Flutter + AWS apps

**Feature Branch**: `021-feature-factory`
**Created**: 2026-09-27
**Status**: Draft (design settled in a maintainer grilling session 2026-09-27, revised in a
second session 2026-10-02, see Decisions)

> **Revision 2026-10-02.** The repo's release process changed: merging to `main` now runs
> **Deploy to Dev** automatically, prod is the manual **Promote to Prod** workflow, and the
> build number comes from the pipeline (no version bump). The maintainer's goal for testing
> is now explicit: stop a change from introducing a bug, using automated UI tests rather
> than manual testing. So the factory runs the **full** emulator regression suite before
> every merge and again on dev after it, never deploys a feature branch to dev, and stops at
> a Promote to Prod handoff. The text below is updated to match.

**Why**: Every feature today needs the maintainer to drive research, spec, implementation,
review, test, security and release by hand, one Claude call at a time. Feature Factory is a
single, manually-triggered Claude Code skill that runs an idea through all of those stages,
enforcing the repo's quality bar (test-first, reviews, device verification, the Definition of
done), and stopping only at three human decisions. The maintainer focuses on ideas and on
reviewing output.

It is **developer tooling, not an app feature**: no change to the Food Manager app, its
data, or its users. It is built and proven here (Food Manager is the test app), then
extracted to its own Claude Code plugin so any Flutter + AWS app repo can use it.

Origin: the "Android Feature Pipeline Agent" handover document. Its Kotlin / Gradle /
Detekt parts, its `agents/*.py` files, and its Slack, Notion and daemon ideas do not apply.

## Decisions (maintainer, 2026-09-27)

**Shape**
- One skill, `feature-factory`, one command: `/feature-factory <issue>` resumes the feature
  from wherever it stopped. Also `/feature-factory status`, `/feature-factory <issue> --stage
  <name>` (re-run one stage), `/feature-factory unlock` (frees the emulator lock).
- Runs **locally**, started by hand. No cloud routines, no daemon, no background polling.
- Composes installed skills; builds no new reviewers. `gauntlet-dev` is deprecated and not
  used.
- Lives in this repo at `.claude/skills/feature-factory/` for v1; extracted to its own
  plugin repo (bundling `grilling`, `flutter-dart-code-review`, `domain-modeling`) after v1
  is done. Nothing app-specific is hardcoded — everything comes from the per-app config.

**Intake and state**
- Ideas are **GitHub Issues**, filed from an issue form (`feature-idea.yml`: Problem and
  Idea required; What good looks like, Notes optional), auto-labelled `factory:idea`. The
  Notion Work items board stays bugs-only (`bug-fixer`) and is not touched.
- Labels: `factory:idea`, `factory:research-done`, `factory:spec-approved`,
  `factory:in-build`, `factory:ready-to-merge`, `factory:released`, `factory:blocked`,
  `factory:dropped`. A label moves only when a stage **completes**. Plus
  `factory:main-regression` on the one issue that tracks a failed post-merge dev run (see
  Shared resources).
- Progress inside a stage is read from the work itself (files present, `tasks.md`
  checkboxes, one commit per task). No Claude memory file is used for run state.
- Run log: `specs/0NN-<feature>/PIPELINE.md`, committed and pushed after each step — a
  status block at the top (stage, state, blocked-because, next action) then a timeline. It is
  the source of truth; one "Pipeline status" comment on the issue mirrors it and is edited in
  place, never re-posted.
- The feature's worktree, branch, `specs/0NN-*` folder and `PIPELINE.md` are created by the
  factory at the start of stage 1 (not via `new-feature`, which is not portable). No
  per-feature app-version reservation; the build number comes from Deploy to Dev.

**Gates** (the only points the pipeline waits for the maintainer)
- Gate 1 (after research) and Gate 2 (after spec): a comment from the repo owner starting
  with `/go [notes]`, `/revise <feedback>` or `/drop <reason>`. Commands from anyone else
  are ignored. No command since the gate → report "waiting" and stop.
- Gate 3: the maintainer **merges the PR themselves**; the merge is the approval (GitHub
  does not allow approving your own PR). The agent never merges and never pushes to `main`.
  While `main` has a known regression (the post-merge dev run failed), **every** feature is
  held at Gate 3, and the summary says why, until the fix is merged and dev passes again.

**Stopping regressions** (2026-10-02)
- Goal: a change must not introduce a bug, and automated UI tests catch it, not manual
  testing. The maintainer does not test by hand before merge. An agent driving the emulator
  (adb + screenshots) is a fallback only, for a scenario a UI test can't drive, and each one
  is listed in the Gate 3 summary.
- Every feature gets its own new `integration_test/` suite, written test-first in stage 3.
  It stays in the repo and becomes part of the regression suite for every later feature.
- Every run executes the **full** `integration_test/` regression suite, not only the suites
  related to the change.
- **Any failing test blocks**, including one this feature didn't cause. A failing test is
  fixed, never skipped.
- Before merge, the suite runs against the app and a locally-run API built from the branch.
  No feature branch is ever deployed to dev AWS.
- What only real AWS shows (DynamoDB, permissions, Lambda packaging, API Gateway) is caught
  after merge: the factory reruns the full suite against the automatic dev deployment, and
  prod is never offered until it passes. A bug can reach `main` and dev, never prod.

**Stages (v1 = 1–7)**
1. **Research** (Sonnet): a one-page decision brief `market-research.md` — verdict
   (build / reshape / drop) first; 3–5 comparable apps with links; user voice from Play
   reviews / Reddit; fit against the constitution and `DESIGN.md` plus size S/M/L; open
   questions for stage 2. Budget: at most 15 pages fetched.
2. **Spec** (Opus): `grilling` then `speckit.specify` / `clarify` / `plan` / `tasks` /
   `analyze`, with questions answered **live in the session**, one at a time. Q&A logged in
   `PIPELINE.md`; finished spec posted to the issue for Gate 2. For backend changes the spec
   must confirm backward compatibility with the app version currently live.
3. **Code** (Sonnet): `speckit.implement`, test-first, one commit per task. Writes a new
   `integration_test/` suite for the feature covering its `quickstart.md` scenarios. Every
   new screen gets Flutter accessibility guideline widget tests (tap target, text contrast,
   labelled tap targets).
4. **Tests and device evidence** (Haiku runs and reports; it writes no tests): unit test
   commands from config; take the device-test lock; build and run the branch's API locally;
   run the **full** `integration_test/` suite on the emulator against it, and any failure
   blocks; capture `quickstart.md` scenario screenshots at 1× and 200% text, light and dark,
   and an accessibility-tree dump; compute coverage; summarise failures.
5. **Reviews, in parallel**: code quality (Sonnet: `review`, `flutter-dart-code-review`),
   UX/accessibility (Sonnet: code + stage 4 evidence against `DESIGN.md` and WCAG 2.1 AA),
   security (Opus: `cso` / `security-review`, plus the configured static analysis and secret
   scan).
6. **Fix loop**: Opus triages every finding as *fix now*, *out of scope* (→ follow-up issue,
   or `RELEASE-CHECKLIST.md` if it blocks release) or *false positive* (logged with reason);
   Sonnet fixes; tests and affected reviews re-run. Stops as `blocked` if the same finding
   survives 2 rounds or the same test fails the same way twice; hard cap 3 rounds, after which
   what remains goes into the Gate 3 summary. Then a final **Opus review of the whole PR**.
   PR opened with a Gate 3 summary: review results, tests + coverage, security, screenshots,
   and exactly which device suites ran or did not run (per the Definition of done).
7. **Dev check and prod handoff** (Haiku), after the maintainer merges:
   1. Wait for the **Deploy to Dev** run for the merge commit, which gives build number N.
      If it fails, block with the run link.
   2. Build the `dev` flavor from that commit against the dev API and run the **full**
      `integration_test/` suite on the emulator.
   3. **Fails** → mark `main` as having a known regression, which holds every feature at
      Gate 3. Then start a fix loop automatically: a new fix branch, the fix loop, the
      pre-merge regression run, a PR the maintainer merges, Deploy to Dev again and this
      stage again.
   4. **Passes** → clear the hold. List every feature merged since the last prod release,
      each with its dev regression result. Only when all pass, give the exact command and
      **stop**: `gh workflow run "Promote to Prod" -f build_number=N -f
      emulator_suites_passed=true`. The factory never runs it.
   5. Publishing to users (**Play Store: Update Listing or Publish to Production**) stays
      manual.

**Models**: Sonnet = research, code, in-loop reviews, fixer. Opus = spec, security review,
triage, final PR review. Haiku = running tests, status/log updates, watching Deploy to
Dev. Each stage is a subagent with its model set explicitly; the mapping lives in the
config.

**Shared resources**
- Many features may be in flight; each feature is driven by one session at a time, which
  enters that feature's worktree.
- One **device-test lock** covers the emulator only. Every emulator run takes it: stage 4,
  every fix-loop re-verify, and the post-merge dev run in stage 7. It records holder and
  time; `status` shows it; `unlock` frees it. There is no dev-backend lock, because feature
  branches never go to dev.
- **Main health**: a single repo-wide flag, set when the post-merge dev run fails and
  cleared when it passes. While set, every feature is held at Gate 3.
- Agents never deploy to prod, never run Promote to Prod, and never run Terraform `apply`;
  infra changes stop the run with the exact commands.

**Config**: `.claude/feature-factory.yml` per app repo (app paths, worktrees dir, test
commands, device AVD and suites, local API command, dev API URL, Deploy to Dev and Promote
to Prod workflow names, model map). Checked
at startup with an exact fix-it message for anything missing (paths, AVD, workflows, `gh`
auth, firecrawl). If absent, drafted from the repo and confirmed with the maintainer; the
same first-run step creates the issue form and labels.

**Out of scope for v1** (each a later spec): AWS Device Farm, staged production rollout,
post-release monitoring / auto-rollout, Slack notifications, cloud or scheduled execution,
Notion intake, a `/feature-factory new` command, a cap on features in build.

## User Scenarios & Testing

### User Story 1 — Start an idea and get a research verdict (Priority: P1)

The maintainer files an idea from the GitHub app using the issue form. Later, at the
terminal, they run `/feature-factory 42`. The factory checks its config and dependencies,
creates the worktree, branch, spec folder and `PIPELINE.md`, researches the idea, posts the
decision brief to the issue, labels it `factory:research-done`, and stops at Gate 1.

**Why this priority**: The skeleton every later stage depends on (config, startup checks,
state, log, status mirror, gates) plus the first stage. Usable on its own to triage ideas.

**Independent Test**: File an issue from the form in Food Manager, run the command, and
check the brief, labels, `PIPELINE.md` and the status comment. Run it again and check
nothing is duplicated and it reports "waiting for /go, /revise or /drop".

**Acceptance Scenarios**:

1. **Given** a repo with no `.claude/feature-factory.yml`, **When** the maintainer runs
   `/feature-factory 42`, **Then** a config is drafted from the repo, shown for confirmation,
   and the issue form and labels are created on confirmation.
2. **Given** the configured AVD does not exist, **When** the command starts, **Then** it
   stops before doing anything with a message naming the config key, the problem and the
   command to fix it.
3. **Given** a `factory:idea` issue, **When** stage 1 completes, **Then**
   `market-research.md` starts with a build / reshape / drop verdict, the issue has the brief
   and one status comment, the label is `factory:research-done`, and `PIPELINE.md` is pushed.
4. **Given** stage 1 is done and no gate command exists, **When** the command is run again,
   **Then** nothing is re-posted and it reports what it is waiting for.
5. **Given** the owner comments `/drop not worth it`, **When** the command runs, **Then** the
   issue is closed and labelled `factory:dropped`, the worktree and branch are removed, and
   the reason is kept in the issue's status comment.

---

### User Story 2 — See every feature's state and why it stopped (Priority: P1)

The maintainer runs `/feature-factory status` from anywhere and sees each feature in
progress: issue, stage, state (running, waiting on a gate, blocked), the reason for any
block, the next action, and who holds the device-test lock.

**Why this priority**: The maintainer's explicit requirement — runs must be easy to find
and failures easy to understand.

**Independent Test**: With features at different stages (one waiting at a gate, one
blocked), run `status` and check every line answers "where is it, why, what next" without
opening any file.

**Acceptance Scenarios**:

1. **Given** a feature blocked by the stall rule, **When** `status` runs, **Then** it shows
   the finding that did not resolve and links to the `PIPELINE.md` entry with both attempts.
2. **Given** a session died while holding the lock, **When** `status` runs, **Then** it shows
   the holder and since when, and suggests `/feature-factory unlock`.
3. **Given** the post-merge dev run failed, **When** `status` runs, **Then** it shows that
   `main` has a known regression, the failing tests, the fix issue, and that every feature
   is held at Gate 3.

---

### User Story 3 — Spec with live clarification and a Gate 2 decision (Priority: P1)

After `/go`, the next run grills the maintainer live, drafts the spec, plan and tasks, runs
`speckit.analyze`, and posts the spec to the issue for Gate 2.

**Why this priority**: The spec is what all later stages are built on.

**Independent Test**: Take an issue past Gate 1, answer the grilling, and check the spec
artefacts, the Q&A log in `PIPELINE.md` and the Gate 2 post. Check `/revise <feedback>`
re-runs the stage using the feedback.

**Acceptance Scenarios**:

1. **Given** Gate 1 `/go focus on offline`, **When** stage 2 runs, **Then** the note
   is carried into grilling and the spec.
2. **Given** a feature that changes the backend, **When** the spec is drafted, **Then** it
   has an explicit backward-compatibility statement for the live app version.
3. **Given** the session ran out of tokens mid-grilling, **When** the command is re-run,
   **Then** answered questions are not asked again.

---

### User Story 4 — Build, verify, review and fix to a clean PR (Priority: P1)

After `/go` on the spec, one run takes the feature from code to an open PR with a Gate 3
summary, with no human input unless it gets blocked.

**Why this priority**: This is where the quality bar is enforced — the reason the factory
exists.

**Independent Test**: Take the pilot feature through stages 3–6 and check the per-task
commits, the device evidence, the triage log, the stall / cap behaviour, and that the PR
summary lists which device suites did and did not run.

**Acceptance Scenarios**:

1. **Given** the implementation is interrupted after T014, **When** the command is re-run,
   **Then** it resumes at T015 without redoing earlier tasks.
2. **Given** another feature holds the device-test lock, **When** stage 4 is reached,
   **Then** it stops as blocked, naming the holder.
3. **Given** the diff touches the backend, **When** stage 4 runs, **Then** the branch's API
   is built and run locally for the emulator suites, and the branch is never deployed to dev
   or prod.
4. **Given** any `integration_test/` suite fails, including one unrelated to the change,
   **When** stage 4 ends, **Then** the failure goes to the fix loop and the PR cannot reach
   Gate 3 until the full suite passes.
5. **Given** stage 3 completes, **When** its commits are checked, **Then** they include a new
   `integration_test/` suite for the feature, and stage 4 runs it as part of the full suite.
6. **Given** `main` has a known regression, **When** a feature's PR is ready, **Then** its
   Gate 3 summary says it is held and why, and the factory does not invite a merge.
7. **Given** the same finding survives 2 fix rounds, **When** the loop checks, **Then** it
   stops `factory:blocked` with both attempts in `PIPELINE.md`.
8. **Given** a finding is triaged out of scope and blocks release, **When** triage
   completes, **Then** it is added to `RELEASE-CHECKLIST.md` in the same change.
9. **Given** the emulator suites could not run, **When** the PR opens, **Then** its summary
   and description name the suites not run and why, and do not call the work PR-ready.

---

### User Story 5 — Dev check and prod handoff after merge (Priority: P2)

The maintainer merges the PR. Deploy to Dev runs on its own. The next factory run tests
that dev build and hands the maintainer the Promote to Prod command.

**Why this priority**: Catches what only real AWS shows before anything reaches prod; the
deploy workflows already exist, so the new work is the dev regression run, the hold and
the handoff.

**Independent Test**: Merge the pilot PR, run the command, and check that it waits for
Deploy to Dev, runs the full suite against dev, and posts the handoff with build N and the
list of features in the build.

**Acceptance Scenarios**:

1. **Given** the PR is merged and Deploy to Dev is still running, **When** stage 7 runs,
   **Then** it waits for that run, and if the run fails it blocks with the run link.
2. **Given** Deploy to Dev succeeded with build N, **When** the full suite passes against
   dev, **Then** the factory lists every feature merged since the last prod release with its
   dev result, gives `gh workflow run "Promote to Prod" -f build_number=N -f
   emulator_suites_passed=true`, and stops without running it.
3. **Given** the full suite fails against dev, **When** stage 7 ends, **Then** `main` is
   marked as having a known regression, every other feature is held at Gate 3, and a fix
   loop starts on a new fix branch.
4. **Given** another feature in the same build has not passed its dev run, **When** stage 7
   would hand off, **Then** it names that feature and gives no Promote to Prod command.
5. **Given** the handoff is posted, **When** stage 7 ends, **Then** the issue is labelled
   `factory:released` and closed, and the worktree is removed.

### Edge Cases

- A gate command from someone other than the repo owner: ignored and logged.
- A stage finds its output already partly present (e.g. PR already open): it continues from
  there, never duplicates.
- `/revise` at Gate 2 after tasks are generated: spec, plan and tasks are all revised
  together.
- No network or firecrawl unavailable during research: blocked with a clear reason, not a
  thin brief presented as complete.
- `main` moved while the feature was in build: the branch is updated and tests re-run before
  the PR is marked ready.
- Deploy to Dev fails: blocked with the failed run's link and log excerpt.
- A docs-only merge (`*.md`, `specs/`, `docs/`) doesn't trigger Deploy to Dev: stage 7 says
  so and has nothing to test or hand off.
- Dev has moved to a later build before the handoff (another feature merged): the handoff
  uses the newest build, and every feature in it must have passed against it.
- A pre-existing test is already failing on `main` when a feature reaches stage 4: the
  feature is blocked, and the block message names the test and the last commit it passed
  on.
- The PR is closed without merging: treated as a drop and the reason asked for.
- Two sessions run the same issue: the second refuses and says which session holds it.

## Requirements

### Functional Requirements

- **FR-001**: The factory MUST be started only by the maintainer's command and MUST NOT run
  in the background.
- **FR-002**: Startup MUST validate the config and every dependency (paths, AVD, workflows,
  `gh` auth, firecrawl, the local API command, the dev API URL) and stop with an exact fix-it message on the first
  failure.
- **FR-003**: A missing config MUST be drafted from the repo and confirmed before use; the
  same step MUST create the issue form and labels.
- **FR-004**: Every stage MUST be resumable and idempotent — no duplicate comments, PRs,
  commits or tasks after an interruption.
- **FR-005**: The issue label MUST change only when a stage completes.
- **FR-006**: `PIPELINE.md` MUST be committed and pushed after every step and MUST always
  show current stage, state, blocked-because and next action; the status comment MUST mirror
  it by editing one comment.
- **FR-007**: Gates 1 and 2 MUST act only on `/go`, `/revise` or `/drop` from the repo
  owner.
- **FR-008**: The factory MUST NOT merge PRs, push to `main`, deploy to prod, run Promote to
  Prod, deploy a feature branch to dev, or run Terraform `apply`.
- **FR-009**: Each stage MUST run as a subagent with the model set in the config.
- **FR-010**: The fix loop MUST apply the triage categories, the 2-round stall rule and the
  3-round cap.
- **FR-011**: Device suites MUST run only while holding the device-test lock.
- **FR-012**: The PR MUST state which device suites ran and which did not (Definition of
  done item 3).
- **FR-013**: The factory MUST NOT change the app version or build number; the build number
  comes from Deploy to Dev.
- **FR-016**: Every emulator run MUST execute the full `integration_test/` suite, and any
  failing test MUST block, whether or not the change caused it.
- **FR-017**: Stage 3 MUST add a new `integration_test/` suite for the feature.
- **FR-018**: Pre-merge emulator runs MUST use a locally-run API built from the branch;
  post-merge runs MUST use the dev API; neither may use the prod API.
- **FR-019**: When the post-merge dev run fails, the factory MUST hold every feature at
  Gate 3 and start a fix loop, until a fix is merged and the dev run passes.
- **FR-020**: The Promote to Prod command MUST be given only when every feature in the
  build has passed its dev run, and MUST list those features.
- **FR-014**: Nothing app-specific may be hardcoded in the skill; all of it comes from the
  config.
- **FR-015**: Scripts the skill relies on (config validation, lock, state and label reading,
  gate command parsing) MUST have automated tests written first.

### Key Entities

- **Feature run**: one issue's journey — issue number, branch, worktree, spec folder,
  current stage and state.
- **Run log (`PIPELINE.md`)**: status block plus timeline of steps, gate decisions, Q&A,
  triage decisions and failures.
- **Gate decision**: command, author, comment link, notes.
- **Finding**: source reviewer, severity, triage category, reason, rounds survived.
- **Device-test lock**: holder issue, session, since.
- **Main health**: healthy, or failing with the commit, build N, failing tests and the fix
  issue.
- **Dev run**: merge commit, build N, Deploy to Dev run link, suite result.
- **Factory config**: per-repo settings as listed in Decisions.

## Success Criteria

### Measurable Outcomes

- **SC-001**: Two pilot features reach a Promote to Prod handoff (their dev build passed the
  full suite) through the factory:
  (1) a new small user-facing idea not already in a spec, (2) a small feature that changes
  the backend. Both are chosen by the maintainer at the first run.
- **SC-002**: In both pilots, the maintainer's only inputs are the stage 2 grilling answers,
  the three gates, and any `blocked` stops.
- **SC-003**: Every stop in both pilots' `PIPELINE.md` is either a gate or a `blocked`
  whose reason the maintainer understood without asking. Any stop that needed explaining is
  a factory bug, fixed before v1 is called done.
- **SC-004**: An interrupted run (session closed or tokens exhausted) resumes with zero
  duplicated comments, PRs, commits or tasks.
- **SC-005**: `/feature-factory status` answers "where is it, why, what next" for every
  in-progress feature without opening any file.

## Assumptions

- Target apps are Flutter (Android-first) with AWS backends, using spec-kit (`.specify/`) and
  GitHub.
- The maintainer's machine has the emulator, `gh`, `flutter`, `dotnet` (to run the API
  locally) and firecrawl. The factory needs no AWS credentials; prod credentials are never
  used.
- The full `integration_test/` suite grows with every feature and is run on every
  emulator run. Its run time is reported each time so growth is visible; there is no cap
  in v1.
- Plan, task and implementation details (script language, file layout, prompts for each
  subagent) are decided in `plan.md`.
- The Definition of done and `RELEASE-CHECKLIST.md` rules in `CLAUDE.md` apply to features
  the factory builds, unchanged.
- After v1 is done, the skill is extracted to a plugin and Food Manager becomes its first
  user; `CLAUDE.md`'s reference to `gauntlet-dev` is replaced by Feature Factory.
