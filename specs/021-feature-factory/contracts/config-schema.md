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
  suites: integration_test/                      # relative to flutter_dir
  required_when_changed:                         # Definition of done item 2
    - lib/services/ai_categorization_service.dart
    - lib/services/alexa_connection_service.dart
    # …
  boot: ./deploy/run.ps1 -BootOnly               # optional; else `emulator -avd <avd>`

dev:
  api_base_url: https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com
  deploy: gh workflow run deploy-aws.yml --ref {branch} -f env=dev
  deploy_workflow: deploy-aws.yml                # watched with `gh run watch`

backend:
  paths: [src/FoodManager.Api/, src/FoodManager.Shared/, src/FoodManager.AlexaLambda/, infra/]
  infra_paths: [infra/]                          # changes here → stop with terraform commands
  prod_deploy_command: gh workflow run deploy-aws.yml --ref main -f env=prod
  smoke_check: optional command; exit 0 = healthy, read-only

release:
  bump_workflow: bump-version.yml
  release_workflow: release-flutter.yml
  prod_api_base_url: https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com   # used only to refuse it as a dev URL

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
(`pwsh` if present, else `bash`); exit code is authoritative.

## Checks performed by `ff doctor`

| Check | Failure message pattern |
|---|---|
| file parses, schema 1, no unknown keys | `models.reviw_code: unknown key — did you mean review_code?` |
| paths exist | `app.flutter_dir: src/Foo does not exist` |
| `gh auth status` ok, repo resolvable | `gh: not signed in — run gh auth login` |
| AVD exists | `device.avd: FoodManager_API35 not found — run emulator -list-avds` |
| workflows exist in `.github/workflows/` | `release.bump_workflow: bump-version.yml not found` |
| `dev.api_base_url` ≠ `release.prod_api_base_url` | `dev.api_base_url: is the prod API — never allowed — dev work must never target prod` |
| tools on PATH: `flutter`, `dart`, `adb`, `gitleaks`, `firecrawl` | `gitleaks not found — winget install gitleaks` |
| labels + issue form present | `labels missing: factory:blocked — run /feature-factory setup` |
