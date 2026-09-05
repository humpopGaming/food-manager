# Implementation Plan: AWS infrastructure migration

**Branch**: `013-aws-infra-migration` | **Date**: 2026-09-05 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/013-aws-infra-migration/spec.md`

## Summary

Migrate `FoodManager.Api`'s server side from Azure App Service (SQLite + JSON files)
to AWS (Lambda + API Gateway + DynamoDB), with zero observable behavior change to end
users, while adding the automated post-deploy verification the project has never had.
Technical approach, key schema, and full task breakdown are already settled in
`docs/designs/2026-09-05-aws-architecture-redesign.md` (eng-reviewed, cross-model
challenged) — this plan translates that into spec-kit's structure rather than
re-deriving it.

## Technical Context

**Language/Version**: C# / .NET 10 (unchanged) for `FoodManager.Api`/`FoodManager.Shared`; HCL (Terraform) for infra; Node.js 20.x (unchanged) for the existing Alexa proxy Lambda being replaced.

**Primary Dependencies**: `Amazon.Lambda.AspNetCoreServer` (new — hosts the existing ASP.NET Core app on Lambda), `AWSSDK.DynamoDBv2` (new), `Alexa.NET` (existing, reused in the thin Alexa Lambda), Terraform `aws` provider (new), Terraform `azurerm` provider (existing usage retired once Azure is decommissioned).

**Storage**: DynamoDB (single table, on-demand) replacing JSON files + SQLite (`households.db`). Key schema: design doc §10.

**Testing**: xUnit (unchanged) for `FoodManager.Api.Tests`; new interface-level contract test base classes run against both {existing Sqlite/JSON impl, new DynamoDB impl}; DynamoDB Local (Docker) as the CI backend for the DynamoDB side — no live AWS account touched in CI.

**Target Platform**: AWS Lambda (Linux, .NET 10 managed runtime) behind API Gateway HTTP API, plus a second, separate thin Lambda for direct Alexa skill invocation (Lambda ARN endpoint, no HTTP hop).

**Project Type**: Web service (backend/infra migration) — no frontend/mobile code changes; `src/FoodManager.Flutter` gets a build-time config change only (API_BASE_URL), not a code change.

**Performance Goals**: No hard new performance target — must not regress observable latency for a real Alexa/app request beyond what's already accepted in the design doc (cold start on the ASP.NET-Core-hosted Lambda is an accepted, measured bet; the Alexa-facing Lambda is deliberately thin to protect Alexa's 8s response timeout).

**Constraints**: No functionality regression (spec FR-001); atomic invite redemption (FR-004); automated post-deploy verification with auto-rollback (FR-005/FR-006); least-privilege AWS credentials, no long-lived CI secrets (FR-011/FR-012); zero data loss during migration (FR-003).

**Scale/Scope**: Single-household-app traffic volume (a handful of requests per session, one maintainer as sole current user) — this shapes several already-settled decisions (DynamoDB on-demand over provisioned, no VPC, scheduled-Lambda smoke test over CloudWatch Synthetics).

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Principle | Assessment |
|---|---|
| I. Flutter, Android-First | **Pass.** No client code changes; `FoodManager.Api` remains a coordinator, not a second client. Confirmed by spec Assumptions (Flutter gets only a build-flag change). |
| II. Repository/Service Separation | **Pass, and reinforced.** This migration is only possible cleanly *because* storage is already isolated behind interfaces (`IShoppingListRepository`, `IHouseholdRepository`, etc.) — new DynamoDB implementations slot into the existing seam; no controller or domain-logic changes. |
| III. Test-First (NON-NEGOTIABLE) | **Pass, with an explicit mechanism.** Interface-level contract test base classes (Phase 1 design) are written before each DynamoDB repository implementation, run red against the not-yet-implemented class, then green — same TDD discipline as the rest of the project, applied to the storage-swap seam specifically. |
| IV. Local-First by Default, Opt-In Server Sync | **Pass, unaffected.** This migration only changes *where* already-server-authoritative data (shared/synced lists, Alexa linking) is stored — it does not change which data is local-only vs. server-authoritative. No local-first boundary moves. |
| V. Simplicity and YAGNI | **Conditional pass — see Complexity Tracking.** The naming-convention (§5) and Terraform-as-house-standard decisions extend beyond this app's immediate need (future-project reuse). Already explicitly raised and accepted by the maintainer during `/plan-eng-review` (scope-reduction offered, full scope chosen deliberately) — logged here as a justified, not overlooked, YAGNI tension. |

**Constitution amendment required as part of this feature**: the constitution's own
"Technology Stack" section documents Azure/SQLite/JSON as the server stack. Completing
this migration makes that section factually wrong. A constitution amendment (MINOR
version bump — the stack changed, no principle changed) updating that section is
included as a task (see tasks.md) and must land in the same PR that completes cutover,
per Governance: "Amendments require a written rationale and must be reflected in the
version and amendment date."

## Project Structure

### Documentation (this feature)

```text
specs/013-aws-infra-migration/
├── plan.md              # This file
├── research.md          # Phase 0 output
├── data-model.md         # Phase 1 output (DynamoDB entity model — restates design doc §10 in spec-kit form)
├── quickstart.md         # Phase 1 output (local dev loop: DynamoDB Local, sam local invoke, ask-cli simulate-skill)
├── contracts/            # Phase 1 output (repository interface contracts + Lambda event contracts)
└── tasks.md              # Phase 2 output (/speckit.tasks — NOT created by /speckit.plan)
```

### Source Code (repository root)

```text
src/
├── FoodManager.Api/
│   ├── Controllers/                 # UNCHANGED — Alexa, Google, OAuth, UserAccounts, LinkStatus, Households, HouseholdItems, Events
│   ├── Hubs/ShoppingHub.cs          # UNCHANGED, still unused (deferred — TODOS.md)
│   ├── LambdaEntryPoint.cs          # NEW — Amazon.Lambda.AspNetCoreServer entrypoint wrapping the existing WebApplication
│   └── Program.cs                  # MODIFIED — DI registrations swapped from Json/Sqlite repos to DynamoDB repos
├── FoodManager.AlexaLambda/         # NEW project — thin direct Alexa.NET handler, no ASP.NET Core host, calls FoodManager.Shared services directly
├── FoodManager.SmokeTest/           # NEW project — EventBridge-scheduled Lambda, calls the API health endpoint + ask-cli SMAPI simulate-skill
└── FoodManager.Shared/
    └── Services/
        ├── DynamoDb*Repository.cs   # NEW — one per interface in data-model.md, replacing Json*Repository/Sqlite*Repository
        └── (existing Json*/Sqlite* implementations remain during the migration window, removed only after contract tests + T9 data migration are verified — see tasks.md)

