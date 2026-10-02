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

> **Revision 2026-10-02.** No feature-branch deploys to dev and no version bump. Every
> emulator run runs the full suite against a local API (pre-merge) or the dev API
> (post-merge). Stage 7 is now a dev check and Promote to Prod handoff, and a main-health
> hold was added. See plan.md § Revision 2026-10-02 and research R10–R13, R17, R18. Done
> tasks touched by the change get a follow-up task (T036c–T036e); open tasks are rewritten
> in place; new tasks use letter suffixes so existing IDs don't move.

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
- [ ] T035 [US1] Run quickstart §1 on Food Manager (after T036c): first-run setup, fill Food Manager values (AVD `FoodManager_API35`, dev and prod URLs from CLAUDE.md, local API start command + emulator URL `https://10.0.2.2:5001` + health URL, `Deploy to Dev`/`Promote to Prod` workflow names, build-number offset 100, backend paths, device-suite callouts from CLAUDE.md DoD item 2), commit `.claude/feature-factory.yml` and `.github/ISSUE_TEMPLATE/feature-idea.yml` on this branch; create the labels.
- [ ] T036 [US1] Run quickstart §2 and §3 against a test issue (then `/drop` it). Record the outcome and any factory bug found in `specs/021-feature-factory/STATUS.md`; fix bugs as separate test-first tasks appended here.
- [x] T036a [US1] Bug (found running `ff setup` from a worktree): `app.name` and `worktrees_dir` came from the worktree folder (`021-feature-factory`) instead of the repository. Test in `setup_test.dart` that a given `repoName` is used; pass the main checkout's folder name (parent of the git common dir) from the `setup` command.
- [x] T036b [US1] Bug: with several `deploy*` workflows, setup picked the first alphabetically (`deploy-alexa.yml`). Test that more than one match leaves the key `TODO` and names the candidates in `todo` (e.g. `dev.deploy_workflow (one of deploy-alexa.yml, deploy-aws.yml)`); fix in `setup.dart`.
- [ ] T036c [US1] Revision 2026-10-02: config. Test first in `config_test.dart`, `doctor_test.dart` and `setup_test.dart`, see them fail, then implement in `config.dart`, `doctor.dart` and `setup.dart`. **Remove** `dev.deploy`, `dev.deploy_workflow`, `release.bump_workflow`, `release.release_workflow` and `backend.prod_deploy_command`; a config that still has them gets `<key>: removed 2026-10-02 — <what replaces it>`. **Add** `local_api.start`, `local_api.emulator_url`, `local_api.health_url`, `release.dev_workflow`, `release.prod_workflow` and `release.build_number_offset`. Either device URL equal to `release.prod_api_base_url` is a problem (R10). `doctor` checks that both workflows exist and that `local_api.start` is set. `setup` detects `deploy-to-dev.yml`/`promote-to-prod.yml` by workflow `name:`. Update `contracts/config-schema.md` and Food Manager's `.claude/feature-factory.yml` in the same commit. Confirm the real local API start command and that the emulator trusts its HTTPS certificate (R11 open item).
- [ ] T036d [US1] Revision 2026-10-02: labels. Test first in `labels_test.dart`, then implement: add `factory:main-regression` (never set by stage completion, only by `main-health`). `setup` creates it. Update `contracts/github-surface.md`.
- [ ] T036e Revision 2026-10-02: docs. Bring `data-model.md` (device lock without the dev branch; `DevRun` and `MainHealth` entities; `held` state), `quickstart.md` (§6/§7 now end at the Promote to Prod handoff; new main-regression scenario) and `contracts/ff-cli.md` (new `local-api`, `regression`, `main-health` commands; `release-check` output; `unlock` without restore) in line with spec.md and research.md.

**Checkpoint**: the factory is usable to triage real ideas (MVP).

---

## Phase 4: User Story 2 — See every feature's state and why it stopped (P1)

**Independent test**: quickstart §4.

