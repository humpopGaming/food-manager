# FoodManager.Api — AWS-native architecture redesign

Status: DRAFT — under eng review
Author: Claude Code (drafted with Tony Simpson)
Supersedes: none (first infra design doc; extends ADR 0001, spec 007, spec 012)

## 1. Problem statement

`FoodManager.Api` today runs as a single ASP.NET Core monolith on Azure App Service
(Linux, B1 "Always On" tier), backed by JSON files + a SQLite file (`households.db`) on
the App Service's persistent disk, with Application Insights for telemetry. A separate,
already-deployed AWS Lambda (`food-manager-alexa-proxy`, Node.js, `deploy/alexa-lambda/`)
sits in front of it purely to receive Alexa skill requests and forward them over HTTP to
the Azure app — a workaround for account-linking/request-validation friction hitting
Azure directly from the Alexa service.

Three concrete problems:

1. **Cost/complexity of the always-on tier.** B1 App Service (~£13/mo) exists solely to
   avoid cold starts on a household app with very low, bursty traffic (a few requests
   per user session). That's the wrong trade for this traffic shape.
2. **Two clouds, one app.** The Lambda proxy means every Alexa request makes an extra
   network hop (Alexa → Lambda → Azure) and the project now has two cloud accounts,
   two deploy scripts, two credential sets, and no shared naming convention between them.
3. **Zero post-deploy verification.** Nothing runs after a deploy completes. A broken
   deploy is discovered when a human notices the app doesn't work — for the Alexa path,
   CLAUDE.md's Definition of Done already flags this as a standing gap requiring a human
   with a real device.

## 2. Goals / non-goals

**Goals**
- Preserve every current capability (see §6, migration checklist) — no functionality regression.
- Move the server side fully onto AWS, collapsing the two-cloud footprint to one.
- Reduce steady-state infra cost (see §7).
- Establish one naming convention that covers AWS *and* Azure resources, for this
  project and future ones, including resource types this app doesn't use yet.
- Give an autonomous agent (this one, or a future one) the tooling to deploy *and verify*
  a deploy without a human in the loop.

**Non-goals (explicitly deferred)**
- Migrating `ShoppingHub` (SignalR) — it isn't wired to real client usage yet
  (CLAUDE.md: "not used by the local-only shopping list flow"). Building its AWS
  real-time equivalent now would be speculative; §8 records it as an open decision for
  when cross-device sync actually ships.
- Any change to the Flutter client, on-device categorisation, or local-first storage.
- Any change to Play Store release tooling — CLAUDE.md's existing Definition of Done
  already covers that surface.

## 3. Current architecture (as-is)

```
                         ┌─────────────────────────┐
 Alexa service ────────▶ │ Lambda (Node, AWS)      │
                         │ food-manager-alexa-proxy│
                         └───────────┬─────────────┘
                                     │ HTTPS
                                     ▼
Flutter app ───HTTPS───▶ ┌─────────────────────────────────┐
Google OAuth callback──▶ │ App Service (Linux, B1)          │
                         │ FoodManager.Api (ASP.NET Core)   │
                         │  Controllers: Alexa, Google,     │
                         │  OAuth, UserAccounts, LinkStatus, │
                         │  Households, HouseholdItems,      │
                         │  Events                            │
                         │  Hub: ShoppingHub (SignalR, unused)│
                         └───────┬───────────────┬───────────┘
                                 │               │
                          JSON files        households.db (SQLite)
                       (shopping-list,     (Household, Membership,
                        categories)         Invite, UserAccount,
                                             AlexaOAuthToken,
                                             AuthorizationCode,
                                             ConnectAttempt*,
                                             AppSessionToken)
                                 │
                                 ▼
                     Application Insights (appi-foodmanager-prod-uksouth)

* ConnectAttempt / nonce-PKCE path already dead code per CLAUDE.md — candidate for deletion, not migration.
```

Cost today: App Service B1 ≈ £13/mo + App Insights ingestion (small, usage-based) +
Lambda proxy (effectively $0 at this volume). Call it ~£15-18/mo, plus the maintenance
cost of two clouds.

## 4. Proposed architecture (to-be)

**Core move: keep the ASP.NET Core code, change how it's hosted and where it stores data.**
`Amazon.Lambda.AspNetCoreServer` hosts the *existing* `WebApplication` inside a Lambda
function unchanged — controllers, DTOs, validation, OAuth logic all carry over as-is.
The only code that changes is the storage layer, and that's already isolated behind
interfaces (`IShoppingListRepository`, `IHouseholdRepository`, etc.) — exactly the seam
this swap needs. **[Layer 1]** this is the standard AWS-documented pattern for lifting
an ASP.NET Core app onto Lambda, not a custom rewrite.

