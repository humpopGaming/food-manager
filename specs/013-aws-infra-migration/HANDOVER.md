# Handover: AWS infrastructure migration (spec 013)

**Written**: 2026-09-06 | **Branch**: `013-aws-infra-migration` (10 commits, clean working
tree, nothing pushed) | **For**: whoever picks this up next, human or agent

## The goal

Migrate `FoodManager.Api`'s server side from Azure App Service (SQLite + JSON files) to
AWS (Lambda + API Gateway + DynamoDB), with **zero observable behavior change** to end
users, while adding automated post-deploy verification (which doesn't exist today) and
cutting infra cost from ~£18-21/mo to an estimated ~$1-3/mo. Full rationale, architecture,
and decisions are in `docs/designs/2026-09-05-aws-architecture-redesign.md` (eng-reviewed,
cross-model challenged) — read that first if anything below is unclear on *why*.

Read in this order: this file → `docs/designs/2026-09-05-aws-architecture-redesign.md` →
`specs/013-aws-infra-migration/{spec,plan,research,data-model}.md` → `tasks.md` (60 tasks,
T001-T060, most already done — see below for which).

## What's actually done (built, and tested where stated — not just compiled)

All code is on this branch, all committed, all passing.

1. **DynamoDB repository implementations** for every interface (Household, Membership,
   Invite, ShoppingList, Category, UserAccount, AlexaOAuthToken, AppSessionToken,
   AuthorizationCode) — `src/FoodManager.Api/Services/DynamoDb*.cs`. Wired into
   `Program.cs` behind `Storage:Backend` config (`Local` default = old JSON/SQLite stack,
   `DynamoDb` = new). **Two real bugs found and fixed while building this, not assumed away:**
   - Invite-accept was **never atomic**, even on the current live SQLite stack (the
     controller called two separate repository methods with no shared transaction — a
     crash between them could leave a consumed invite with no membership). Fixed via a new
     `IInviteRepository.RedeemAndCreateMembershipAsync` — real SQLite transaction for the
     old stack, `TransactWriteItems` for DynamoDB. See `HouseholdsController.RedeemInvite`.
   - `CategoryCorrection`/`ICorrectionService`/`SqliteCorrectionService` looked like live
     server data (the design doc assumed so) but is **dead code** — never registered in
     `Program.cs`, never called by any controller. Not migrated. See §"Known-dead code"
     below.
2. **`ConnectAttempt`/nonce-PKCE deleted end-to-end** — model, repository, both
   controllers' usages (`OAuthController`, `LinkStatusController`). CLAUDE.md had already
   flagged this as dead; confirmed and removed. `LinkStatusController` now only serves the
   by-identity poll.
3. **96 interface-level contract tests** (`tests/FoodManager.Api.Tests/*ContractTests.cs`)
   — each repository interface has an abstract test base class run against both the old
   implementation and the new DynamoDB one, proving behavioral parity. Run for real against
   **DynamoDB Local in Docker**, not mocked. **314/314 total tests pass.**
4. **Both Lambda entrypoints**:
   - `FoodManager.Api` — one line added to `Program.cs`
     (`builder.Services.AddAWSLambdaHosting(LambdaEventSource.HttpApi)`, via
     `Amazon.Lambda.AspNetCoreServer.Hosting`). Same `Program.cs` runs under Kestrel
     locally (verified: still boots via `dotnet run`) and under Lambda in production — no
     duplicated Startup class.
   - `src/FoodManager.AlexaLambda/Function.cs` — thin, no ASP.NET Core host (protects
     Alexa's 8s timeout), reuses `AlexaController` directly by constructing it and calling
     `.Post()` — zero duplicated intent-handling logic.
   - `src/FoodManager.SmokeTest/Function.cs` — EventBridge-scheduled health check +
     synthetic-household read; **the voice-flow half (`ask smapi simulate-skill`) is
     honestly NOT implemented** — needs a Login-with-Amazon token not yet provisioned. Flagged
     in code, not faked.
5. **Terraform** (`infra/*.tf`) for the whole stack — DynamoDB (5 GSIs, native TTL), both
   Lambdas + smoke-test Lambda, API Gateway HTTP API, least-privilege IAM (deploy role +
   Lambda execution role, GitHub OIDC trust — fixes the finding that the current
   `food-manager-deploy` IAM user has `AdministratorAccess`), CloudWatch alarms + EventBridge
   schedule, SNS alerts, CodeDeploy canary config, Secrets Manager. `terraform validate`
   passes. **Never applied — no AWS resources exist from this work.**
6. **Migration tool** (`tools/migrate-to-dynamodb/`) — reads `households.db` + per-household
   JSON, writes to DynamoDB. **Verified live**: seeded data via the real repository classes,
   ran the tool for real against DynamoDB Local, confirmed the output via
   `aws dynamodb query`. Never run against real production data.
7. **`NAMING.md`** (AWS+Azure naming convention), constitution bumped to v2.2.0, CLAUDE.md
   updated to honestly describe the migration as built-but-not-cut-over.
8. **`.github/workflows/deploy-aws.yml`** — a **template**, not a working pipeline. Contains
   a literal `<account-id>` placeholder and assumes IAM/CodeDeploy resources that don't
   exist yet (Terraform hasn't been applied). The CodeDeploy canary trigger step is a
   documented comment, not real code — its AppSpec depends on values only known after
   Terraform's first apply.
9. **CI** (`.github/workflows/pr-check.yml`) now runs DynamoDB Local as a service container
   so the new contract tests run in CI too.

## Known-dead code — deliberately NOT touched (tracked in `TODOS.md`)

Found during this work but kept out of this branch's diff on purpose (scope control):
- `ICorrectionService`/`SqliteCorrectionService`/`CategoryCorrection` (FoodManager.Shared)
- `tests/FoodManager.Mobile.Tests` (pre-existing orphan, predates this work)
- `deploy/deploy-api.ps1`, `deploy/main.bicep`, `deploy/alexa-lambda/`, `deploy/deploy-alexa-lambda.ps1`
  (Azure-era — retiring these is task T053, which only makes sense *after* the real Azure
  decommission, not before)

All three are cheap, safe, standalone deletions whenever someone wants to do them — see
`TODOS.md` for exact rationale on each.

## Gaps — things claimed as "done" elsewhere in this conversation that are NOT actually verified

Be honest with the user about these; don't let them slide into "it works":
- **`sam local invoke` was never run** against either Lambda entrypoint, despite being
  planned (tasks.md T039). No event fixtures exist under an `events/` directory. The
  Lambda-shaped request/response path (API Gateway proxy format v2.0, Alexa `SkillRequest`)
  has been compiled but never actually exercised.
- **Flutter `integration_test/` suites were never run.** CLAUDE.md's own Definition of Done
  requires this for any change touching the Alexa/sync/connect flow — this migration
  touches the Alexa path (new Lambda entrypoint) and hasn't had this gate applied.
- **Nothing has been deployed to real AWS.** Everything above is local/DynamoDB-Local/unit-
  and-contract-test verified only.
- **No dev/staging AWS environment exists.** Terraform's `env` variable defaults to `prod`
  only; nothing has ever been applied for any environment.

## Recommended next steps, in order

1. **Close the verification gap before touching real AWS**: create `events/` fixtures and
   run `sam local invoke` against both `FoodManager.Api`'s Lambda handler and
   `FoodManager.AlexaLambda`. Then run the Flutter `integration_test/` suites on
   `FoodManager_API35` per CLAUDE.md's Definition of Done.
2. **Bootstrap Terraform's remote state** (S3 bucket + DynamoDB lock table — see
   `infra/README.md`'s "Before running terraform init/plan/apply" section) — this is a
   one-time manual step, not yet done.
3. **Consider standing up a `dev`/`stage` environment first**, not jumping straight to
   `prod` — Terraform already supports this via the `env` variable, just needs a
   `terraform.tfvars` (or `-var env=dev`) and a second state key.
4. **`terraform apply`** — real, billable AWS resources. Get explicit sign-off before
   running this; it was deliberately never run during this session.
5. **Wire up `.github/workflows/deploy-aws.yml`** for real — replace `<account-id>`,
   confirm the IAM role ARN Terraform actually produced, add the CodeDeploy trigger step
   (left as a comment — needs the real AppSpec shape).
6. **Provision the SMAPI Login-with-Amazon token** in Secrets Manager and finish the
   smoke test's voice-flow check (currently a documented gap in
   `src/FoodManager.SmokeTest/Function.cs`).
7. **Provision the synthetic test household** (tasks.md T44) and set
   `SYNTHETIC_HOUSEHOLD_ID` on the smoke-test Lambda — currently no-ops safely without it.
8. **The cutover runbook itself** (tasks.md T45-T52, in this order): Google OAuth redirect
   URI update → Alexa skill endpoint update (`ask smapi update-skill-manifest`) → secrets
   migration → **production data migration** (dry-run first, then live — `tools/migrate-to-dynamodb`)
   → full deploy via the canary shift → **only after that's verified healthy**, delete the
   Azure resource group → measure real AWS billing against the old Azure bill.
9. **Cut the Flutter release** (`--dart-define=API_BASE_URL=<new endpoint>`) timed no
   earlier than step 8's cutover completing.
10. Retire the Azure-era deploy scripts (§"Known-dead code" above) once step 8 is done.

**Every step from #4 onward is a real-money or production-affecting action** — confirm
with the user explicitly before running any of them, consistent with how this branch was
built (nothing beyond Terraform *files* and DynamoDB-Local-backed tests was ever executed
against anything real).

## Useful commands

```powershell
# Full test suite (314 tests, includes 96 DynamoDB-Local-backed contract tests)
docker start dynamodb-local   # if not already running — `docker ps` to check
dotnet test tests/FoodManager.Api.Tests -c Debug

# Terraform (never actually applied — read infra/README.md's bootstrap steps first)
cd infra && terraform init && terraform validate

# Migration tool dry run
dotnet run --project tools/migrate-to-dynamodb -- --source <data-dir> --dry-run
```

## Where things live

- Design doc (source of truth for *why*): `docs/designs/2026-09-05-aws-architecture-redesign.md`
- Spec/plan/research/data-model/tasks: `specs/013-aws-infra-migration/`
- New DynamoDB repos: `src/FoodManager.Api/Services/DynamoDb*.cs`
- New Lambda projects: `src/FoodManager.AlexaLambda/`, `src/FoodManager.SmokeTest/`
- New contract tests: `tests/FoodManager.Api.Tests/*ContractTests.cs`, fixture in `DynamoDbTestFixture.cs`
- Terraform: `infra/*.tf` (read `infra/README.md` before running anything)
- Migration tool: `tools/migrate-to-dynamodb/Program.cs`
- Deferred cleanup items: `TODOS.md`
- Naming convention: `NAMING.md`
