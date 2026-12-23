/// The full example from contracts/config-schema.md (Food Manager values).
const fullConfigYaml = '''
schema: 1

app:
  name: Food Manager
  flutter_dir: src/FoodManager.Flutter
  design_doc: DESIGN.md
  release_checklist: RELEASE-CHECKLIST.md
  constitution: .specify/memory/constitution.md

worktrees_dir: ../food-manager.worktrees

tests:
  unit:
    - { run: flutter test, cwd: src/FoodManager.Flutter }
    - { run: dotnet test FoodManager.slnx, when_changed: [src/FoodManager.Api/, src/FoodManager.Shared/] }
  analyze: { run: dart analyze --fatal-infos, cwd: src/FoodManager.Flutter }
  secret_scan: { run: "gitleaks detect --no-banner --log-opts={base}..HEAD" }
  coverage: { run: flutter test --coverage, cwd: src/FoodManager.Flutter, lcov: coverage/lcov.info }

device:
  avd: FoodManager_API35
  suites: integration_test/
  test_args: --flavor dev
  local_api_suites: [integration_test/needs_local_api_test.dart]
  required_when_changed:
    - lib/services/ai_categorization_service.dart

local_api:
  start: dotnet run --project src/FoodManager.Api -- --environment Development
  emulator_url: https://10.0.2.2:5001
  health_url: https://localhost:5001/health

dev:
  api_base_url: https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com

backend:
  paths: [src/FoodManager.Api/, src/FoodManager.Shared/, infra/]
  infra_paths: [infra/]

release:
  dev_workflow: deploy-to-dev.yml
  prod_workflow: promote-to-prod.yml
  build_number_offset: 100
  prod_api_base_url: https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com

research:
  max_pages: 15

fix_loop:
  cap: 3
  stall_rounds: 2

locks:
  stale_after_minutes: 120

gates:
  approvers: []

models:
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
''';