```
                    ┌───────────────────────────────────────────┐
 Alexa service ───▶ │ lambda-foodmgr-alexa-prod-euw1             │
 (direct Lambda     │ (Alexa.NET request handling — same Shared │
  ARN skill         │  services library, in-process, no HTTP    │
  endpoint,         │  hop at all)                                │
  no proxy hop)     └───────────────┬─────────────────────────────┘
                                     │
Flutter app ──┐                     │
Google OAuth ─┼─▶ apigw-foodmgr-prod-euw1 (HTTP API)
callback      │        │
              │        ▼
              │  lambda-foodmgr-api-prod-euw1
              │  (FoodManager.Api via Amazon.Lambda.AspNetCoreServer —
              │   same controllers as today, unchanged)
              └────────┬────────────────────────┘
                       │
                       ▼
         ddb-foodmgr-core-prod-euw1 (DynamoDB, on-demand)
         (ShoppingItem, Category, CategoryCorrection, Household,
          Membership, Invite, UserAccount, AlexaOAuthToken,
          AuthorizationCode, AppSessionToken)
                       │
                       ▼
         CloudWatch Logs + Metrics + Alarms ──▶ sns-foodmgr-alerts-prod ──▶ email
```

Key decisions baked into this diagram (each also raised as a review question, §8):
- **No VPC.** DynamoDB and CloudWatch are reached over AWS's public/PrivateLink
  endpoints with IAM auth — putting Lambda in a VPC here would only add a NAT
  gateway (~$32/mo) and cold-start latency for zero security benefit, since nothing
  in this design needs a private subnet. **[Layer 1]** — common footgun avoided.
- **DynamoDB over RDS/Aurora Serverless.** True scale-to-zero billing; Aurora
  Serverless v2 has a non-zero minimum ACU floor that costs more than this app's
  entire current bill. Single-table design given the model count and access patterns.
- **The Alexa Lambda talks to Shared services directly, not through API Gateway.**
  This removes the proxy hop entirely — the thing the user's Azure connectivity
  problems were originally routed around — rather than keeping a workaround.
- **CloudWatch replaces Application Insights.** Fully decommissioning Azure means
  telemetry moves too; historical App Insights data won't carry over unless exported
  first (flagged in §8).

## 5. Naming convention (AWS + Azure, this project and future ones)

Pattern: `{type}-{project}-{purpose?}-{env}-{region}`

- `type` — a fixed resource-type abbreviation (table below). AWS side extends the
  same style Azure CAF already uses in this repo's `main.bicep` (`rg-`, `asp-`, `app-`,
  `appi-`) rather than inventing a second style.
- `project` — canonical short slug, defined once per project. This project's slug is
  `foodmgr` (not `foodmanager` — keeps compound AWS/Azure names under length limits
  for constrained resource types).
- `purpose` — optional free segment when a project has more than one resource of the
  same type (`alexa`, `core`, `alerts`).
- `env` — `prod` | `stage` | `dev`.
- `region` — short code (`euw1`, `use1`, `uks1`), included only when the resource
  isn't already implicitly region-scoped (e.g. Azure resource groups already are).

| Resource type | AWS prefix | Azure prefix (existing CAF, unchanged) |
|---|---|---|
| Compute (App Service / Lambda) | `lambda-` | `app-` |
| Compute plan/tier | — | `asp-` |
| Resource group | — | `rg-` |
| API gateway | `apigw-` | `apim-` |
| Database (table/DB) | `ddb-` (DynamoDB) / `rds-` | `sql-` / `cosmos-` |
| Object storage | `s3-` | `st` (storage accounts: no hyphens, ≤24 chars) |
| Telemetry/monitoring | `appi-` (Azure) | `cw-` (CloudWatch: `cw-alarm-`, `cw-canary-`) |
| Pub/sub | `sns-` / `sqs-` | `evgt-` (Event Grid) |
| IAM identity | `role-` | `mi-` (managed identity) |
| Secrets | `secret-` (Secrets Manager) | `kv-` (Key Vault) |

Globally-unique resources (S3 buckets, anything with a public DNS name) append an
account-scoped suffix for guaranteed uniqueness without a naming collision — this
already has precedent in this repo's own `main.bicep` (`uniqueString(resourceGroup().id)`
appended to the Web App name); the AWS side does the same with a short account-id hash.

