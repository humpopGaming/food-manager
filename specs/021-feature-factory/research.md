# Research: Feature Factory (021)

Phase 0 for [plan.md](plan.md). Each entry: Decision / Rationale / Alternatives considered.
Product decisions are already fixed in [spec.md](spec.md) § Decisions; this file settles the
technical ones.

> **Revision 2026-10-02.** The release process changed (Deploy to Dev on merge, manual
> Promote to Prod, no version bump) and regression testing is now the full suite on every
> emulator run. R5, R6, R9, R10, R11, R12 and R13 are rewritten below; R17 and R18 are new.
> The old R11 (branch deploys to dev), R12 (`bump-version.yml` + `release-flutter.yml`) and
> R13 (prod deploy stop + smoke check) are superseded.

## R1. Where logic lives: skill Markdown vs helper CLI

**Decision**: Split by kind of work.
- **Skill Markdown** (`SKILL.md` + one prompt file per stage) holds judgement work: what
  each subagent is asked to do, which installed skills it calls, and how to report.
- **A small Dart CLI, `ff`**, holds every deterministic rule: config loading and
  validation, reading and writing the run state, label moves, gate-command parsing,
  `PIPELINE.md` rendering, the status-comment mirror, locks, and the stall/cap rule.
  The skill calls `ff` and acts on its JSON output.

**Rationale**: FR-015 requires the rules to be tested first. Rules written as prose in a
prompt cannot be tested and drift between runs; a CLI can. It also keeps "why it stopped"
messages identical every time (SC-003), because `ff` produces them rather than the model.

**Alternatives considered**: All-Markdown skill (untestable, violates FR-015); a full
agent program calling the Claude API (rejected in the grilling — skills already exist and
the factory runs inside Claude Code).

## R2. Helper language

**Decision**: Dart (≥ 3.3), as a standalone package at `.claude/skills/feature-factory/ff/`
with its own `pubspec.yaml`. Run as `dart run <skill-dir>/ff/bin/ff.dart <command>`.
Dependencies: `args`, `yaml`; dev: `test`, `lints`.

**Rationale**: Every target repo is a Flutter app, so the Dart SDK is guaranteed wherever the
factory runs, on any OS — unlike PowerShell (Windows-only in practice) or Python (only
present here for `tools/categorization`). It stays self-contained for the plugin extraction.
Tested with `dart test`, same idiom as the app.