- [ ] T037 [P] [US2] Test `FFD/test/status_test.dart`: lists every open issue with a `factory:` label plus runs found under `worktrees_dir`; each entry has issue, title, stage, state, why, next; blocked entries include the `PIPELINE.md` anchor; device lock shown with holder, since and `stale`; stale lock suggests `/feature-factory unlock`; an open `factory:main-regression` issue is shown first, with failing suites, build N and the fix run, plus "all features held at Gate 3". See it fail.
- [ ] T038 [US2] Implement `FFD/lib/status.dart` + `status` command until T037 passes.
- [ ] T039 [US2] Test + implement `lock` and `unlock` commands (`FFD/test/lock_cmd_test.dart`): `unlock` force-breaks the device lock. Nothing is redeployed, because feature branches never go to dev. Test first.
- [ ] T040 [US2] Update `FF/SKILL.md`: `status` prints one block per feature in the status-line format, main health first; `unlock` asks for confirmation, then runs `ff unlock`.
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

- [ ] T046 [P] [US4] Test `FFD/test/changes_test.dart`: from changed files vs merge-base, compute `backendChanged` (`backend.paths`), `infraChanged`, `affectedSuites` (`device.required_when_changed`, used only to call suites out in the Gate 3 summary, never to skip any), and the unit commands to run (`when_changed` filtering). See it fail.
- [ ] T047 [US4] Implement `FFD/lib/changes.dart` + `changed` command until T046 passes.
- [ ] T047a [P] [US4] Test `FFD/test/local_api_test.dart` with `FakeProcessRunner` + `FakeClock` (research R11): `local-api start` runs `local_api.start` in the background, polls `health_url` until it answers or a timeout → `blocked(local-api-failed)` with the last 40 lines of its output; `local-api stop` always kills it (also after a failed suite); refuses when `emulator_url` is the prod API. See it fail; implement `FFD/lib/local_api.dart` + command.
- [ ] T047b [P] [US4] Test `FFD/test/regression_test.dart` (research R17): lists every `*_test.dart` under `device.suites`; runs each with `flutter test --flavor dev <file> --dart-define=API_BASE_URL=<url>` (assert argv); refuses without the device lock or with a prod URL; one failure → overall `fail` even if unrelated to the change; result has per-suite pass/fail, duration, first failure ≤ 40 lines, total time, and for failures `lastPassedOnMain` from recorded dev runs. See it fail; implement `FFD/lib/regression.dart` + `regression` command.
- [ ] T047c [P] [US4] Test `FFD/test/main_health_test.dart` (research R18): `main-health set` opens one `factory:main-regression` issue (idempotent, marked) with commit, build N, failing suites and the fix run link; `main-health clear` closes it with the passing build; `main-health get` returns `healthy` or the open issue. See it fail; implement `FFD/lib/main_health.dart` + command.
- [ ] T048 [P] [US4] Test `FFD/test/fix_loop_test.dart` (research R7, data-model FixLoop): fingerprint ignores line numbers and whitespace; `sameAs` counts against the original; a `fix-now` finding seen in 2 rounds → `stalled`; `round == cap` with `fix-now` left → `capped: true` and the leftovers returned; `out-of-scope` with `followUp` required; `false-positive` requires `triageReason`. See it fail.
- [ ] T049 [US4] Implement `FFD/lib/fix_loop.dart` + `findings` and `round` commands until T048 passes.
- [ ] T050 [US4] Extend `next_test.dart` + `next.dart` for the build path: `code` → `verify` → `review` → `fix` → `pr` → `wait-merge`; resume at the first unticked task in `tasks.md` (parse `- [ ]`/`- [x]` lines); device-test lock held by another issue → `blocked(lock-held)` naming the holder; regression `fail` → `fix`, never `pr`; stalled → `blocked(stall)`; PR ready while `main-health` is failing → `held(main-regression)` (not a Gate 3 invite), except a run whose issue *is* the main-regression fix; PR closed unmerged → `drop` asking for a reason; merged → `dev-check`. Test first.
- [ ] T051 [US4] Add the screenshot driver and evidence script: `FF/templates/integration_test_driver.dart` (screenshot-capable `integrationDriver` writing PNGs to `specs/0NN-*/evidence/<variant>/`), and `FFD/lib/evidence.dart` + `evidence` command that, for each variant in `[1.0-light, 1.0-dark, 2.0-light, 2.0-dark]`, sets `adb shell settings put system font_scale` and `adb shell cmd uimode night`, runs `flutter drive --flavor dev --driver=test_driver/integration_test.dart --target=integration_test/<slug>_test.dart --dart-define=API_BASE_URL=<local_api.emulator_url>`, pulls `uiautomator dump`, and resets both settings in a `finally`. Test with `FakeProcessRunner` (argv order, reset always runs, refuses a prod URL). Test first.
- [ ] T052 [P] [US4] Add `FF/templates/gate3-summary.md` (the 7 sections in github-surface.md).
- [ ] T053 [US4] Write `FF/stages/3-code.md` (Sonnet): `speckit.implement` on the run's `tasks.md`, test-first, commit + push per task; write the feature's own regression suite `integration_test/<slug>_test.dart` first (one test per `quickstart.md` scenario, calling `binding.takeScreenshot` at checkpoints) — it is required, and `ff stage-done --stage code` refuses without it; for every new screen add Flutter accessibility guideline widget tests (`androidTapTargetGuideline`, `textContrastGuideline`, `labeledTapTargetGuideline`); copy the driver template to `test_driver/integration_test.dart` if absent. Any scenario a UI test genuinely can't drive is listed as `agent-check` with the reason (it goes to the Gate 3 summary). `ff stage-done --stage code`.
- [ ] T054 [US4] Write `FF/stages/4-verify.md` (Haiku): run `ff changed`; run the unit commands; `ff lock acquire --kind device` (blocked → stop); `ff local-api start`; `ff regression --url <local_api.emulator_url>` (the **full** suite; any failure → fix loop, whatever caused it); `ff evidence`; run any `agent-check` scenarios by driving the emulator (adb + screenshots) and record them as agent-checked, not tested; coverage; `ff local-api stop` and release the device lock on every exit path; summarise failures (≤ 40 lines each, with `lastPassedOnMain`) into `ff event`; never write tests. Never deploy the branch anywhere. If the emulator or local API cannot start, record every suite as **not run, with reason** (Definition of done item 3) and block.
- [ ] T055 [US4] Write `FF/stages/5-review.md`: launch three Agents in one message — code quality (Sonnet: `review` + `flutter-dart-code-review`, against the constitution and plan), UX (Sonnet: code + `evidence/` against `app.design_doc` and WCAG 2.1 AA), security (Opus: `cso`/`security-review` + `tests.analyze` + `tests.secret_scan` from the merge-base); each returns findings JSON (`source`, `severity`, `summary`, `file`).
- [ ] T056 [US4] Write `FF/stages/6-fix.md`: Opus triage of all findings into `fix-now`/`out-of-scope`/`false-positive` (with `sameAs` where reworded) → `ff findings --add-file`; stalled → stop; `out-of-scope` release blockers appended to `app.release_checklist` in the same commit; others → one follow-up issue each; Sonnet fixer for `fix-now` (test-first where behaviour changes), then re-run stage 4 steps and only the reviewers that raised findings; `ff round`; repeat until clean or capped. Then the final Opus review of the whole PR diff (its findings go through one more triage within the cap). Then open or update the PR (`ff` looks up by branch first) with the Gate 3 summary in the body and as the marked `gate3` comment; `ff stage-done --stage pr` (→ `factory:ready-to-merge`, `waiting-merge`). The PR must not be called PR-ready if any suite did not run or failed. Before inviting the merge, `ff main-health get`: if failing, the summary says "held: main has a known regression (#N)" and the run waits as `held` (unless this run is that fix).
- [ ] T057 [US4] Run quickstart §5 (interrupt mid-stage 3, resume) during pilot 1; record in `STATUS.md`.