This table is deliberately generic — it covers Lambda/DynamoDB/S3/SNS/SQS/IAM/Secrets
Manager and their Azure equivalents whether or not FoodManager uses them, so the next
project reuses the same table instead of re-deriving it. **Open question (§8):** where
this table lives so it's reusable cross-repo (a `NAMING.md` copied per-project vs. a
single cross-project standards location) — this is a call only Tony can make about his
own tooling setup, not one to assume.

## 6. Migration checklist — nothing lost

| Capability today | AWS equivalent | Notes |
|---|---|---|
| Shopping list / category CRUD | DynamoDB-backed repo behind existing `IShoppingListRepository`/`ICategoryRepository` | Controllers unchanged |
| Category corrections (SQLite) | DynamoDB table | New repo impl of `ICorrectionService` |
| Household / Membership / Invite sharing | DynamoDB | New repo impls of existing interfaces |
| Alexa account linking (OAuth, UserAccount, AuthorizationCode, AlexaOAuthToken) | DynamoDB | `OAuthController` logic unchanged |
| Alexa connect experience (AppSessionToken, spec 012) | DynamoDB | `LinkStatusController` unchanged |
| `ConnectAttempt` nonce/PKCE path | **Deleted**, not migrated | Already documented as dead code in CLAUDE.md — confirm with Tony before deleting (§8) |
| Google Sign-In verification | Unchanged (`GoogleIdentityService`, outbound HTTPS call) | No VPC needed |
| Application Insights telemetry / `POST /events` | CloudWatch Logs + embedded metrics | Historical App Insights data not carried over unless exported first (§8) |
| `ShoppingHub` (SignalR) | Deferred — not in active use | See §2 non-goals, §8 open decision |

## 7. Cost comparison (illustrative, household-app traffic volume)

| | Today (Azure + Lambda proxy) | Proposed (AWS) |
|---|---|---|
| Compute | App Service B1: ~£13/mo | Lambda: ~$0 (well within 1M free requests/mo) |
| API layer | included | API Gateway HTTP API: ~$0.10/mo at this volume |
| Data | SQLite + JSON files (disk included in App Service) | DynamoDB on-demand: <$1/mo at this volume |
| Telemetry | App Insights: ~$2-5/mo | CloudWatch Logs/Metrics: ~$1/mo |
| Monitoring (new capability, §9) | none | scheduled Lambda smoke test: ~$0 (see §9 — Synthetics canaries would run ~$10/mo at a 5-min cadence, recommend against) |
| **Total** | **~£18-21/mo (~$23-27)** | **~$1-3/mo** |

## 8. Decisions (resolved in eng review)

1. **Azure decommission: immediate, no phased fallback.** Delete the Azure resource
   group on cutover — accepted risk given §9's post-deploy verification exists from
   day one of the AWS build (not bolted on after).
2. **App Insights history: not exported.** Historical telemetry is accepted as gone;
   CloudWatch starts fresh at cutover.
3. **`ConnectAttempt`/nonce-PKCE: deleted in this migration**, not a follow-up PR —
   already touching every repository interface, so removing the dead one here is
   strictly less work than migrating then deleting it.
4. **IaC tool: Terraform**, for this build and as the house standard for future
   multi-cloud projects (mature `azurerm` + `aws` providers — one tool, not two, the
   next time a project spans both clouds).
5. **Naming-convention table lives in this repo's `NAMING.md`**, copied into future
   repos as a starting template rather than centralized in a separate standards repo
   (no new infrastructure for a solo-maintained portfolio).
6. **Post-deploy monitoring: EventBridge-scheduled Lambda**, not CloudWatch Synthetics
   — near-$0 vs. ~$10/mo at a useful cadence, for a health-check that doesn't need a
   managed UI.
7. **Cold-start risk (ASP.NET-Core-hosted Lambda): accepted as a measured bet, not a
   certainty.** The Alexa-facing path — the one with a hard 8s timeout — is
   deliberately a separate, thin Lambda that skips the ASP.NET Core host entirely, so
   it carries much lower cold-start risk than the web/OAuth path, which has no
   comparable hard deadline. A CloudWatch metric on Lambda `Duration`/`Init Duration`
   makes this observable rather than assumed; see TODOS.md for the revisit trigger
   (provisioned concurrency) if the bet is wrong.