**Alternatives considered**: PowerShell (the repo's deploy scripts use it, but not portable
to other maintainers' machines); Python (extra runtime to require of every app repo);
Node (same).

**Cost**: `dart run` compiles on first use (~2–4 s). Acceptable for a tool invoked a few
times per stage. `dart compile exe` is not needed until it shows up as a problem.

## R3. GitHub access

**Decision**: `ff` shells out to the `gh` CLI (`gh issue view --json`, `gh issue edit
--add-label/--remove-label`, `gh api` for editing one comment, `gh pr view`, `gh run
watch`), through one `GitHub` interface with a fake for tests.

**Rationale**: `gh` is already the repo's GitHub tool and holds the maintainer's auth; no
token handling in the factory. The interface boundary is what makes the rules testable
without a network.

**Alternatives considered**: A Dart GitHub REST package (new dependency plus its own token
management); GitHub MCP (not installed, and harder to fake).

## R4. Identifying the repo owner for gate commands

**Decision**: `gh repo view --json owner` gives the owner login; gate commands are accepted
only from comments whose `author.login` equals it. For org-owned repos a config key
`gates.approvers: [login]` overrides.

**Rationale**: Matches FR-007 with zero setup on personal repos, and stays correct once the
plugin is used by a repo under an organisation.

## R5. Where locks live so every worktree sees them

**Decision**: Under the repo's **common git directory** (`git rev-parse --git-common-dir`,
i.e. the main checkout's `.git/`), in `feature-factory/`:
- `device-test.lock.json` — the emulator lock (holder issue, session id, since). It no
  longer covers a dev backend, because feature branches never go to dev.
- `run-<issue>.lock.json` — "a session is driving this issue" (edge case: two sessions on
  one issue).

Main health (R18) is **not** kept here. It must be the same for every clone and every
session, so it lives on GitHub.

Created atomically (exclusive create); a lock older than a configurable age is reported as
**stale** by `status` but never auto-broken — `/feature-factory unlock` breaks it.

**Rationale**: All worktrees of one repo share that directory; it is never committed or
pushed; it is gone if the clone is deleted, which is correct because the emulator and
sessions are local.

**Alternatives considered**: A file in the main working tree (visible to `git status`, easy
to commit by mistake); the user temp dir (not tied to the repo, collides across repos).

## R6. Run state: what is stored vs derived

**Decision**: The only stored state is (a) the issue's `factory:*` label, (b) the committed
files in the feature folder, and (c) a small `PIPELINE.state.json` next to `PIPELINE.md`
that holds what cannot be derived from files — gate decisions seen, fix-loop round counts
and finding fingerprints, the status comment id, and the dev run (merge commit, build N,
Deploy to Dev run id, suite result). `PIPELINE.md` is
**rendered** from the JSON plus the timeline so the two never disagree.

**Rationale**: The stall rule ("same finding survives 2 rounds") needs finding identity
across sessions; the mirror needs the comment id; neither is derivable. Keeping them
machine-readable avoids parsing Markdown back.

**Alternatives considered**: State only inside `PIPELINE.md` (fragile parsing); state in
the status comment (requires network to resume, and comments can be edited by anyone with
write access).

## R7. Finding identity for the stall rule

**Decision**: fingerprint = hash of (reviewer, rule or category, file path, normalised
one-line summary). Line numbers excluded, since fixes move them. Triage (Opus) may mark a
new finding as "same as <fingerprint>" when wording changed; `ff` counts it against the
original.

**Rationale**: Exact text match under-counts (reviewers reword); line match over-counts.

## R8. Subagents and models

**Decision**: Each stage runs through the Agent tool with `model` set from
`config.models.<role>` (`opus` / `sonnet` / `haiku`). The orchestrating session only runs
`ff`, launches agents, and relays. Stage prompts are self-contained files
(`stages/<n>-<name>.md`) that include the feature folder path and the exact `ff` commands
to call.

**Rationale**: FR-009. Explicit model on each call holds whatever model the maintainer's
session is using. Self-contained prompts make a stage re-runnable on its own (`--stage`).

## R9. Emulator evidence capture

**Decision**:
- **Screenshots** come from the feature's own integration suite (R17): the code stage writes
  `integration_test/<feature>_test.dart`, one test per `quickstart.md` scenario, calling
  `binding.takeScreenshot('<scenario>')` at each checkpoint. The same file is both the
  feature's regression suite and its evidence. It is driven by
  `flutter drive --driver=test_driver/integration_test.dart` (the screenshot-capable
  runner; added to the app repo on first use).
- **The four variants** (1× / 2.0 font scale × light / dark) are set before each run with
  `adb shell settings put system font_scale <n>` and `adb shell cmd uimode night yes|no`,
  and reset afterwards.
- **Accessibility tree**: `adb shell uiautomator dump /sdcard/ui.xml` + `adb pull` at
  each checkpoint, via a host-side hook in the driver.
- Evidence lands in `specs/0NN-*/evidence/` (committed; PNGs only for the PR summary).

**Rationale**: Deterministic and repeatable — the same scenarios re-run after every fix
round. Driving the app by hand-written taps from the orchestrator (e.g. the `run` skill)
cannot be repeated reliably across rounds.

**Alternatives considered**: `run` skill walkthrough (not repeatable); golden tests (no real
device, misses platform text scaling).

## R10. Which API the emulator suites call (revised 2026-10-02)

**Decision**: Two cases, both with an explicit `--dart-define=API_BASE_URL=…` and the `dev`
flavor:
- **Pre-merge** (stage 4, fix-loop re-verify): the local API from R11, at
  `config.local_api.emulator_url` (Food Manager: `https://10.0.2.2:5001`).
- **Post-merge** (stage 7): the dev API, `config.dev.api_base_url` (Food Manager:
  `https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com`).

`ff` refuses any config where either URL equals `release.prod_api_base_url`, and refuses
to start a device run with no URL.

**Rationale**: CLAUDE.md: a build with no `API_BASE_URL` fails every server call with a
misleading error, and dev work must never target prod. The explicit check makes that rule
enforceable, not just documented.

## R11. Running the branch's API locally (revised 2026-10-02; replaces branch deploys to dev)

**Decision**: Before the pre-merge device run, `ff` starts the API from the branch with
`config.local_api.start` (Food Manager, to confirm at setup: `dotnet run --project
src/FoodManager.Api --urls https://0.0.0.0:5001`, default `Storage:Backend` = JSON/SQLite).
It waits until `config.local_api.health_url` answers, runs the suites, then stops the
process in a `finally`. The API runs for every pre-merge device run, not only
backend-touching ones, because the regression suite includes server flows (sharing, sync,
Alexa link) whatever the change was.

**Rationale**: The maintainer chose to keep feature branches off dev AWS: no dev lock, no
queueing behind another feature's deploy, no branch-policy problems, and no AWS
credentials. What the local API can't show (DynamoDB, permissions, Lambda packaging, API
Gateway) is covered by the DynamoDB contract tests in the Tests check and by the
post-merge dev run (R12).

