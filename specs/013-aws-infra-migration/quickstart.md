# Quickstart: local dev/test loop for the AWS migration

## One-time setup

```powershell
# Confirm tooling (installed/confirmed 2026-09-05 — see research.md "Local dev/test tooling availability")
terraform -version
dotnet-lambda --help
docker version
sam --version          # AWS SAM CLI — confirm installed
jq --version            # confirm installed
aws sts get-caller-identity   # already authenticated as food-manager-deploy
az account show               # already authenticated (only needed until Azure decommission)
ask --version                  # already authenticated, vendor MNEW6CLB0BRSA
```

## Contract tests (T3) — the primary local dev loop while building repositories

```powershell
# Start DynamoDB Local (Docker) — one container, reused across test runs
docker run -d --name dynamodb-local -p 8000:8000 amazon/dynamodb-local

# Run just the new contract tests against it
dotnet test tests/FoodManager.Api.Tests --filter "FullyQualifiedName~ContractTests"

# Full existing suite must stay green throughout (regression gate, FR-001)
dotnet test FoodManager.slnx
```

CI wires the same `amazon/dynamodb-local` image as a GitHub Actions service container
(no local Docker needed in CI) — see tasks.md T3.

## Testing a Lambda handler locally before deploying (T4)

```powershell
# .NET Lambda package build
dotnet lambda package -pl src/FoodManager.Api -o publish/api.zip
dotnet lambda package -pl src/FoodManager.AlexaLambda -o publish/alexa.zip

# Local invoke against a sample API Gateway event (create fixtures under events/)
sam local invoke ApiFunction --event events/apigw-sample-request.json
sam local invoke AlexaFunction --event events/alexa-sample-skillrequest.json
```

## Voice-flow simulation (T6, T11) — no physical device needed

```powershell
# Confirm the CURRENT skill endpoint (already run once during eng review):
ask smapi get-skill-manifest -s amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4 -g development

# After T11 updates the endpoint to the new Lambda ARN, simulate a real utterance
# end-to-end (real NLU, real Lambda invoke, no device):
ask smapi simulate-skill -s amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4 `
  -g development `
  --text "ask food manager to add milk to my shopping list"
```
**Caution — do not run `simulate-skill` against the live skill before T11's cutover
is actually ready**: this exercises the REAL configured endpoint against whatever
account is currently linked. Treat this exactly like the design doc's "dedicated
synthetic test household/account" requirement (T6) — never simulate against a real
user's linked account/household.

## Terraform (T1) — plan before apply, always

```powershell
cd infra
terraform init
terraform plan -out=tfplan     # review every resource before creating anything real
terraform apply tfplan          # creates real, billable AWS resources — confirm first
```

## Full end-to-end Flutter verification (per CLAUDE.md Definition of Done)

```powershell
./deploy/run.ps1                 # boots FoodManager_API35 AVD, builds/installs/launches
# Then run the integration_test/ suites covering the Alexa/sync/connect flow, per
# CLAUDE.md's Definition of Done item 2 — required if this migration touches those paths
# (it does: the Alexa Lambda entrypoint, and cutover repoints the app at a new API host).
```

## Data migration dry run (T9) — before touching production

```powershell
# Run against a COPY of production data first, never the live households.db directly
cp -r <azure-downloaded-data-dir> ./migration-dryrun-data
dotnet run --project tools/migrate-to-dynamodb -- --source ./migration-dryrun-data --dry-run
# Compare row counts / spot-check output before ever running against the real data path (T9 in tasks.md)
```