8. **SignalR/real-time sync AWS equivalent — deferred**, tracked in TODOS.md, decided
   only when sync work actually starts (nothing calls `ShoppingHub` today).

## 9. Post-deploy testing & autonomous-agent tooling

**Post-deploy verification (the capability that doesn't exist today):**
- An EventBridge-scheduled Lambda (`lambda-foodmgr-smoke-prod-euw1`) runs every
  15 minutes: hits the API health endpoint, exercises one representative
  household/category read, and — for the Alexa path — calls the Alexa Skill
  Management API's NLU/voice simulation endpoint (`ask-cli` / SMAPI
  `simulate-skill`) to validate a real intent end-to-end without a physical device.
  This is the mechanism that closes CLAUDE.md's standing Definition-of-Done gap
  ("integration_test/ suites require a human on the FoodManager_API35 emulator or a
  real device") for the *server-side* half of the Alexa flow — it doesn't replace the
  Flutter-side emulator/device suites, which remain a client-side concern.
- CloudWatch Alarms on: smoke-test failures, Lambda error rate, Lambda
  `Duration`/`Init Duration` (cold-start visibility, decision 7 above) — alarms fan
  out through `sns-foodmgr-alerts-prod` to email.
- Deploys use a Lambda alias + weighted traffic shift (AWS CodeDeploy's built-in
  canary/linear deployment for Lambda, **[Layer 1]** not custom scripting): the new
  version takes a small traffic percentage, the smoke Lambda + error-rate alarms gate
  the shift to 100%, and CodeDeploy auto-rolls back the alias on an alarm breach.

**Tooling an autonomous agent needs to do all of this without a human:**
- AWS CLI v2, authenticated via a dedicated least-privilege deploy role (Lambda,
  DynamoDB, API Gateway, `iam:PassRole` only, CloudWatch, SNS) — never
  `AdministratorAccess`.
- GitHub Actions → AWS via OIDC federation (`aws-actions/configure-aws-credentials`
  with a role, not long-lived access-key secrets) — a security improvement over the
  current pattern, not just parity.
- Terraform CLI + an S3 + DynamoDB remote-state backend (idempotent, plan-before-apply
  — mirrors the "safe to re-run" property `deploy-api.ps1`/`main.bicep` already
  document for the Azure side).
- `Amazon.Lambda.Tools` (`dotnet lambda` global tool) for packaging the .NET Lambdas.
- `ask-cli` + Alexa SMAPI credentials for the voice-simulation post-deploy check above.
- AWS SAM CLI for local Lambda invoke (`sam local invoke`) so an agent can test a
  handler before deploying, not only after.
- Read-only CloudWatch Logs Insights access so an agent can pull post-deploy logs
  itself rather than asking a human to check the console.

## 10. Data model — DynamoDB key schema (deliverable, per architecture issue 2)

Single table `ddb-foodmgr-core-prod-euw1`. Access patterns enumerated from the current
repository interfaces, each mapped to a key design before implementation starts:

| Entity | PK | SK | Access pattern | GSI needed? |
|---|---|---|---|---|
| Household | `HOUSEHOLD#{id}` | `META` | Get by id | — |
| Membership | `HOUSEHOLD#{id}` | `MEMBER#{userAccountId}` | List members of a household | GSI1: `PK=USER#{userAccountId}` → list a user's households |
| Invite | `HOUSEHOLD#{id}` | `INVITE#{code}` | Find invite by code | GSI2: `PK=INVITECODE#{code}` → direct lookup (invite codes are looked up without knowing the household) |
| ShoppingItem | `HOUSEHOLD#{id}` | `ITEM#{itemId}` | List items for a household | — |
| Category | `HOUSEHOLD#{id}` | `CATEGORY#{categoryId}` | List categories for a household | — |
| CategoryCorrection | `HOUSEHOLD#{id}` | `CORRECTION#{itemText}` | Find corrections by household + item text | — |
| UserAccount | `USER#{userAccountId}` | `META` | Get by id | GSI3: `PK=GOOGLESUB#{googleSub}` → lookup by Google identity |
| AuthorizationCode | `AUTHCODE#{code}` | `META` | Find + consume by code | TTL attribute for expiry (native DynamoDB TTL, no cleanup job needed — **[Layer 1]**) |
| AlexaOAuthToken | `USER#{userAccountId}` | `ALEXATOKEN` | Get by user | — |
| AppSessionToken | `SESSIONTOKEN#{hashedToken}` | `META` | Get/revoke by hashed bearer token | GSI4: `PK=USER#{userAccountId}` → revoke-by-user-on-sign-out, matches existing "issuing a new token for a (user, device) pair revokes the old one" behavior |

`ConnectAttempt` is intentionally absent (decision 3, §8).

**Atomicity (outside-voice finding, resolved):** accepting a household invite must
atomically (a) mark the invite consumed and (b) create the membership row — SQLite
gets this for free via a real transaction; DynamoDB does not. Invite-accept uses
`TransactWriteItems` (`ConditionExpression: attribute_exists` on the invite +
`attribute_not_exists` on the new membership item, both in one transaction) so a crash
between the two steps rolls back entirely rather than leaving a consumed invite with no
membership. This must be asserted directly in the repo contract tests (test issue 1) —
a concurrency/crash-mid-transaction test case, not just the single-item race already
listed in §13.

**Key normalization (outside-voice finding, resolved):** `CategoryCorrection`'s sort
key is the raw item text today (SQLite). Before choosing the DynamoDB sort key,
confirm what normalization the existing correction-matching logic already applies
(case folding, whitespace trimming, unicode normalization) by reading
`ICorrectionService`/`SqliteCorrectionService` — the DynamoDB key must apply the same
normalization the current lookup relies on, or corrections silently stop matching
post-migration. This is a required check during T2 (repository implementation), not a
new open decision — the existing code is the source of truth for what normalization
already happens.

## 11. NOT in scope

- **Real-time cross-device sync (`ShoppingHub`/SignalR) AWS equivalent** — not called
  by anything today; TODOS.md tracks the decision for when sync actually ships.
- **Flutter client changes** — this redesign is server-side only; nothing about
  on-device categorisation, local-first storage, or the app's UI changes.
- **Play Store release automation** — already covered by CLAUDE.md's existing
  Definition of Done and `.github/workflows/release-flutter.yml`; untouched here.
- **Deleting `tests/FoodManager.Mobile.Tests`** — noticed during review, tracked in
  TODOS.md, deliberately kept out of this migration's diff.
- **Provisioned concurrency** — not enabled up front; tracked in TODOS.md as a
  contingent follow-up if cold-start metrics show it's actually needed.

## 12. What already exists (reused, not rebuilt)

- **Repository/service interface separation** — `IShoppingListRepository`,
  `IHouseholdRepository`, `IUserAccountRepository`, etc. already isolate storage from
  controllers (constitution principle). This migration only needs new implementations
  of existing interfaces, not new abstractions — the seam this whole redesign leans on
  already exists.
- **`Amazon.Lambda.AspNetCoreServer` hosting** — keeps every controller, DTO, and
  OAuth/validation code path unchanged; this is a hosting swap, not a rewrite.
- **The AWS Lambda proxy pattern already in the repo** (`deploy/alexa-lambda/`,
  `deploy-alexa-lambda.ps1`) — the new Alexa Lambda extends this existing pattern
  (IAM role creation, zip packaging, `aws lambda update-function-code`) rather than
  inventing new AWS tooling conventions from scratch.
- **Azure CAF naming precedent** (`rg-`, `asp-`, `app-`, `appi-` in `main.bicep`) — the
  new AWS naming convention (§5) is structurally parallel to this, not invented fresh.
- **`uniqueString(resourceGroup().id)` global-uniqueness pattern** in `main.bicep` —
  reused on the AWS side for S3/globally-unique resource naming.

## 13. Failure modes

| Codepath | Realistic production failure | Test covers it? | Error handling? | User sees |
|---|---|---|---|---|
| API Gateway → Lambda cold start | First request after idle takes 1-3s+ | CloudWatch metric (decision 7), no functional test | N/A — latency, not an error | Slower app-open, no error shown |
| Alexa Lambda direct invoke | Cold start approaches Alexa's 8s timeout under load | Smoke-test Lambda (§9) catches sustained failures, not a single slow one | None currently planned | Alexa: "there was a problem with the requested skill's response" — **flag: no test for this specific timeout-adjacent case; low probability given thin-handler design (decision 7) but currently a silent gap** |
| DynamoDB conditional write race (e.g. two devices claim the same invite code) | Concurrent invite redemption | Repo contract tests (test issue 1) — must include a concurrency case | DynamoDB conditional expressions (`attribute_not_exists`) | Second claimant gets a clear "invite already used" error, not a silent overwrite — **must be asserted in the contract test, not assumed** |
| CodeDeploy canary rollback | New Lambda version breaks the smoke test mid-shift | The smoke Lambda itself, by design | CodeDeploy auto-rollback on alarm breach | Brief partial-traffic errors during the shift window, auto-recovered — no silent failure |
| AuthorizationCode TTL cleanup | DynamoDB TTL deletion isn't instantaneous (up to 48h documented lag) | None planned | Code already single-use via conditional delete-on-consume, so TTL lag doesn't allow reuse | No user-visible impact — **note as accepted, not a gap: consumption check, not expiry, is the actual security boundary** |

Two items above are flagged as gaps with no test and no error handling
(Alexa-cold-start-timeout-adjacent case), but neither is silent-and-untested: the
smoke-test Lambda would catch *sustained* failures within 15 minutes, so the
uncovered case is narrowly "one single slow cold request," not systemic outage.

## 14. Worktree parallelization strategy

| Step | Modules touched | Depends on |
|---|---|---|
| Terraform scaffold (Lambda, API Gateway, DynamoDB, IAM, CloudWatch, SNS) | new `infra/` (Terraform) | — |
| DynamoDB repository implementations + contract tests | `src/FoodManager.Shared/Services/`, `tests/FoodManager.Api.Tests/` | Key schema (§10, already decided) |
| Lambda hosting entrypoints (API Gateway adapter, Alexa direct adapter) | `src/FoodManager.Api/` | DynamoDB repos (needs a working backend to boot against in integration tests) |
| Post-deploy smoke Lambda + `ask-cli` voice simulation | new `tools/smoke/` or similar | Lambda entrypoints deployed |
| `NAMING.md` + Terraform module conventions | repo root | — (documentation, no code dependency) |

**Lane A (independent):** Terraform scaffold + `NAMING.md` — no code dependency on
anything else, can start immediately.
**Lane B (sequential):** DynamoDB repos + contract tests → Lambda hosting entrypoints →
smoke Lambda — each step needs the previous one working.
**Execution order:** Launch Lane A and the start of Lane B (DynamoDB repos) in
parallel worktrees. Lane B's later steps wait on its own earlier steps, not on Lane A,
though the Lambda entrypoints do need Lane A's Terraform-provisioned API Gateway/Lambda
resources to exist before a real deploy (not before code is written).
**Conflict flag:** none — Lane A and Lane B don't share a module directory.

**Lane C (cutover runbook, strictly sequential, depends on A+B complete):** T9 (data
migration) → T10 (Google redirect URI) + T11 (Alexa endpoint) + T12 (secrets) in any
order → T8 (CI/CD cutover + Azure deletion) → T13 (Flutter release). This lane is a
runbook, not parallelizable — T8's Azure deletion must not run before T9 confirms data
is safely in DynamoDB.

## 15. Implementation Tasks

- [ ] **T1 (P1, human: ~1-2 days / CC: ~3-4h)** — infra — Scaffold Terraform for
      Lambda/API Gateway/DynamoDB/IAM/CloudWatch/SNS per §4 and §10's key schema
  - Surfaced by: Architecture review issue 2 (DynamoDB key design), decision 4 (Terraform)
  - Files: new `infra/` directory
  - Verify: `terraform plan` shows expected resources, no errors
  - _Estimate corrected from an earlier draft's non-credible 30min CC figure — a
    first Terraform module covering 5 AWS services plus IAM least-privilege policy
    is genuinely multi-hour work, not a coffee-break task._
- [ ] **T2 (P1, human: ~1-2 days / CC: ~3-4h)** — data — Write DynamoDB-backed
      repository implementations for every interface in §10's table, including the
      `TransactWriteItems` invite-accept path and the `CategoryCorrection` key
      normalization check (§10)
  - Surfaced by: §6 migration checklist, §10 key schema, outside-voice atomicity + normalization findings
  - Files: `src/FoodManager.Shared/Services/DynamoDb*Repository.cs`
  - Verify: contract tests (T3) pass against the new implementations
- [ ] **T3 (P1, human: ~1 day / CC: ~2-3h)** — tests — Interface-level contract test
      suites, parameterized over {Sqlite/JSON impl, DynamoDB impl}, run against
      DynamoDB Local in CI, including a crash-mid-transaction invite-accept case
  - Surfaced by: Test review issues 1 and 2, outside-voice atomicity finding
  - Files: `tests/FoodManager.Api.Tests/*ContractTests.cs`, `.github/workflows/pr-check.yml`
  - Verify: `dotnet test` green against both implementations; CI service container boots
  - _Estimate corrected from an earlier draft's non-credible 15min CC figure — dual-backend
    contract tests against a real DynamoDB Local container, including a transaction-failure
    case, is a half-day-plus effort._
- [ ] **T4 (P1, human: ~1-2 days / CC: ~3-4h)** — hosting — Add
      `Amazon.Lambda.AspNetCoreServer` entrypoint for the web/OAuth Lambda and a thin
      direct-Alexa.NET Lambda entrypoint
  - Surfaced by: §4 proposed architecture, architecture issue 1 (cold-start split)
  - Files: `src/FoodManager.Api/LambdaEntryPoint.cs` (new), new Alexa Lambda project
  - Verify: `sam local invoke` succeeds for both entrypoints
  - Verify also: confirm API Gateway HTTP API's request/response payload limit and
    integration timeout against actual controller usage (outside-voice finding — not
    yet checked against "controllers unchanged" claim)
- [ ] **T5 (P1, human: ~1h / CC: ~10min)** — cleanup — Delete `ConnectAttempt`
      model/repo/nonce-PKCE branch (`OAuthController.ConnectNonce`, `GET /alexa/linked`)
  - Surfaced by: Code quality issue 2, decision 3
  - Files: `src/FoodManager.Shared/Models/ConnectAttempt.cs`, `OAuthController.cs`
  - Verify: `dotnet build` clean, no remaining references
- [ ] **T6 (P1, human: ~4-6h / CC: ~1-2h)** — monitoring — EventBridge-scheduled smoke
      Lambda + `ask-cli` voice simulation + CloudWatch alarms → SNS
  - Surfaced by: §9, Performance issue 1
  - Files: new smoke-test Lambda, `infra/` alarm resources
  - Verify: manually trigger the smoke Lambda, confirm alarm fires on induced failure
  - Needs: a dedicated synthetic test household/account (not a real user's data) for
    the smoke Lambda to exercise reads against — outside-voice finding, no owner until now
- [ ] **T7 (P2, human: ~30min / CC: ~10min)** — docs — Write `NAMING.md` at repo root
      per §5
  - Surfaced by: Code quality issue 3, decision 5
  - Files: `NAMING.md`
  - Verify: table covers every resource type in §4's diagram
- [ ] **T8 (P1, human: ~30min / CC: ~5min)** — cutover — CI/CD via GitHub Actions OIDC
      to AWS, CodeDeploy canary alias shift, delete Azure resource group on success
      (only after T9 data migration has run and been verified)
  - Surfaced by: §9 tooling, decision 1
  - Files: `.github/workflows/*.yml`, `deploy/` scripts
  - Verify: a full deploy completes with the canary shift and passes the smoke Lambda
      before Azure is deleted
- [ ] **T9 (P1, human: ~2-4h / CC: ~1h)** — data migration — One-shot script to read
      the live `households.db` (SQLite) + JSON shopping-list/category files from the
      production Azure disk and write them into the new DynamoDB table per §10's key
      schema, run once immediately before T8's Azure deletion
  - Surfaced by: outside-voice finding — decision 1 ("delete Azure immediately") had
    no data-migration step, which is a data-loss bug in the plan as originally written
  - Files: new `tools/migrate-to-dynamodb/` script
  - Verify: row counts match between source and destination for every table/file;
    spot-check a real household's shopping list post-migration
- [ ] **T10 (P1, human: ~15min / CC: ~5min)** — cutover — Update the Google OAuth
      "Authorized redirect URIs" in Google Cloud Console to the new API Gateway
      endpoint (or custom domain, if T13 adds one)
  - Surfaced by: outside-voice finding — no task updated this despite the endpoint changing
  - Files: none (console change) — document the exact URI in the PR description
  - Verify: Google sign-in completes successfully against the new endpoint
- [ ] **T11 (P1, human: ~15min / CC: ~5min)** — cutover — Update the Alexa skill's
      endpoint in the Alexa Developer Console to the new Lambda ARN (via `ask-cli`,
      already authenticated in this environment)
  - Surfaced by: outside-voice finding — confirmed via live `ask smapi
    get-skill-manifest` that the current manifest points at the old
    `food-manager-alexa-proxy` ARN; the new function's ARN must replace it
  - Files: none (SMAPI/console change)
  - Verify: `ask smapi get-skill-manifest` shows the new ARN; a real voice test passes
- [ ] **T12 (P1, human: ~30min / CC: ~10min)** — cutover — Migrate Google/Alexa OAuth
      client secrets to AWS Secrets Manager, referenced by the new Lambdas
  - Surfaced by: outside-voice finding — the naming table's `secret-` prefix implied
    this but no task actually did it
  - Files: `infra/` (Secrets Manager resources), Lambda environment/IAM wiring
  - Verify: Lambdas resolve secrets at runtime without them appearing in Terraform
    state or environment variables in plaintext
- [ ] **T13 (P1, human: ~1-2h / CC: ~15min)** — client — Cut a new signed Flutter
      release (`--dart-define=API_BASE_URL=<new endpoint>`) and push to the Play
      Store, timed so it reaches users no earlier than T8's cutover completes
  - Surfaced by: outside-voice finding — "no Flutter client changes" (§2 non-goals)
    is true for code, but the build flag + release/publish step is a real dependency
    the plan didn't track
  - Files: none in this repo beyond the existing release workflow/tag
  - Verify: a build from the new release successfully talks to the new API

## Tension notes (not resolved — recorded for visibility, per outside-voice review)

- **Cold-start bet vs. cost goal (decision 7).** If post-cutover metrics show cold
  starts on the web/OAuth Lambda are actually a problem and provisioned concurrency
  gets enabled (per TODOS.md's contingent follow-up), that reintroduces an
  always-on-style cost — directly against Goal #3 (reduce cost). This is an accepted,
  named risk, not a contradiction to resolve now: the whole point of measuring first
  (decision 7) is to only pay that cost if the bet is actually wrong.
- **Rollback bake period vs. decision 1.** The outside voice argues deleting Azure
  immediately (decision 1) leaves no fallback if a subtle Lambda-hosting behavioral
  difference (header casing, timeout semantics, binary/base64 handling through API
  Gateway) surfaces after the 15-minute smoke-test window doesn't catch it. Tony
  confirmed immediate deletion is the intended choice (architecture issue 3) with the
  full context that no client codepath was migrating away suddenly — recorded here so
  the trade-off stays visible, not because it's being reopened.

## GSTACK REVIEW REPORT

| Review | Trigger | Why | Runs | Status | Findings |
|--------|---------|-----|------|--------|----------|
| CEO Review | `/plan-ceo-review` | Scope & strategy | 0 | — | not run |
| Codex Review | `/codex review` | Independent 2nd opinion | 0 | — | Codex CLI not installed; substituted with a Claude subagent outside-voice pass (see below) |
| Eng Review | `/plan-eng-review` | Architecture & tests (required) | 1 | CLEAR | 10 issues found (3 architecture, 4 code quality, 2 test gaps, 1 performance), 0 unresolved, 0 critical gaps |
| Design Review | `/plan-design-review` | UI/UX gaps | 0 | — | not applicable — server/infra only, no UI change |
| DX Review | `/plan-devex-review` | Developer experience gaps | 0 | — | not run |

- **OUTSIDE VOICE (Claude subagent, same model family — Codex unavailable):** found 5
  missing cutover tasks (data migration, Google redirect URI, Alexa endpoint update,
  secrets migration, Flutter client release — all added as T9-T13), a real correctness
  gap (DynamoDB invite-accept needs `TransactWriteItems`, added to §10/T2/T3), a data
  key-normalization risk (`CategoryCorrection`, added as a required check in T2), two
  non-credible task time estimates (corrected in T1/T3), and challenged whether the
  full migration was worth it at all versus a Azure-Functions-based cheaper fix —
  resolved by live evidence (`ask smapi get-skill-manifest` confirmed the Alexa
  connectivity problem is already solved by the existing Lambda proxy) plus the
  observation that the "cheap" alternative required an equally large storage
  migration while leaving the two-cloud problem unsolved.
- **CROSS-MODEL TENSION:** two points raised by the outside voice were not fully
  incorporated — see "Tension notes" above (cold-start-bet-vs-cost-goal, accepted as
  a named risk; rollback-bake-period-vs-immediate-decommission, Tony confirmed
  immediate deletion with full context). Neither blocks the review.
- **VERDICT:** ENG REVIEW CLEARED — architecture, code quality, tests, and performance
  sections complete, all findings (including outside-voice cross-model findings)
  resolved with an explicit user decision. CEO/Design/DX reviews not run — optional,
  and not clearly warranted here (infra/backend-only, no product-scope or UI change);
  recommend skipping DX review specifically since deploy ergonomics ARE this doc's
  subject matter already.

NO UNRESOLVED DECISIONS
