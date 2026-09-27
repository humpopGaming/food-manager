---
description: "Task list for 021 Feature Factory"
---

# Tasks: Feature Factory

**Input**: `specs/021-feature-factory/` — [plan.md](plan.md), [spec.md](spec.md),
[research.md](research.md), [data-model.md](data-model.md), [contracts/](contracts/),
[quickstart.md](quickstart.md)

**Tests**: Required. FR-015 + constitution III — every `ff` module is test-first: write the
`test/…_test.dart`, run `dart test` and **see it fail**, then implement until it passes.
Skill Markdown (SKILL.md, stages/*.md) has no unit tests; it is validated by the quickstart
scenarios named in each phase.

**Commits**: one commit per task (or per test+impl pair where both are listed), pushed to
`021-feature-factory` straight after. Message prefix `feat(021):` / `test(021):` /
`docs(021):`.

**Paths**: `FF` = `.claude/skills/feature-factory`; `FFD` = `FF/ff` (the Dart package). All
`dart` commands run from `FFD`.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (different files, no dependency on an unfinished task)
- **[Story]**: US1–US5 from spec.md

---

## Phase 1: Setup

- [x] T001 Create the Dart package: `FFD/pubspec.yaml` (name `ff`, sdk `>=3.3.0 <4.0.0`, deps `args`, `yaml`; dev deps `test`, `lints`), `FFD/analysis_options.yaml` (include `package:lints/recommended.yaml`), `FFD/bin/ff.dart` (prints `{"ok":true}`), `FFD/.gitignore` (`.dart_tool/`, `pubspec.lock` kept). Run `dart pub get` and `dart analyze`.
- [x] T002 Create `FFD/lib/process.dart`: `abstract class ProcessRunner { Future<ProcResult> run(String cmd, List<String> args, {String? cwd}); }` + `ProcResult(exitCode, stdout, stderr)` + `SystemProcessRunner`. Create `FFD/test/fakes/fake_process.dart`: a `FakeProcessRunner` that matches `cmd + args` against scripted responses and records calls (so tests assert "this `gh` call was / was not made").
- [x] T003 [P] Create `FFD/lib/clock.dart` (`Clock` with `now()`, `SystemClock`) and `FFD/test/fakes/fake_clock.dart`.

**Checkpoint**: `dart test` runs (zero tests), `dart analyze` clean.

---

## Phase 2: Foundational (blocks every story)

### Config (contracts/config-schema.md)

- [x] T004 Test `FFD/test/config_test.dart`: parses the full example from config-schema.md; unknown key → problem `models.reviw_code: unknown key — did you mean review_code?`; missing required key → `<key>: required`; `dev.api_base_url == release.prod_api_base_url` → `dev.api_base_url is the prod API — never allowed`; `{branch}`/`{base}` substitution; model values restricted to `opus|sonnet|haiku`; `tests.unit[].when_changed` parsed. See it fail.
- [x] T005 Implement `FFD/lib/config.dart` (`FactoryConfig.load(repoRoot)`, `validate()` → `List<Problem>` with `key`, `message`, `fix`) until T004 passes.
- [x] T006 Test `FFD/test/doctor_test.dart` with `FakeProcessRunner` + a temp repo dir: path-exists checks; `gh auth status` failure → `gh: not signed in — run gh auth login`; `emulator -list-avds` without the AVD → `device.avd: <avd> not found — run emulator -list-avds`; workflow file missing; tool missing on PATH (`flutter`, `dart`, `adb`, `gitleaks`, `firecrawl`) with install hint; `gh label list` missing `factory:*` labels → `labels missing: … — run /feature-factory setup`. See it fail.
- [x] T007 Implement `FFD/lib/doctor.dart` (`Doctor.run(config) → DoctorReport{ok, problems}`) until T006 passes.

### Run state + labels + log (data-model.md)

- [x] T008 [P] Test `FFD/test/run_state_test.dart`: JSON round-trip of `FeatureRun` (all data-model fields, `schema: 1`); every transition in the data-model state diagram is allowed and every other one throws `InvalidTransition`; `timeline` is append-only. See it fail.
- [x] T009 Implement `FFD/lib/run_state.dart` (`FeatureRun`, `Stage`, `RunState`, `Blocked`, `GateDecision`, `Event`, `RunStateStore.load/save(specDir)` for `PIPELINE.state.json`) until T008 passes.
- [x] T010 [P] Test `FFD/test/labels_test.dart`: stage-completion → label table from data-model.md; setting a stage label removes other `factory:` stage labels but keeps `factory:blocked` handling separate (add/remove only). See it fail.
- [x] T011 Implement `FFD/lib/labels.dart` (pure: `labelsFor(run) → {add, remove}`; the 8 labels with colours/descriptions from contracts/github-surface.md) until T010 passes.
- [x] T012 [P] Test `FFD/test/pipeline_md_test.dart`: golden-string tests for the `PIPELINE.md` layout in github-surface.md — status table (Stage, State, Why, Next, Device-test lock, Links), Gate decisions, Fix loop table, Timeline with details capped at 40 lines; the status-comment body = status table + link + marker `<!-- feature-factory:status -->`. See it fail.
- [x] T013 Implement `FFD/lib/pipeline_md.dart` (`renderPipelineMd(run, lockInfo)`, `renderStatusComment(run, repoUrl)`) until T012 passes.

### GitHub + git seams (research R3, R15)

- [x] T014 Test `FFD/test/github_test.dart` with `FakeProcessRunner`: `issue(n)` parses `gh issue view --json number,title,body,labels,comments,state,author`; `repoOwner()`; `upsertMarkedComment(n, kind, body)` edits when a comment containing `<!-- feature-factory:<kind> -->` exists and posts otherwise (assert exactly one `gh` write either way); `setLabels(add, remove)`; `prForBranch(branch)`; `createPr` is never called when `prForBranch` returns one; `--dry-run` records `plannedWrites` and makes no write calls. See it fail.
- [x] T015 Implement `FFD/lib/github.dart` (`GitHub` interface + `GhCliGitHub`) until T014 passes.
- [x] T016 [P] Test `FFD/test/git_test.dart`: `commonDir()`, `mergeBase(main)`, `changedFiles(base)`, `addWorktree(path, branch, from: main)`, `removeWorktree`, `commitPaths(paths, msg)`, `push(branch)` — each asserts the exact `git` argv. See it fail.
- [x] T017 Implement `FFD/lib/git.dart` until T016 passes.

### Locks (research R5)

- [x] T018 Test `FFD/test/locks_test.dart` on a temp dir as git common dir: exclusive acquire (second acquire by another issue returns `held` with holder); same-issue re-acquire is idempotent; release; `stale` flag after `stale_after_minutes` via `FakeClock`, never auto-broken; `run-<issue>` lock; `forceBreak`. See it fail.
- [x] T019 Implement `FFD/lib/locks.dart` until T018 passes.

### CLI shell

- [x] T020 Test `FFD/test/cli_test.dart`: `bin/ff.dart` dispatch prints exactly one JSON object; exit codes `0/2/3/1` per contracts/ff-cli.md; unknown command → exit 1 with `error`; `--dry-run` passes through. See it fail.
- [x] T021 Implement `FFD/lib/cli.dart` (command registry using `args`, JSON output, exit-code mapping) and wire `FFD/bin/ff.dart` + the `doctor` command until T020 passes.

**Checkpoint**: `dart test` green; `dart run bin/ff.dart doctor` in the Food Manager repo reports the config as missing with a clear message.

---

## Phase 3: User Story 1 — Start an idea and get a research verdict (P1) 🎯 MVP

**Goal**: first run sets the repo up; `/feature-factory <n>` researches an idea and stops at Gate 1.
**Independent test**: quickstart §1, §2, §3.

- [x] T022 [US1] Test `FFD/test/setup_test.dart`: on a temp repo containing `pubspec.yaml` under a subdir, `.specify/`, `.github/workflows/{bump-version,release-flutter,deploy-aws}.yml`, `setup` drafts a config with the detected `app.flutter_dir`, workflows and `worktrees_dir: ../<repo>.worktrees`; values it cannot detect (AVD, dev URL, prod URL) are left as `TODO` and make `doctor` fail; `setup --write` writes the config, copies `FF/templates/feature-idea.yml` to `.github/ISSUE_TEMPLATE/`, and creates only the missing labels. See it fail.
- [x] T023 [US1] Implement `FFD/lib/setup.dart` + `setup` command until T022 passes.
- [x] T024 [P] [US1] Test `FFD/test/gates_test.dart` against the grammar in github-surface.md: `/go`, `/GO notes`, leading whitespace, `/revise` needs text, `/drop` needs text, only approver comments after the gate comment count, latest valid wins, an acted-on comment id is ignored, extra lines appended to notes, non-approver comments reported as `ignored[]`. See it fail.
- [x] T025 [US1] Implement `FFD/lib/gates.dart` + `gate` command until T024 passes. (The `gate` CLI command needs the run lookup from T026–T029, so it is wired in T030.)
- [x] T026 [US1] Test `FFD/test/begin_test.dart`: allocates the next free `0NN` by scanning `specs/` on `main` **and** remote branches named `0NN-*`; slug from issue title (kebab, ≤ 40 chars); creates the worktree under `worktrees_dir`, branch `0NN-<slug>` from `main`, `specs/0NN-<slug>/`, initial `PIPELINE.state.json` (stage `research`, state `running`) and `PIPELINE.md`; re-running `begin` for an issue that already has a run returns the existing one without creating anything. See it fail.
- [x] T027 [US1] Implement `FFD/lib/begin.dart` + `begin` command until T026 passes.
- [x] T028 [US1] Test `FFD/test/next_test.dart` for the US1 paths: no config → `setup-needed`; `factory:idea` with no run → `begin`; run at research/running → `run-stage research`; research done, no gate command → `wait-gate` naming `/go, /revise or /drop`; `/go` → `run-stage spec` with notes; `/revise x` → `revise-stage research` with `x`; `/drop r` → `drop`; run lock held by another session → `held-by-other-session`. See it fail.
- [x] T029 [US1] Implement `FFD/lib/next.dart` + `next` command until T028 passes.
- [x] T030 [US1] Test + implement the state-changing commands `stage-done`, `event`, `block`, `unblock`, `comment`, `commit-log`, `drop` in `FFD/lib/commands/` (tests in `FFD/test/commands_test.dart`): each updates state → re-renders `PIPELINE.md` → upserts the status comment, in that order; `drop` closes the issue, sets `factory:dropped`, removes worktree + branch (local and remote), and records the reason in the status comment; all writes idempotent on re-run. Test first, see it fail.
- [x] T031 [P] [US1] Write templates: `FF/templates/feature-idea.yml` (exactly the form in github-surface.md) and `FF/templates/market-research.md` (Verdict, Comparable apps, What users say, Fit with this app + size S/M/L, Open questions for the spec).
- [x] T032 [US1] Write `FF/SKILL.md`: frontmatter (`name: feature-factory`, description with trigger phrases); argument parsing (`<issue>`, `status`, `unlock`, `setup`, `--stage <name>`, `--bump`, `--dry-run`); the main loop from contracts/ff-cli.md (`doctor` → `next` → act → repeat until wait/blocked/done); enter the feature worktree with `EnterWorktree(path)` after `begin`; acquire/release the run lock on every exit path; for each `run-stage` launch an Agent with `model` = `config.models.<role>` and the stage file's prompt; after every agent returns, call `next` again (never trust the agent's own claim); on any unexpected failure call `ff block` with the output; always finish with the status line format from ff-cli.md. Never merge, push to main, deploy to prod, or run terraform apply — stated as hard rules.
- [x] T033 [P] [US1] Write `FF/stages/setup.md`: run `ff setup`, show the drafted config, ask the maintainer to fill every `TODO`, then `ff setup --write` and `ff doctor`; commit the config + issue form on a `chore/feature-factory-setup` branch and open a PR (not to main directly).
- [x] T034 [US1] Write `FF/stages/1-research.md` (Sonnet): read the issue; use `firecrawl-search` and `firecrawl-competitive-intel` with at most `research.max_pages` fetches; read the constitution and `app.design_doc` for the fit section; fill `templates/market-research.md` with the verdict first; write `specs/0NN-*/market-research.md`; `ff comment --kind research` (brief + Gate 1 instructions); `ff stage-done --stage research`; `ff commit-log`. If firecrawl is unavailable → `ff block --code no-network`, never a thin brief.
- [ ] T035 [US1] Run quickstart §1 on Food Manager: first-run setup, fill Food Manager values (AVD `FoodManager_API35`, dev and prod URLs from CLAUDE.md, backend paths, device-suite triggers from CLAUDE.md DoD item 2), commit `.claude/feature-factory.yml` and `.github/ISSUE_TEMPLATE/feature-idea.yml` on this branch; create the labels.
- [ ] T036 [US1] Run quickstart §2 and §3 against a test issue (then `/drop` it). Record the outcome and any factory bug found in `specs/021-feature-factory/STATUS.md`; fix bugs as separate test-first tasks appended here.
- [x] T036a [US1] Bug (found running `ff setup` from a worktree): `app.name` and `worktrees_dir` came from the worktree folder (`021-feature-factory`) instead of the repository. Test in `setup_test.dart` that a given `repoName` is used; pass the main checkout's folder name (parent of the git common dir) from the `setup` command.
- [x] T036b [US1] Bug: with several `deploy*` workflows, setup picked the first alphabetically (`deploy-alexa.yml`). Test that more than one match leaves the key `TODO` and names the candidates in `todo` (e.g. `dev.deploy_workflow (one of deploy-alexa.yml, deploy-aws.yml)`); fix in `setup.dart`.

**Checkpoint**: the factory is usable to triage real ideas (MVP).

---

## Phase 4: User Story 2 — See every feature's state and why it stopped (P1)

**Independent test**: quickstart §4.

- [ ] T037 [P] [US2] Test `FFD/test/status_test.dart`: lists every open issue with a `factory:` label plus runs found under `worktrees_dir`; each entry has issue, title, stage, state, why, next; blocked entries include the `PIPELINE.md` anchor; device lock shown with holder, since, branch on dev, and `stale`; stale lock suggests `/feature-factory unlock`. See it fail.
- [ ] T038 [US2] Implement `FFD/lib/status.dart` + `status` command until T037 passes.
- [ ] T039 [US2] Test + implement `lock` and `unlock` commands (`FFD/test/lock_cmd_test.dart`): `unlock` force-breaks the device lock and returns `restoreCommand` = `dev.deploy` with `{branch}=main`. Test first.
- [ ] T040 [US2] Update `FF/SKILL.md`: `status` prints one block per feature in the status-line format; `unlock` asks for confirmation, runs `ff unlock`, then runs the restore command and watches it.
- [ ] T041 [US2] Run quickstart §4; record in `STATUS.md`.

---

## Phase 5: User Story 3 — Spec with live clarification and Gate 2 (P1)

**Independent test**: take the §3 test issue (or a new one) past Gate 1 and through Gate 2.

- [ ] T042 [US3] Test (extend `next_test.dart`, `run_state_test.dart`): stage `spec` resumes after interruption — `Event(kind: qa)` entries are kept and passed back so answered questions are not re-asked; Gate 2 `/revise` returns `revise-stage spec` with feedback; Gate 2 `/go` → `stage-done spec` sets `factory:spec-approved` and next is `run-stage code`. See it fail; implement in `next.dart`/`run_state.dart`.
- [ ] T043 [US3] Add `FF/templates/spec-gate.md` (summary: user stories, key decisions, backend compatibility statement if any, links to spec/plan/tasks, Gate 2 instructions).
- [ ] T044 [US3] Write `FF/stages/2-spec.md` (Opus): feed issue + `market-research.md` + Gate 1 notes into `grilling` run **live** with the maintainer (one question at a time); log each Q&A with `ff event --kind qa`; on resume, read prior Q&A first and skip answered questions; then `speckit.specify` (with `GIT_BRANCH_NAME` = the run's branch so the git hook doesn't create a second branch), `speckit.clarify`, `speckit.plan`, `speckit.tasks`, `speckit.analyze`; if `ff changed` or the plan shows backend changes, the spec MUST contain a backward-compatibility statement for the live app version; `ff comment --kind spec`; `ff stage-done --stage spec` (→ waiting-gate); `ff commit-log`. On `/revise`, revise spec, plan and tasks together.
- [ ] T045 [US3] Validate on a real idea through Gate 2; record in `STATUS.md`.

---

## Phase 6: User Story 4 — Build, verify, review and fix to a clean PR (P1)

**Independent test**: quickstart §5 and the build half of §6.

- [ ] T046 [P] [US4] Test `FFD/test/changes_test.dart`: from changed files vs merge-base, compute `backendChanged` (`backend.paths`), `infraChanged`, `deviceSuitesRequired` (`device.required_when_changed`), and the unit commands to run (`when_changed` filtering). See it fail.
- [ ] T047 [US4] Implement `FFD/lib/changes.dart` + `changed` command until T046 passes.
- [ ] T048 [P] [US4] Test `FFD/test/fix_loop_test.dart` (research R7, data-model FixLoop): fingerprint ignores line numbers and whitespace; `sameAs` counts against the original; a `fix-now` finding seen in 2 rounds → `stalled`; `round == cap` with `fix-now` left → `capped: true` and the leftovers returned; `out-of-scope` with `followUp` required; `false-positive` requires `triageReason`. See it fail.
- [ ] T049 [US4] Implement `FFD/lib/fix_loop.dart` + `findings` and `round` commands until T048 passes.
- [ ] T050 [US4] Extend `next_test.dart` + `next.dart` for the build path: `code` → `verify` → `review` → `fix` → `pr` → `wait-merge`; resume at the first unticked task in `tasks.md` (parse `- [ ]`/`- [x]` lines); device-test lock held by another issue → `blocked(lock-held)` naming the holder; stalled → `blocked(stall)`; PR closed unmerged → `drop` asking for a reason; merged → `release`. Test first.
- [ ] T051 [US4] Add the screenshot driver and evidence script: `FF/templates/integration_test_driver.dart` (screenshot-capable `integrationDriver` writing PNGs to `specs/0NN-*/evidence/<variant>/`), and `FFD/lib/evidence.dart` + `evidence` command that, for each variant in `[1.0-light, 1.0-dark, 2.0-light, 2.0-dark]`, sets `adb shell settings put system font_scale` and `adb shell cmd uimode night`, runs `flutter drive --driver=test_driver/integration_test.dart --target=<evidence test> --dart-define=API_BASE_URL=<dev.api_base_url>`, pulls `uiautomator dump`, and resets both settings in a `finally`. Test with `FakeProcessRunner` (argv order, reset always runs, refuses a prod URL). Test first.
- [ ] T052 [P] [US4] Add `FF/templates/gate3-summary.md` (the 7 sections in github-surface.md).
- [ ] T053 [US4] Write `FF/stages/3-code.md` (Sonnet): `speckit.implement` on the run's `tasks.md`, test-first, commit + push per task; for every new screen add Flutter accessibility guideline widget tests (`androidTapTargetGuideline`, `textContrastGuideline`, `labeledTapTargetGuideline`); write `integration_test/<slug>_evidence_test.dart` with one test per `quickstart.md` scenario calling `binding.takeScreenshot`; copy the driver template to `test_driver/integration_test.dart` if absent. `ff stage-done --stage code`.
- [ ] T054 [US4] Write `FF/stages/4-verify.md` (Haiku): run `ff changed`; run the unit commands; `ff lock acquire --kind device` (blocked → stop); if `backendChanged`: run `dev.deploy` with the branch and `gh run watch --exit-status`; run device suites with `--dart-define=API_BASE_URL=<dev.api_base_url>` (all when `deviceSuitesRequired`, else the evidence test only); `ff evidence`; coverage; release the device lock; summarise failures (≤ 40 lines each) into `ff event`; never write tests. If the emulator cannot start, record every suite as **not run, with reason** (Definition of done item 3).
- [ ] T055 [US4] Write `FF/stages/5-review.md`: launch three Agents in one message — code quality (Sonnet: `review` + `flutter-dart-code-review`, against the constitution and plan), UX (Sonnet: code + `evidence/` against `app.design_doc` and WCAG 2.1 AA), security (Opus: `cso`/`security-review` + `tests.analyze` + `tests.secret_scan` from the merge-base); each returns findings JSON (`source`, `severity`, `summary`, `file`).
- [ ] T056 [US4] Write `FF/stages/6-fix.md`: Opus triage of all findings into `fix-now`/`out-of-scope`/`false-positive` (with `sameAs` where reworded) → `ff findings --add-file`; stalled → stop; `out-of-scope` release blockers appended to `app.release_checklist` in the same commit; others → one follow-up issue each; Sonnet fixer for `fix-now` (test-first where behaviour changes), then re-run stage 4 steps and only the reviewers that raised findings; `ff round`; repeat until clean or capped. Then the final Opus review of the whole PR diff (its findings go through one more triage within the cap). Then open or update the PR (`ff` looks up by branch first) with the Gate 3 summary in the body and as the marked `gate3` comment; `ff stage-done --stage pr` (→ `factory:ready-to-merge`, `waiting-merge`). The PR must not be called PR-ready if any required device suite did not run.
- [ ] T057 [US4] Run quickstart §5 (interrupt mid-stage 3, resume) during pilot 1; record in `STATUS.md`.

---

## Phase 7: User Story 5 — Release after merge (P2)

**Independent test**: release half of quickstart §6, and §7.

- [ ] T058 [P] [US5] Test `FFD/test/release_test.dart`: `release-check` lists other factory issues whose PRs merged after the last `v*` tag and are not `factory:released`; prod-deploy state `not-needed` when the merged diff misses `backend.paths`; `awaiting` → looks for a successful `deploy-aws.yml` run with `env=prod` on a commit at or after the recorded `mainSha` (via `gh run list --json`) and then `backend.smoke_check`; reports which of the two is missing; `infraChanged` → blocked with `terraform plan`/`apply` commands and never runs them. See it fail.
- [ ] T059 [US5] Implement `FFD/lib/release.dart` + `release-check` command until T058 passes.
- [ ] T060 [US5] Write `FF/stages/7-release.md` (Haiku): `ff release-check`; if others would ship, list them and ask the maintainer to confirm or batch (record the answer); if prod deploy needed → `ff block --code prod-deploy-needed` with the exact `backend.prod_deploy_command` and stop; on the next run require deploy + smoke confirmed; then `gh workflow run <bump_workflow> -f bump=<patch|--bump>` + watch, `git pull` main and read the version, `gh workflow run <release_workflow> --ref main` + watch (research R12); on failure `ff block --code workflow-failed` with the run link + log excerpt; on success: `ff stage-done --stage release` (label `factory:released`, close issue), restore dev from main if the feature deployed to dev, remove the worktree, final status line with the GitHub Release link and "Play internal track draft — promote in Play Console".

---

## Phase 8: Pilots, docs, polish

- [ ] T061 Pilot 1 (quickstart §6): the maintainer files a new small user-facing idea; run it end to end. Every factory bug found → a test-first fix task appended here, fixed before continuing.
- [ ] T062 Pilot 2 (quickstart §7): a small backend-touching idea; confirms dev deploy of a feature branch (research R11 — if refused, switch `dev.deploy` to `deploy/aws/deploy-code.ps1 -Env dev` and record why), the prod stop, smoke check, dev restore.
- [ ] T063 SC-003 review (quickstart §8) of both pilots' `PIPELINE.md` with the maintainer; fix any stop that needed explaining.
- [ ] T064 [P] Update `CLAUDE.md`: replace the `gauntlet-dev` mention in "Workflow: one spec per branch" with Feature Factory; add a short Feature Factory entry to Commands (`/feature-factory <issue>|status|unlock`, config path); add `dart test` in `.claude/skills/feature-factory/ff` to the Definition of done when `ff` changes. Mirror the DoD change in `RELEASE-CHECKLIST.md` §1.
- [ ] T065 [P] Add a `dart test` job for `.claude/skills/feature-factory/ff` to `.github/workflows/pr-check.yml` (path-filtered to that folder).
- [ ] T066 Final gate: `dart test` + `dart analyze` in `FFD`, `flutter test`, `dotnet test FoodManager.slnx`; open the PR for 021 with the DoD statement (device suites: not applicable to tooling, except the pilots' own PRs).

---

## Dependencies

- Phase 1 → Phase 2 → US1 (Phase 3). US1 is the MVP and a prerequisite for all later stories (SKILL.md loop, `begin`, `next`).
- US2 needs only Phase 2 + T032; can run alongside US3.
- US3 needs US1.
- US4 needs US3 (it builds from a spec'd, approved run).
- US5 needs US4 (it releases a merged PR).
- Pilots (T061–T063) need US1–US5. T064/T065 can happen any time after T032.

## Parallel opportunities

- Phase 2: T008, T010, T012, T016 tests are independent files — write together; T018 after T016 (uses `commonDir`).
- US1: T024 alongside T022; T031 and T033 alongside any `ff` task.
- US4: T046, T048, T052 together; stage prompts T053–T056 can be drafted in parallel once T050 is done.
- Polish: T064, T065 together.

## Implementation strategy

1. **MVP = Phases 1–3**: triage real ideas to a research verdict. Stop and use it on 1–2 ideas before going on.
2. Add US2 (status) + US3 (spec) → ideas can be taken to an approved spec.
3. Add US4 → approved specs become clean PRs.
4. Add US5 → merged PRs release.
5. Pilots → v1 done (SC-001–SC-005). Then plugin extraction (a later spec).
