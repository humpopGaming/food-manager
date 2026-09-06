# Cutover runbook - spec 013 (dev first, then prod)

## Where we are (2026-09-06)

**Phase A (bootstrap) - DONE.** State bucket, lock table, GitHub OIDC provider created.

**Phase B (dev environment) - DONE and verified:**
- `terraform apply -var-file=dev.tfvars` - full dev stack live in eu-west-1
- `push-secrets.ps1 -Env dev` - Google/Alexa OAuth secrets in Secrets Manager
- `deploy-code.ps1 -Env dev` - all 3 Lambdas on real code
- Verified: `GET /health` -> ok; `GET /households/{id}/items` -> clean 404 (DynamoDB read + IAM work);
  API cold start ~1.7s / warm 4-26ms
- Dev Alexa skill `amzn1.ask.skill.b15064ad-3808-4646-bff1-c3d6f31d74a6` ("Food Manager (dev)"):
  manifest + interaction model + account linking all SUCCEEDED, pointed at the dev API
- `deploy/alexa-lambda/regression/run-regression.ps1 -FunctionName lambda-foodmgr-alexa-dev-euw1`:
  no-token + bogus-token checks PASS (exercises the Alexa Lambda's DynamoDB token lookup)
- `dotnet test` 314/314, `flutter test` 546/546

**Phase B leftovers (optional, low priority):**
```powershell
# pick up the recreated dev skill id on the smoke lambda
cd C:\repos\food-manager\infra ; terraform apply "-var-file=dev.tfvars" -auto-approve

# synthetic test household for the smoke lambda's data-path check (T44) - after you have a
# real household id in dev: aws lambda update-function-configuration --function-name
# lambda-foodmgr-smoke-dev-euw1 --environment Variables={SYNTHETIC_HOUSEHOLD_ID=...,...}

# offline app regression (boots the emulator)
C:\repos\food-manager\deploy\run.ps1        # then: cd src\FoodManager.Flutter ; flutter test integration_test/
```

---

## DECISION NEEDED before Phase C: prod deploy style

prod.tfvars currently has `enable_canary_deploy = true`, which needs **AWS CodeDeploy
activated on the account**. Dev hit `SubscriptionRequiredException` - CodeDeploy has never
been used on this account.

- **Option A (recommended for now):** set `enable_canary_deploy = false` in prod.tfvars too.
  Prod deploys move the `live` alias immediately (same as dev). No canary auto-rollback, but
  the smoke Lambda + CloudWatch alarms still catch a bad deploy within ~15 min, and with ~0
  real users today the risk window is tiny. Add canary later once CodeDeploy is sorted.
- **Option B:** activate CodeDeploy first (open the CodeDeploy console in eu-west-1; if it
  still errors, raise an AWS support case to enable it), then keep `= true`.

---

## Phase C - prod prep

```powershell
cd C:\repos\food-manager\infra
terraform init -reconfigure "-backend-config=backend-prod.hcl"
terraform plan "-var-file=prod.tfvars" "-out=prod.tfplan"     # REVIEW EVERY RESOURCE
```

---

## Phase D - prod cutover

```powershell
# D1. GATE - create prod infra (runs ALONGSIDE Azure; nothing user-facing changes)
cd C:\repos\food-manager\infra ; terraform apply "prod.tfplan"
terraform output           # note the prod api_gateway_url

# D2. Secrets
C:\repos\food-manager\infra\scripts\push-secrets.ps1 -Env prod

# D3. GATE - migrate production data
#   Download live data from Azure (Kudu). $APP.scm.azurewebsites.net/api/vfs/ , path = DataStore__BasePath.
#   Pull households.db + households/ into .\prod-data\ then:
dotnet run --project tools/migrate-to-dynamodb -- --source .\prod-data --table ddb-foodmgr-core-prod-euw1 --dry-run
#   review row counts, then for real (drop --dry-run)

# D4. Deploy prod code
C:\repos\food-manager\deploy\aws\deploy-code.ps1 -Env prod

# D5. Repoint the front doors
#   Google OAuth: add <prod api url>/oauth/callback (+ the dev url) to the OAuth 2.0 client
#     in console.cloud.google.com (project "food-manager"). The agent can drive this in a
#     browser you're logged into.
#   Alexa: point the LIVE skill at the prod Lambda + account linking at the prod API:
C:\repos\food-manager\deploy\alexa\deploy-skill.ps1 -Env prod

# D6. Verify prod
Invoke-RestMethod <prod api url>/health
C:\repos\food-manager\deploy\alexa-lambda\regression\run-regression.ps1 -FunctionName lambda-foodmgr-alexa-prod-euw1

# D7. GATE - decommission Azure (only after D6 green + stable)
az group delete -n rg-foodmanager-prod-uksouth --yes
az group delete -n ai_appi-foodmanager-prod-uksouth_8354a6b7-9224-47d1-bc66-a2736ed54d8a_managed --yes

# D8. Cut the Flutter release (T057)
cd C:\repos\food-manager\src\FoodManager.Flutter
flutter build appbundle --release --dart-define=API_BASE_URL=<prod api url>
#   -> upload build\app\outputs\bundle\release\app-release.aab to the Play Console (manual)
```

---

## Phase E - cleanup

- Retire `deploy/deploy-api.ps1`, `deploy/main.bicep`, `deploy/deploy-alexa-lambda.ps1`,
  `deploy/alexa-lambda/` (keep the regression/ folder - repoint its default FunctionName),
  `.github/workflows/deploy-api.yml` (T053).
- Follow-up PR: delete `ICorrectionService`/`SqliteCorrectionService`/`CategoryCorrection` (T060).
- After ~1 week: AWS Cost Explorer vs the last Azure bill, record in the design doc (T052).

## Firebase / analytics backlog (deferred - post-launch)

- [ ] Create a Firebase project (dev + prod), add an Android app for the package name.
- [ ] Download `google-services.json` into `src/FoodManager.Flutter/android/app/`.
- [ ] Verify GA4 connect-funnel events land (spec 012 `AnalyticsService`).
- [ ] Add `google-services.json` to the release runbook / CI secrets.