---

## Phase 7: User Story 5 — Dev check and prod handoff after merge (P2)

**Independent test**: dev-check half of quickstart §6, §7, and the main-regression scenario.

- [ ] T058 [P] [US5] Test `FFD/test/release_test.dart` (research R12, R13): `dev-run` finds the `release.dev_workflow` run for the merge commit via `gh run list --commit`, build N = `build_number_offset` + run `number`; in progress → `watch`; failed → `blocked(dev-deploy-failed)` with link; no run on a docs-only merge → `nothing-to-release`. `release-check` finds the last Promote to Prod release (`v<version>+<N>`), lists every factory issue merged after its commit with its result against the **current** build N, returns `ready` only when all passed (else names the rest), and returns the exact `gh workflow run "<prod_workflow>" -f build_number=N -f emulator_suites_passed=true` string — `ff` has no code path that runs it; `infraChanged` → blocked with `terraform plan`/`apply` commands, never run. See it fail.
- [ ] T059 [US5] Implement `FFD/lib/release.dart` + `dev-run` and `release-check` commands until T058 passes.
- [ ] T060 [US5] Write `FF/stages/7-release.md` (Haiku): `ff dev-run` (watch / block / nothing-to-release); check out the merge commit; `ff lock acquire --kind device`; `ff regression --url <dev.api_base_url>` (full suite, `dev` flavor); release the lock. **Fail** → `ff main-health set`, then open the fix run: a new issue (or comment on the main-regression issue) with a `fix/<slug>` branch from `main`, starting at the code stage with the failing suites and their output as the spec, so it goes through stages 3–6, Gate 3 (never held itself) and stage 7 again; this feature's run waits as `held(main-regression)`. **Pass** → `ff main-health clear` (if set); `ff release-check`; not `ready` → wait, naming the features still missing a pass on build N; `ready` → post the handoff (features, results, build N, Deploy to Dev link) to each issue, `ff stage-done --stage release` (label `factory:released`, close issue), remove the worktree, and stop with the Promote to Prod command for the maintainer to run, then "publish to users with Play Store: Update Listing or Publish to Production". Never run Promote to Prod.

