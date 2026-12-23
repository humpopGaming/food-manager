# Contract: `.claude/feature-factory.yml`

Every key below is required unless marked optional. All paths are relative to the repository root. `ff doctor` rejects unknown keys (typos
fail loudly) and reports each problem as `<key>: <problem> — <how to fix>`.

```yaml
schema: 1

app:
  name: Food Manager
  flutter_dir: src/FoodManager.Flutter          # must exist, must contain pubspec.yaml
  design_doc: DESIGN.md                          # optional; UX review skips DESIGN checks if absent
  release_checklist: RELEASE-CHECKLIST.md        # optional; out-of-scope blockers go here
  constitution: .specify/memory/constitution.md  # must exist (spec-kit required)

worktrees_dir: ../food-manager.worktrees         # relative to repo root; created if missing

tests:
  unit:                                          # run in order; all must pass
    - { run: flutter test, cwd: src/FoodManager.Flutter }
    - { run: dotnet test FoodManager.slnx, when_changed: [src/FoodManager.Api/, src/FoodManager.Shared/, src/FoodManager.AlexaLambda/, tests/] }
  analyze: { run: dart analyze --fatal-infos, cwd: src/FoodManager.Flutter }
  secret_scan: { run: "gitleaks detect --no-banner --log-opts={base}..HEAD" }
  coverage: { run: flutter test --coverage, cwd: src/FoodManager.Flutter, lcov: coverage/lcov.info }

device:
  avd: FoodManager_API35                         # must appear in `emulator -list-avds`
  suites: integration_test/                      # relative to flutter_dir; EVERY *_test.dart here runs on every device run
  test_args: --flavor dev                        # optional; added to every `flutter test` / `flutter drive`
  boot_timeout_seconds: 300                      # optional, default 300
  local_api_suites: [integration_test/a_test.dart] # optional; on a dev run these use the local API (they need its Development-only endpoints), never skipped
  required_when_changed:                         # optional; only called out in the Gate 3 summary, never used to skip suites
    - lib/services/ai_categorization_service.dart
    - lib/services/alexa_connection_service.dart
    # …
  boot: ./deploy/run.ps1 -BootOnly               # optional; else `emulator -avd <avd>`

local_api:                                       # pre-merge device runs (research R11)
  start: dotnet run --project src/FoodManager.Api -- --environment Development   # run from the feature worktree root
  emulator_url: https://10.0.2.2:5001            # API_BASE_URL for the app on the emulator
  health_url: https://localhost:5001/health      # polled from this machine until it answers
  startup_timeout_seconds: 240                   # optional, default 180

dev:                                             # post-merge device runs (research R12)
  api_base_url: https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com

backend:
  paths: [src/FoodManager.Api/, src/FoodManager.Shared/, src/FoodManager.AlexaLambda/, infra/]   # called out in the Gate 3 summary
  infra_paths: [infra/]                          # changes here → stop with terraform commands

release:
  dev_workflow: deploy-to-dev.yml                # deploys main to dev on every merge; watched, never dispatched
  prod_workflow: promote-to-prod.yml             # printed for the maintainer to run; never run by the factory
  build_number_offset: 100                       # optional, default 0; build N = offset + dev workflow run number
  dev_ignored_paths: ['**.md', 'specs/**', 'docs/**']   # optional; the dev workflow's paths-ignore (merge touching only these → no dev build)
  prod_api_base_url: https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com   # used only to refuse it as a device-run URL

research:
  max_pages: 15

fix_loop:
  cap: 3
  stall_rounds: 2

locks:
  stale_after_minutes: 120

gates:
  approvers: []            # optional; empty = repository owner only

models:                    # opus | sonnet | haiku
  research: sonnet
  spec: opus
  code: sonnet
  tests: haiku
  review_code: sonnet
  review_ux: sonnet
  security: opus
  triage: opus
  fixer: sonnet
  final_review: opus
  status: haiku
  release: haiku
```

`{branch}` and `{base}` are substituted by `ff`. Commands run through the platform shell
(`cmd` on Windows, else `sh`); exit code is authoritative.

## Keys removed 2026-10-02

A config that still has one of these is refused with what replaced it, e.g.
`dev.deploy: removed 2026-10-02 — feature branches are never deployed to dev; pre-merge device runs use local_api`.

| Removed | Replaced by |
|---|---|
| `dev.deploy`, `dev.deploy_workflow` | `local_api` (pre-merge) and `release.dev_workflow` (post-merge) |
| `release.bump_workflow` | nothing — the build number comes from `release.dev_workflow` |
| `release.release_workflow` | `release.prod_workflow` |
| `backend.prod_deploy_command`, `backend.smoke_check` | the Promote to Prod handoff; the dev workflow runs the smoke test |

## Checks performed by `ff doctor`

| Check | Failure message pattern |
|---|---|
| file parses, schema 1, no unknown keys | `models.reviw_code: unknown key — did you mean review_code?` |
| paths exist | `app.flutter_dir: src/Foo does not exist` |
| `gh auth status` ok, repo resolvable | `gh: not signed in — run gh auth login` |
| AVD exists | `device.avd: FoodManager_API35 not found — run emulator -list-avds` |
| workflows exist in `.github/workflows/` | `release.prod_workflow: promote-to-prod.yml not found` |
| neither device URL is `release.prod_api_base_url` | `local_api.emulator_url: is the prod API — never allowed — …` |
| tools on PATH: `flutter`, `dart`, `adb`, `emulator`, `gitleaks`, `firecrawl`, `gh` | `gitleaks: not found on PATH — winget install gitleaks` |
| the first word of `local_api.start` on PATH | `local_api.start: dotnet not found on PATH — install it, or fix local_api.start` |
| labels + issue form present | `labels: missing factory:blocked — run /feature-factory setup` |
