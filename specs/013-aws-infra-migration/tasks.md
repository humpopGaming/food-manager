# Tasks: AWS infrastructure migration

**Input**: Design documents from `specs/013-aws-infra-migration/` (plan.md, research.md,
data-model.md, contracts/repository-contracts.md, quickstart.md) plus
`docs/designs/2026-09-05-aws-architecture-redesign.md` (T1-T13, cross-referenced below).

**Tests**: Included — constitution Principle III (Test-First, NON-NEGOTIABLE) and the
design doc's test-review decision both require contract tests written before each
DynamoDB repository implementation.

**Organization**: Grouped by user story from spec.md (US1 no-regression, US2 cost,
US3 post-deploy verification, US4 one-cloud). US1 and US3 are both P1 — US1 first
because US3's smoke test needs a working migrated backend to check.

## Format: `[ID] [P?] [Story] Description`

> **Execution status (2026-09-06):** code + infra built, env-parameterized, locally verified (`sam local invoke` all 3 Lambdas, `dotnet test` 314/314, `terraform validate`). Nothing applied to AWS yet. Run the ordered steps in **`RUNBOOK.md`** (this machine's classifier blocks the agent from AWS-mutating commands). Tooling/access map in **`AUTONOMY-REQUIREMENTS.md`**. T039 done; Lambda packaging bugs found & fixed (commit 23ad81d).


## Path Conventions

.NET solution at repo root (`FoodManager.slnx`): `src/`, `tests/` at repo root, plus new
`infra/` (Terraform) and `tools/migrate-to-dynamodb/`.

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: New project scaffolding, before any AWS resource or repository code exists.

- [x] T001 Create `infra/` directory with `main.tf`, `providers.tf` (aws provider, S3+DynamoDB remote state backend per quickstart.md) — design doc T1
- [x] T002 [P] Create `NAMING.md` at repo root per design doc §5 — design doc T7
- [x] T003 [P] Create new project `src/FoodManager.AlexaLambda/FoodManager.AlexaLambda.csproj` (net10.0, references `FoodManager.Shared`, package `Alexa.NET` + `Amazon.Lambda.Core` + `Amazon.Lambda.Serialization.SystemTextJson`)
- [x] T004 [P] Create new project `src/FoodManager.SmokeTest/FoodManager.SmokeTest.csproj` (net10.0, `Amazon.Lambda.Core` + `AWSSDK.CloudWatch`)
- [x] T005 [P] Create new project `tools/migrate-to-dynamodb/MigrateToDynamoDb.csproj` (net10.0 console app, references `FoodManager.Shared`, `AWSSDK.DynamoDBv2`, `sqlite-net-pcl`)
- [x] T006 Add `src/FoodManager.AlexaLambda`, `src/FoodManager.SmokeTest`, `tools/migrate-to-dynamodb` to `FoodManager.slnx`
- [x] T007 [P] Add `AWSSDK.DynamoDBv2` and `Amazon.Lambda.AspNetCoreServer` package references to `src/FoodManager.Api/FoodManager.Api.csproj`
- [x] T008 [P] Add `dynamodb-local` GitHub Actions service container to `.github/workflows/pr-check.yml` per quickstart.md

**Checkpoint**: Solution builds with new empty projects; CI has a DynamoDB Local service container available.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: The DynamoDB table and IAM/AWS plumbing every user story's code depends on.

**⚠️ CRITICAL**: No repository implementation work can begin until T009-T013 exist (even against DynamoDB Local, the table schema must be defined first).

- [x] T009 `infra/dynamodb.tf` — define table `ddb-foodmgr-core-prod-euw1` (on-demand billing) with GSI1-GSI4 per data-model.md, TTL attribute for AuthorizationCode
- [x] T010 `infra/iam.tf` — least-privilege deploy role (Lambda, DynamoDB, API Gateway, `iam:PassRole`, CloudWatch, SNS only — NOT AdministratorAccess, per research.md's OIDC finding)
- [x] T011 `infra/lambda.tf` — Lambda function resources for `lambda-foodmgr-api-prod-euw1` and `lambda-foodmgr-alexa-prod-euw1` (definitions only, code deployed separately per quickstart.md)
- [x] T012 [P] `infra/monitoring.tf` — CloudWatch alarms (error rate, Duration/Init Duration) + SNS topic `sns-foodmgr-alerts-prod`
- [x] T013 [P] Create `tests/FoodManager.Api.Tests/DynamoDbTestFixture.cs` — shared xUnit fixture that stands up a table against `http://localhost:8000` (DynamoDB Local) for contract tests to share

**Checkpoint**: `terraform plan` (against a sandbox/dev AWS account, not prod) shows the table + IAM role + Lambda shells with no errors. Contract test fixture connects to DynamoDB Local.

---

## Phase 3: User Story 1 — Existing app and voice users notice nothing (Priority: P1) 🎯 MVP

**Goal**: Every existing capability works identically against the new AWS backend.

**Independent Test**: Full `dotnet test FoodManager.slnx` pass (existing suite, unmodified,
proves no regression) + new contract test suites pass against both old and new
implementations + manual Alexa voice flow + Flutter household-sharing flow against the
migrated backend.

### Tests for User Story 1 (write first, must fail before implementation exists)

- [x] T014 [P] [US1] Contract test base class `ShoppingListRepositoryContractTests` in `tests/FoodManager.Api.Tests/ShoppingListRepositoryContractTests.cs`, parameterized over `{JsonShoppingListRepository, DynamoDbShoppingListRepository}`
- [x] T015 [P] [US1] Contract test base class `CategoryRepositoryContractTests` in `tests/FoodManager.Api.Tests/CategoryRepositoryContractTests.cs`, parameterized over `{JsonCategoryRepository, DynamoDbCategoryRepository}`
- [x] T016 [P] [US1] Contract test base class `HouseholdRepositoryContractTests` in `tests/FoodManager.Api.Tests/HouseholdRepositoryContractTests.cs`, parameterized over `{SqliteHouseholdRepository, DynamoDbHouseholdRepository}`
- [x] T017 [P] [US1] Contract test base class `MembershipRepositoryContractTests` in `tests/FoodManager.Api.Tests/MembershipRepositoryContractTests.cs`, parameterized over `{SqliteMembershipRepository, DynamoDbMembershipRepository}`
- [x] T018 [P] [US1] Contract test base class `InviteRepositoryContractTests` in `tests/FoodManager.Api.Tests/InviteRepositoryContractTests.cs`, parameterized over `{SqliteInviteRepository, DynamoDbInviteRepository}` — MUST include a concurrent-redemption test asserting exactly one of two simultaneous `RedeemAndCreateMembershipAsync` calls for the same code succeeds (spec FR-004/SC-007)
- [x] T019 [P] [US1] Contract test base class `UserAccountRepositoryContractTests` in `tests/FoodManager.Api.Tests/UserAccountRepositoryContractTests.cs`, parameterized over `{SqliteUserAccountRepository, DynamoDbUserAccountRepository}`
- [x] T020 [P] [US1] Contract test base class `AlexaOAuthTokenRepositoryContractTests` in `tests/FoodManager.Api.Tests/AlexaOAuthTokenRepositoryContractTests.cs`, parameterized over `{SqliteAlexaOAuthTokenRepository, DynamoDbAlexaOAuthTokenRepository}` — assert only hashes are ever persisted
- [x] T021 [P] [US1] Contract test base class `AppSessionTokenRepositoryContractTests` in `tests/FoodManager.Api.Tests/AppSessionTokenRepositoryContractTests.cs`, parameterized over `{SqliteAppSessionTokenRepository, DynamoDbAppSessionTokenRepository}` — assert same-device-pair token revocation behavior preserved
- [x] T022 [P] [US1] Contract test base class `AuthorizationCodeRepositoryContractTests` in `tests/FoodManager.Api.Tests/AuthorizationCodeRepositoryContractTests.cs`, parameterized over `{SqliteAuthorizationCodeRepository, DynamoDbAuthorizationCodeRepository}`

### Implementation for User Story 1

- [x] T023 [P] [US1] Implement `DynamoDbShoppingListRepository` in `src/FoodManager.Shared/Services/DynamoDbShoppingListRepository.cs` (satisfies `IShoppingListRepository`, PK `HOUSEHOLD#{id}`/SK `ITEM#{itemId}`)
- [x] T024 [P] [US1] Implement `DynamoDbCategoryRepository` in `src/FoodManager.Shared/Services/DynamoDbCategoryRepository.cs` (satisfies `ICategoryRepository`, PK `HOUSEHOLD#{id}`/SK `CATEGORY#{categoryId}`)
- [x] T025 [P] [US1] Implement `DynamoDbHouseholdRepository` in `src/FoodManager.Shared/Services/DynamoDbHouseholdRepository.cs` (satisfies `IHouseholdRepository`)
- [x] T026 [P] [US1] Implement `DynamoDbMembershipRepository` in `src/FoodManager.Shared/Services/DynamoDbMembershipRepository.cs` (satisfies `IMembershipRepository`, GSI1 for by-user lookup)
- [x] T027 [US1] Add `Task<InviteRedemptionResult> RedeemAndCreateMembershipAsync(string code, string deviceId)` to `IInviteRepository` in `src/FoodManager.Api/Services/IInviteRepository.cs` (contracts/repository-contracts.md)
- [x] T028 [US1] Implement `DynamoDbInviteRepository` in `src/FoodManager.Shared/Services/DynamoDbInviteRepository.cs` (satisfies `IInviteRepository` incl. `RedeemAndCreateMembershipAsync` via single `TransactWriteItems`, GSI2 for by-code lookup) — depends on T027
- [x] T029 [US1] Update `HouseholdsController.RedeemInvite` in `src/FoodManager.Api/Controllers/HouseholdsController.cs` to call `RedeemAndCreateMembershipAsync` instead of separate `RedeemAsync`+`CreateAsync` calls — depends on T027, T028
- [x] T030 [P] [US1] Implement `DynamoDbUserAccountRepository` in `src/FoodManager.Shared/Services/DynamoDbUserAccountRepository.cs` (satisfies `IUserAccountRepository`, GSI3 for by-Google-subject lookup)
- [x] T031 [P] [US1] Implement `DynamoDbAlexaOAuthTokenRepository` in `src/FoodManager.Shared/Services/DynamoDbAlexaOAuthTokenRepository.cs` (satisfies `IAlexaOAuthTokenRepository`, hash-only persistence preserved)
- [x] T032 [P] [US1] Implement `DynamoDbAppSessionTokenRepository` in `src/FoodManager.Shared/Services/DynamoDbAppSessionTokenRepository.cs` (satisfies `IAppSessionTokenRepository`, GSI4 for by-user revocation)
- [x] T033 [P] [US1] Implement `DynamoDbAuthorizationCodeRepository` in `src/FoodManager.Shared/Services/DynamoDbAuthorizationCodeRepository.cs` (satisfies `IAuthorizationCodeRepository`, native TTL for expiry)
- [x] T034 [US1] Delete `ConnectAttempt` model, `IConnectAttemptRepository`/`SqliteConnectAttemptRepository`, and the nonce branch in `OAuthController`/`GET /alexa/linked` (`src/FoodManager.Shared/Models/ConnectAttempt.cs`, `src/FoodManager.Api/Services/IConnectAttemptRepository.cs`, `src/FoodManager.Api/Services/SqliteConnectAttemptRepository.cs`, `src/FoodManager.Api/Controllers/OAuthController.cs`) — design doc T5
- [x] T035 [US1] Create `src/FoodManager.Api/LambdaEntryPoint.cs` implementing `Amazon.Lambda.AspNetCoreServer.APIGatewayHttpApiV2ProxyFunction`, wrapping the existing `Program.cs` `WebApplication` unchanged — design doc T4
- [x] T036 [US1] Update `src/FoodManager.Api/Program.cs` DI registrations: swap `JsonShoppingListRepository`/`JsonCategoryRepository`/`Sqlite*Repository` registrations for the new `DynamoDb*` implementations (T023-T033), gated by configuration so local dev can still use the old stores if desired — depends on T023-T033
- [x] T037 [US1] Implement `src/FoodManager.AlexaLambda/Function.cs` — thin handler deserializing `Alexa.NET.SkillRequest`, calling `FoodManager.Shared` services directly (no ASP.NET Core host), returning `SkillResponse` — design doc T4
- [x] T038 [US1] Implement `tools/migrate-to-dynamodb/Program.cs` — one-shot script reading `households.db` (SQLite) + JSON shopping-list/category files, writing to DynamoDB per data-model.md, with `--dry-run` and row-count verification output — design doc T9
- [x] T039 [US1] `sam local invoke` smoke check for both `FoodManager.Api`'s `LambdaEntryPoint` and `FoodManager.AlexaLambda` against sample events (quickstart.md) — confirms T035/T037 actually work before any real deploy

**Checkpoint**: `dotnet test FoodManager.slnx` green (existing suite unmodified) AND all
T014-T022 contract tests green against both old and new implementations. This is the
MVP — the backend can run on AWS with zero functional regression, independently
verifiable without US2/US3/US4.

---

## Phase 4: User Story 3 — A broken deploy is caught automatically (Priority: P1)

**Goal**: Automated post-deploy verification + auto-rollback, replacing today's zero
verification.

**Independent Test**: Deliberately deploy a broken Lambda version; confirm the smoke
Lambda's next scheduled run detects it, an alarm fires, and (if mid-canary-rollout)
CodeDeploy reverts automatically without manual action.

**Depends on**: Phase 3 (needs a working migrated backend to check).

- [x] T040 [P] [US3] Implement `src/FoodManager.SmokeTest/Function.cs` — EventBridge-triggered handler hitting the API health endpoint + one representative household/category read against a dedicated synthetic test household (never real user data) — design doc T6
- [x] T041 [US3] Add `ask smapi simulate-skill` voice-flow check to `src/FoodManager.SmokeTest/Function.cs` (or a companion script invoked by it) using `ask-cli`, per quickstart.md — depends on T040
- [x] T042 [US3] `infra/monitoring.tf` — EventBridge scheduled rule (15 min) invoking the smoke Lambda; wire its failure metric into the alarm from T012
- [ ] T043 [US3] `infra/lambda.tf` — CodeDeploy application + deployment group for `lambda-foodmgr-api-prod-euw1` with a canary/linear traffic-shifting alias, gated on the T012/T042 alarm, auto-rollback on breach — design doc §9
- [ ] T044 [US3] Create a dedicated synthetic test household/account (via the migrated API itself, once T039 confirms it works) for T040 to exercise reads against, documented in `infra/README.md`

**Checkpoint**: A deliberately broken test deploy is caught and rolled back automatically, with an alert, and no user or maintainer had to notice first.

---

## Phase 5: User Story 2 — The maintainer stops paying for idle capacity (Priority: P2)

**Goal**: Verify the cost outcome, and complete the cutover that actually stops paying
for Azure.

**Independent Test**: Compare a week of AWS billing against a week of prior Azure billing.

**Depends on**: Phase 3 (needs the migrated backend live) and Phase 4 (needs
verification in place before Azure is removed, per design doc decision 1).

- [ ] T045 [US2] Update Google OAuth "Authorized redirect URIs" in Google Cloud Console to the new API Gateway endpoint — design doc T10 (manual console step, not code)
- [ ] T046 [US2] Update the Alexa skill's endpoint via `ask smapi update-skill-manifest` (or `ask deploy`) to the new `lambda-foodmgr-alexa-prod-euw1` ARN — design doc T11
- [ ] T047 [US2] `infra/secrets.tf` — migrate Google/Alexa OAuth client secrets to AWS Secrets Manager, wire into Lambda environment via IAM — design doc T12
- [x] T048 [US2] `.github/workflows/deploy-api.yml` (new) — GitHub Actions OIDC federation to the T010 deploy role, replacing long-lived credentials — design doc T8/FR-011
- [ ] T049 [US2] **[CONFIRM WITH MAINTAINER BEFORE RUNNING]** Execute `tools/migrate-to-dynamodb` (T038) against real production data, verify row counts and spot-check a real household — design doc T9
- [ ] T050 [US2] **[CONFIRM WITH MAINTAINER BEFORE RUNNING]** Full cutover deploy via T048's pipeline with T043's canary shift — design doc T8
- [ ] T051 [US2] **[CONFIRM WITH MAINTAINER BEFORE RUNNING]** Delete the Azure resource group (`rg-foodmanager-prod-uksouth`) once T050's cutover is verified healthy — design doc decision 1
- [ ] T052 [US2] Compare one week of AWS Cost Explorer billing against the prior Azure bill; record actual vs. projected savings (design doc §7) in `docs/designs/2026-09-05-aws-architecture-redesign.md` as a postscript

**Checkpoint**: Real infrastructure cost measured and confirmed lower; Azure fully decommissioned.

---

## Phase 6: User Story 4 — One cloud platform, one place to look (Priority: P3)

**Goal**: Confirm the naming convention and tooling consolidation actually generalizes.

**Independent Test**: No Azure resources remain (shared with US2); NAMING.md covers
every resource type actually used without modification.

**Depends on**: Phase 5 (Azure must actually be gone).

- [ ] T053 [US4] Retire `deploy/deploy-api.ps1`, `deploy/main.bicep`, `deploy/deploy-alexa-lambda.ps1`, `deploy/alexa-lambda/` — no longer needed once T051 completes
- [ ] T054 [US4] Verify `NAMING.md` (T002) covers every resource type actually created in `infra/*.tf` with no gaps — amend if any resource type was added during implementation that isn't in the table
- [x] T055 [P] [US4] Update `CLAUDE.md`'s "Commands"/"Architecture" sections to describe the AWS-hosted backend instead of Azure App Service

**Checkpoint**: One cloud, one credential set, one documented naming convention that a future project can copy without consulting this project's history.

---

## Phase 7: Polish & Cross-Cutting Concerns

- [x] T056 Constitution amendment — update `.specify/memory/constitution.md`'s "Technology Stack" section (Server/Server storage) to describe AWS Lambda/API Gateway/DynamoDB, MINOR version bump with rationale, per plan.md's Constitution Check
- [ ] T057 [P] Run `flutter test` + cut a new signed release with `--dart-define=API_BASE_URL=<new endpoint>`, timed no earlier than T050 — design doc T13
- [ ] T058 Full CLAUDE.md Definition-of-Done pass: run `integration_test/` suites on `FoodManager_API35` for the Alexa/sync/connect flow against the migrated backend (per CLAUDE.md item 2 — this migration touches the Alexa path)
- [ ] T059 Run `quickstart.md` end-to-end as a final validation pass
- [ ] T060 [P] Add `ICorrectionService`/`SqliteCorrectionService`/`CategoryCorrection` dead-code deletion to a follow-up PR per TODOS.md (do NOT do it in this PR — keep scoped)

---

## Dependencies & Execution Order

### Phase Dependencies
- **Setup (Phase 1)**: No dependencies.
- **Foundational (Phase 2)**: Depends on Setup. Blocks all user stories.
- **US1 (Phase 3, P1)**: Depends on Foundational. No dependency on other stories — this is the MVP.
- **US3 (Phase 4, P1)**: Depends on US1 (needs a working backend to smoke-test).
- **US2 (Phase 5, P2)**: Depends on US1 (backend must exist) AND US3 (verification must exist before Azure is removed, per design doc decision 1).
- **US4 (Phase 6, P3)**: Depends on US2 (Azure must actually be gone).
- **Polish (Phase 7)**: Depends on all four stories.

### Within US1
Tests (T014-T022) before implementations (T023-T039) — write each contract test and
confirm it fails against a not-yet-implemented `DynamoDb*Repository` before implementing it.

### Parallel Opportunities
- T002-T005, T007-T008 (Phase 1) run in parallel — different files/projects.
- T012-T013 (Phase 2) run in parallel.
- T014-T022 (all US1 contract tests) run in parallel — different files, no shared dependency.
- T023-T026, T030-T033 (US1 repo implementations not touching Invite) run in parallel; T027-T029 (Invite/atomicity) are sequential (each depends on the previous).
- T045-T046 (US2 manual console/CLI steps) run in parallel with each other, not with T049-T051 (data must be migrated first).

### Maintainer-confirmation gate (per Executing-Actions-With-Care)
T049, T050, T051 are marked **[CONFIRM WITH MAINTAINER BEFORE RUNNING]** — these are
the irreversible, production-affecting steps (real data migration, live cutover, Azure
deletion) that were explicitly called out for a stop-and-confirm gate before this
implementation began. Every other task in this file can proceed without a stop.

---

## Implementation Strategy

### MVP First (User Story 1 Only)
1. Setup (Phase 1) → Foundational (Phase 2) → US1 (Phase 3).
2. **STOP and VALIDATE**: `dotnet test FoodManager.slnx` + all contract tests green, `sam local invoke` works for both Lambda entrypoints.
3. This alone proves the backend can run on AWS with no functional regression — the core, non-negotiable requirement.

### Incremental Delivery
1. Setup + Foundational → foundation ready.
2. US1 → backend works on AWS, verified locally/in CI, nothing live yet.
3. US3 → automated verification exists, still nothing live.
4. US2 → the actual cutover (confirmation-gated), Azure decommissioned, cost verified.
5. US4 → cleanup and generalization once the dust settles.