---

## Phase 8: Pilots, docs, polish

- [ ] T061 Pilot 1 (quickstart §6): the maintainer files a new small user-facing idea; run it end to end. Every factory bug found → a test-first fix task appended here, fixed before continuing.
- [ ] T062 Pilot 2 (quickstart §7): a small backend-touching idea; confirms the pre-merge full suite against the branch's local API (research R11), the post-merge full suite against dev after Deploy to Dev, and the Promote to Prod handoff. If no real dev failure happens during the pilots, exercise the main-regression hold once on purpose (e.g. a deliberately failing assertion on a throwaway PR) and revert.
- [ ] T063 SC-003 review (quickstart §8) of both pilots' `PIPELINE.md` with the maintainer; fix any stop that needed explaining.
- [ ] T064 [P] Update `CLAUDE.md`: replace the `gauntlet-dev` mention in "Workflow: one spec per branch" with Feature Factory; add a short Feature Factory entry to Commands (`/feature-factory <issue>|status|unlock`, config path); add `dart test` in `.claude/skills/feature-factory/ff` to the Definition of done when `ff` changes. Mirror the DoD change in `RELEASE-CHECKLIST.md` §1.
- [ ] T065 [P] Add a `dart test` job for `.claude/skills/feature-factory/ff` to `.github/workflows/tests.yml` (path-filtered to that folder; `pr-check.yml` was replaced by the Tests workflow).
- [ ] T066 Final gate: `dart test` + `dart analyze` in `FFD`, `flutter test`, `dotnet test FoodManager.slnx`; open the PR for 021 with the DoD statement (device suites: not applicable to tooling, except the pilots' own PRs).

---

## Dependencies

- Phase 1 → Phase 2 → US1 (Phase 3). US1 is the MVP and a prerequisite for all later stories (SKILL.md loop, `begin`, `next`).
- T036c–T036d before T035 (the Food Manager config must use the new keys and labels); T036e any time before the pilots.
- T047a–T047c before T054 and T060; T047c before T050 (the `held` path) and T037 (status shows main health).
- US2 needs only Phase 2 + T032; can run alongside US3.
- US3 needs US1.
- US4 needs US3 (it builds from a spec'd, approved run).
- US5 needs US4 (it releases a merged PR).
- Pilots (T061–T063) need US1–US5. T064/T065 can happen any time after T032.

## Parallel opportunities

- Phase 2: T008, T010, T012, T016 tests are independent files — write together; T018 after T016 (uses `commonDir`).
- US1: T024 alongside T022; T031 and T033 alongside any `ff` task.
- US4: T046, T047a, T047b, T047c, T048, T052 together; stage prompts T053–T056 can be drafted in parallel once T050 is done.
- Polish: T064, T065 together.

## Implementation strategy

1. **MVP = Phases 1–3**: triage real ideas to a research verdict. Stop and use it on 1–2 ideas before going on.
2. Add US2 (status) + US3 (spec) → ideas can be taken to an approved spec.
3. Add US4 → approved specs become clean PRs.
4. Add US5 → merged PRs are checked on dev and handed off for Promote to Prod.
5. Pilots → v1 done (SC-001–SC-005). Then plugin extraction (a later spec).
