# Research: Feature Factory (021)

Phase 0 for [plan.md](plan.md). Each entry: Decision / Rationale / Alternatives considered.
Product decisions are already fixed in [spec.md](spec.md) § Decisions; this file settles the
technical ones.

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
- `device-test.lock.json` — the single emulator + dev-backend lock (holder issue, session
  id, since, branch on dev).
- `run-<issue>.lock.json` — "a session is driving this issue" (edge case: two sessions on
  one issue).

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
and finding fingerprints, the status comment id, the release-lock answer. `PIPELINE.md` is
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
- **Screenshots** come from the feature's own integration test: the code stage writes
  `integration_test/<feature>_evidence_test.dart`, one test per `quickstart.md` scenario,
  calling `binding.takeScreenshot('<scenario>')` at each checkpoint, driven by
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

## R10. Which API the emulator suites call

**Decision**: Device suites always run with `--dart-define=API_BASE_URL=<config.dev.api_base_url>`
(Food Manager: `https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com`). `ff` refuses any
config whose dev URL equals `release.prod_api_base_url`.

**Rationale**: CLAUDE.md: a build with no `API_BASE_URL` fails every server call with a
misleading error, and dev work must never target prod. The explicit check makes that rule
enforceable, not just documented.

## R11. Deploying a branch to dev

**Decision**: `gh workflow run deploy-aws.yml --ref <branch> -f env=dev`, then `gh run
watch --exit-status`. Config key `dev.deploy` holds the command, so other repos set their
own.

**Rationale**: Uses the existing OIDC path, so no AWS credentials are needed locally and
the run is visible in the GitHub `api-dev` environment history. **Open risk**: if the
`api-dev` environment restricts deployment branches, a feature branch will be refused — `ff
doctor` checks the environment's branch policy and the fallback is `deploy/aws/deploy-code.ps1
-Env dev` with the maintainer's dev credentials. Verified during pilot 2.

**Restore on release**: the same command with `--ref main`.

## R12. Release: the tag does not trigger the release workflow by itself

**Finding**: `bump-version.yml` pushes its tag with the default `GITHUB_TOKEN`. GitHub does
not start other workflows from events created by that token, so the `v*` tag push does
**not** run `release-flutter.yml`.

**Decision**: Stage 7 runs `gh workflow run bump-version.yml -f bump=<patch|minor|major>`,
waits for it, pulls `main` to read the new version, then runs `gh workflow run
release-flutter.yml --ref main` (its `workflow_dispatch` derives the tag from
`pubspec.yaml`), and waits for it. Reported link: the GitHub Release plus "Play internal
track draft".

**Rationale**: Works with the workflows as they are. Changing `bump-version.yml` to push
with a PAT would be a separate, security-relevant decision.

## R13. Prod backend stop and smoke check

**Decision**: When the merged diff touches `config.backend.paths`, stage 7 blocks with the
exact command (`gh workflow run deploy-aws.yml --ref main -f env=prod`) and records the
`main` SHA. On the next run, `ff` finds the latest successful `deploy-aws.yml` run for
`env=prod` at or after that SHA, then checks the smoke-test result using
`config.backend.smoke_check` (Food Manager: the smoke Lambda's latest CloudWatch result,
read-only). No match → still blocked, saying which of the two is missing.

**Rationale**: Read-only prod inspection is allowed (CLAUDE.md); deploying is not the
agent's call (FR-008).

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