infra/                               # NEW — Terraform (Lambda, API Gateway, DynamoDB, IAM, CloudWatch, SNS, EventBridge, Secrets Manager)
├── main.tf
├── lambda.tf
├── dynamodb.tf
├── iam.tf
├── monitoring.tf
└── README.md                        # naming-convention application notes, pointing at NAMING.md

tools/
└── migrate-to-dynamodb/             # NEW — one-shot production data migration script (T9)

tests/
└── FoodManager.Api.Tests/
    ├── *ContractTests.cs            # NEW — one abstract base class per repository interface, parameterized {Sqlite/Json impl, DynamoDB impl}
    └── (existing tests unchanged — they ARE the regression suite for FR-001)

NAMING.md                            # NEW — cross-cloud, cross-project naming convention (design doc §5)
deploy/
├── deploy-api.ps1                   # RETIRED once cutover completes (Azure-specific)
├── main.bicep                       # RETIRED once cutover completes
└── (existing alexa-lambda/ retired — replaced by FoodManager.AlexaLambda + Terraform)
```

**Structure Decision**: Single-repo, multi-project .NET solution (unchanged shape) plus
a new `infra/` Terraform root and a new `tools/migrate-to-dynamodb/` script directory.
Two new Lambda-hosting projects (`FoodManager.AlexaLambda`, `FoodManager.SmokeTest`)
sit alongside the existing `FoodManager.Api`/`FoodManager.Shared`, all referencing
`FoodManager.Shared` for domain logic — no new solution-level architecture, just new
entrypoints onto the existing domain layer.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|---------------------------------------|
| Naming convention covers AWS resource types this app doesn't use yet (S3, SNS/SQS beyond the alert topic, Secrets Manager beyond two secrets) | Maintainer explicitly wants one convention reusable across all future AWS/Azure projects, decided during `/plan-eng-review` scope-reduction offer (chose full scope over reduced) | A per-app-only naming table would need re-deriving for the next project — the explicit ask was cross-project reuse, so deferring it here would just recreate the same YAGNI discussion later with less context available |
| Terraform adopted as house IaC standard rather than the minimal AWS CDK/SAM for just this app | Same maintainer decision — mature `azurerm` + `aws` providers in one tool, for any future project spanning both clouds | AWS CDK/SAM would be marginally more idiomatic for this AWS-only build, but re-opens the tool question the next time a multi-cloud project exists; already explicitly weighed and decided |
