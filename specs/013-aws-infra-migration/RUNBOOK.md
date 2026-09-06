# Cutover runbook — spec 013 (dev first, then prod)

**Status at handoff (2026-09-06):** all code + infra is built, env-parameterized, and
locally verified (`sam local invoke` passes for all 3 Lambdas; `dotnet test` 314/314;
`terraform validate` clean). Nothing has been applied to AWS. This machine's safety
classifier blocks the agent from running AWS-mutating commands, so **you run the steps
below**; the agent prepared and tested every script.

Prereqs on your machine (all already present & authenticated): `aws` (user
`food-manager-deploy`), `az`, `ask`, `gh`, `dotnet`, Docker, `terraform`
(`~/bin/terraform.exe`), `sam` (`%APPDATA%\Python\Python313\Scripts`).

Legend: 🟢 safe/reversible · 🟡 billable but small & reversible · 🔴 **GATE — irreversible / production**

---

## Phase A — bootstrap (🟢 / 🟡)

```bash
# A1. State bucket + lock table + GitHub OIDC provider (idempotent, ~$0). ONE-OFF — never
#     runs in the deploy pipeline; the pipeline assumes these already exist.
pwsh infra/scripts/bootstrap-state.ps1        # or: bash infra/scripts/bootstrap-state.sh

# A2. Provider plugins + dev state
cd infra
~/bin/terraform.exe init -backend-config=backend-dev.hcl
```

---

## Phase B — dev environment (🟡 ~$0–2/mo idle)

```bash
# B1. Review, then create the dev stack
cd infra
~/bin/terraform.exe plan  -var-file=dev.tfvars -out=dev.tfplan
~/bin/terraform.exe apply dev.tfplan
~/bin/terraform.exe output          # note api_gateway_url

# B2. Push the OAuth secrets into Secrets Manager (reads them from the Azure app)
bash infra/scripts/push-secrets.sh dev

# B3. Deploy the Lambda code (local creds, immediate alias move — no canary for first deploy)
pwsh deploy/aws/deploy-code.ps1 -Env dev

# B4. Finish the dev Alexa skill now that lambda-foodmgr-alexa-dev-euw1 exists
pwsh deploy/alexa/deploy-skill.ps1 -Env dev

# B5. Verify
curl "$(cd infra && ~/bin/terraform.exe output -raw api_gateway_url)/health"     # -> {"status":"ok"}
aws lambda invoke --function-name lambda-foodmgr-smoke-dev-euw1 --payload '{}' /tmp/s.json --region eu-west-1 && cat /tmp/s.json
```

### B6. Synthetic test household + Flutter integration tests (T044, T058)
```bash
# Create a synthetic household via the dev API, then:
aws lambda update-function-configuration --function-name lambda-foodmgr-smoke-dev-euw1 \
  --environment "Variables={SYNTHETIC_HOUSEHOLD_ID=<id>,API_BASE_URL=<dev api url>,ALEXA_SKILL_ID=amzn1.ask.skill.7e175e79-5801-4a98-8764-5b64cf4f6c95}" --region eu-west-1

cd src/FoodManager.Flutter
flutter test integration_test/ --dart-define=API_BASE_URL=<dev api url> -d emulator-5554
```

---

## Phase C — prod prep (🟢)

```bash
cd infra
~/bin/terraform.exe init -reconfigure -backend-config=backend-prod.hcl
~/bin/terraform.exe plan -var-file=prod.tfvars -out=prod.tfplan   # REVIEW EVERY RESOURCE
```

Set GitHub Actions to use OIDC for future deploys (optional now, required to retire the
`food-manager-deploy` access keys):
```bash
gh secret delete AWS_ACCESS_KEY_ID   ;  gh secret delete AWS_SECRET_ACCESS_KEY   # if present
# deploy-aws.yml already assumes arn:aws:iam::328996809020:role/role-foodmgr-deploy-prod
```

---

## Phase D — prod cutover

```bash
# D1. 🔴 GATE — create real prod infrastructure (runs ALONGSIDE Azure; non-destructive)
cd infra && ~/bin/terraform.exe apply prod.tfplan
~/bin/terraform.exe output          # note prod api_gateway_url

# D2. Secrets
bash infra/scripts/push-secrets.sh prod

# D3. 🔴 GATE — migrate production data (DRY RUN FIRST)
#   Download live data from Azure App Service (Kudu):
APP=app-foodmanager-prod-42pt3vaj7pm3u
CREDS=$(az webapp deployment list-publishing-credentials -g rg-foodmanager-prod-uksouth -n $APP --query "{u:publishingUserName,p:publishingPassword}" -o json)
#   ... use the Kudu VFS API at https://$APP.scm.azurewebsites.net/api/vfs/  (path = DataStore__BasePath)
#   to pull households.db + households/ into ./prod-data/, then:
dotnet run --project tools/migrate-to-dynamodb -- --source ./prod-data --table ddb-foodmgr-core-prod-euw1 --dry-run
#   review counts, then live:
dotnet run --project tools/migrate-to-dynamodb -- --source ./prod-data --table ddb-foodmgr-core-prod-euw1

# D4. Deploy prod code (first deploy: immediate; later: --Canary)
pwsh deploy/aws/deploy-code.ps1 -Env prod

# D5. Repoint the front doors
#   Google OAuth redirect URIs — BROWSER (agent will drive; you're logged in):
#     add  <prod api url>/oauth/callback   (+ the dev url) to the OAuth 2.0 Client
#   Alexa skill endpoint -> prod Lambda + account linking -> prod api url:
pwsh deploy/alexa/deploy-skill.ps1 -Env prod

# D6. Verify prod healthy (health, a real household read, an Alexa simulate)
curl <prod api url>/health
ask smapi simulate-skill --skill-id amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4 \
  --stage development --input-content "ask food manager to add milk" --device-locale en-GB

# D7. 🔴 GATE — decommission Azure (only after D6 is green and stable for a bit)
az group delete -n rg-foodmanager-prod-uksouth --yes
az group delete -n ai_appi-foodmanager-prod-uksouth_8354a6b7-9224-47d1-bc66-a2736ed54d8a_managed --yes

# D8. Cut the Flutter release pointing at prod (T057)
cd src/FoodManager.Flutter
flutter build appbundle --release --dart-define=API_BASE_URL=<prod api url>
#   -> upload build/app/outputs/bundle/release/app-release.aab to the Play Console (manual)
```

---

## Phase E — cleanup (🟢)

- `deploy/deploy-api.ps1`, `deploy/main.bicep`, `deploy/deploy-alexa-lambda.ps1`,
  `deploy/alexa-lambda/`, `.github/workflows/deploy-api.yml` — retire (T053).
- `tools/migrate-to-dynamodb/` — one-shot; keep in history, remove from the build.
- Follow-up PR: delete `ICorrectionService`/`SqliteCorrectionService`/`CategoryCorrection` (T060).
- After ~1 week, compare AWS Cost Explorer vs the last Azure bill; record in the design doc (T052).

## Firebase / analytics backlog (deferred per your call — post-launch)

- [ ] Create a Firebase project (or 2: dev + prod), add an Android app for the package name.
- [ ] Download `google-services.json` into `src/FoodManager.Flutter/android/app/`.
- [ ] Verify the GA4 connect-funnel events land (spec 012 `AnalyticsService`).
- [ ] Add `google-services.json` provisioning to the release runbook / CI secrets.