**Resolved (T036c)**: `Program.cs` binds `https://localhost:5001` only in the Development
environment and there is no launch profile, so the start command passes it explicitly:
`dotnet run --project src/FoodManager.Api -- --environment Development`. The emulator's
`10.0.2.2` maps to this machine's loopback, and the dev app's HTTP clients already accept the
local certificate for that host (`badCertificateCallback` in the services). `doctor` checks
`dotnet` is on PATH. If something else is already answering the port (e.g. an API you
started by hand from `main`), `local-api start` refuses, because the suite would test that
instead of the branch.

**Alternatives considered**: deploying the branch to dev (the old R11; rejected by the
maintainer, 2026-10-02); local API only for backend-touching changes (would skip server
flows in the regression suite for app-only changes).

## R12. Post-merge dev run (revised 2026-10-02; replaces version bump + release workflow)

**Decision**: When the PR is merged, stage 7:
1. Finds the Deploy to Dev run for the merge commit: `gh run list --workflow
   "<config.release.dev_workflow>" --commit <sha> --json databaseId,number,status,conclusion`.
   Build N = `config.release.build_number_offset` (Food Manager: 100) + the run `number`.
   Still running → `gh run watch --exit-status`. Failed → `blocked(dev-deploy-failed)` with
   the run link and log excerpt. No run because the merge was docs-only → says so and ends
   with nothing to hand off.
2. Checks out the merge commit in the feature worktree (detached), builds the `dev` flavor
   with the dev API URL (R10), takes the device lock, and runs the full suite (R17).
3. Records the result in the run state (R6) and in main health (R18).

**Rationale**: Deploy to Dev already runs the tests, deploys the API and runs the smoke
test, so the factory only needs to find it, wait for it and test the result on the
emulator. The emulator build uses the same commit and dev API as build N. It is not the
Play-installed binary, but nothing about the app code differs.

**Alternatives considered**: installing build N from Play on the emulator (needs a signed-in
Play account on the AVD; fragile).

## R13. Promote to Prod handoff (revised 2026-10-02; replaces the prod deploy stop)

**Decision**: When the dev run passes, `ff release-check`:
- finds the last prod release: the newest GitHub Release created by Promote to Prod
  (`v<version>+<N>`), and its commit;
- lists every factory issue whose PR merged after that commit, each with its dev run
  result against the **current** dev build (dev may have moved on since this feature's own
  run);
- returns `ready` only when all of them passed against the current build N, otherwise names
  the ones that haven't.

On `ready`, the stage posts the handoff (features, build N, Deploy to Dev link) and stops
with `gh workflow run "<config.release.prod_workflow>" -f build_number=N -f
emulator_suites_passed=true`. It never runs this. Promote to Prod itself refuses unless dev
runs exactly build N, which is a second check.

**Rationale**: Prod is always the maintainer's click (FR-008). Promote to Prod ships the
whole commit, so every feature in it must be green. Infra changes still block with the
exact `terraform plan`/`apply` commands (unchanged).

## R14. Static analysis and secret scan (security stage)

**Decision**: `dart analyze --fatal-infos` in the Flutter dir (already clean on `main` is
assumed; checked at first run), plus `gitleaks detect --log-opts=<base>..HEAD` on the
branch diff. Missing `gitleaks` is a `doctor` failure with the install command
(`winget install gitleaks`). Both are config commands.

**Rationale**: Detekt/Lint from the handover are Kotlin tools; these are the Flutter
equivalents. Scanning only the diff avoids re-flagging history.

## R15. Idempotence mechanics

**Decision**: Every external write is keyed:
- Comments carry a hidden marker `<!-- feature-factory:<issue>:<kind> -->`; `ff` looks for
  the marker before posting and edits instead of posting again.
- PRs are looked up by head branch before creating.
- Labels are set, not toggled.
- Commits and pushes happen after `PIPELINE.state.json` is updated, so a crash leaves at
  worst a re-doable step, never a lost one.

**Rationale**: FR-004 / SC-004.

## R16. Testing the factory itself

**Decision**:
- `dart test` for `ff`, test-first (fakes for `gh`, `git`, `adb`, clock, file system root).
- Skill Markdown is proven by the two pilots (SC-001–SC-003), with each pilot's
  `PIPELINE.md` reviewed against SC-003.
- A dry-run mode (`ff --dry-run`) prints the GitHub/git/adb writes it would make, used to
  check the skeleton against a real issue before any writes.

**Rationale**: Constitution III (test-first) applies to code; the Markdown is instructions,
tested by use.

## R17. The full regression suite (new 2026-10-02)

**Decision**:
- `ff` lists every `*_test.dart` under `config.device.suites` (Food Manager:
  `integration_test/`) and runs each one with `flutter test --flavor dev <file>
  --dart-define=API_BASE_URL=<url>`, one at a time on the locked emulator. It records each
  suite's pass/fail, duration and first failure (≤ 40 lines).
- Every device run runs every suite. `device.required_when_changed` is no longer used to
  choose suites; it only decides which suites the Gate 3 summary calls out as directly
  affected.
- **Any failure blocks**, including ones the change didn't cause. For a failing suite, `ff`
  also reports the last commit on `main` where it passed (from earlier dev runs in run
  state), so a pre-existing failure is easy to tell apart.
- Total suite time is printed on every run, so growth is visible.
- Stage 3 writes `integration_test/<slug>_test.dart` (one test per `quickstart.md`
  scenario, with screenshots, R9). Once merged, it is part of the suite for every later
  feature.

**Rationale**: The maintainer's goal is that a change can't introduce a bug unnoticed, and
that automated UI tests catch it instead of manual testing. Running only "related" suites
misses exactly the regressions that matter: the ones nobody expected.

**Alternatives considered**: feature-related suites only (rejected 2026-10-02); an agent
exploring the app by hand (not repeatable; kept only as a fallback for a scenario a UI test
can't drive, listed in the Gate 3 summary).

## R18. Main health: holding features while `main` is red (new 2026-10-02)

**Decision**: Main health lives on GitHub, so every clone and session sees the same value.
It is a pinned issue labelled `factory:main-regression`, opened by `ff` when a post-merge
dev run fails. The issue body holds the commit, build N, the failing suites and a link to
the fix branch's run. It is closed when a later dev run passes. `ff next` checks for it
before Gate 3: if it is open, every feature waits as `held(main-regression)` instead of
asking for a merge. That includes the fix itself, which is never held.

The fix loop opens a new factory run for that issue (`ff begin --issue <M> --fix`), kind
`fix`, starting at the code stage with the failing suites as its brief (`fix.md`). Its
branch stays on the `0NN-<slug>` scheme so spec numbering stays unique. It goes through
stages 3–6 and Gate 3 like any feature (never held), then stage 7 again.

**Rationale**: A label plus an issue is the GitHub-native state machine the design already
uses (no new storage), and it is visible in the GitHub app without running the factory.

**Alternatives considered**: a file under the git common dir (only this clone sees it); a
repo variable (needs extra `gh` scopes and is invisible in the issue list).
