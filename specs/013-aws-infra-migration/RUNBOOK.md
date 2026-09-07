# Cutover runbook - spec 013

## Status (2026-09-07): prod cutover done, 3 steps remain

Everything through D6 is **done and verified**:

| Phase | State |
|---|---|
| A - bootstrap (state bucket, lock table, OIDC provider) | done |
| B - dev environment | done; verified (health, DynamoDB read, Alexa regression) |
| C - prod prep (`terraform init -reconfigure backend-prod`, plan) | done |
| D1 - `terraform apply prod.tfplan` (30 resources) | done |
| D2 - `push-secrets.ps1 -Env prod` | done |
| D3 - production data migration | done; **125 items in `ddb-foodmgr-core-prod-euw1`** (7 households, 2 users, 70 categories, 25 items, 16 memberships, 3 Alexa tokens; 9 expired authcodes TTL-reaped) |
| D4 - `deploy-code.ps1 -Env prod` | done; API version live on the `live` alias |
| D5 - Google OAuth redirect URIs (prod + dev `/oauth/google-callback`) | done (by maintainer) |
| D5 - `deploy-skill.ps1 -Env prod` (live Alexa skill -> prod Lambda + prod account linking) | done; manifest + model SUCCEEDED |
| D6 - verify prod | done: `/health` ok, DynamoDB read path, Alexa regression PASS, `/oauth/authorize` -> 302 to Google with the prod callback + real Google client_id |

Prod API: `https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com`
Dev API:  `https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com`

**Azure App Service is still up** and is still the backend for existing installed app
copies (they point at the Azure URL until a new release ships). It receives no new Alexa
or OAuth traffic.

---

## Remaining

### 1. Land the branch (do first)

`013-aws-infra-migration` is ~35 commits ahead of `main` with no PR. Merge it before
tagging a release. The Phase E cleanup (below) is already folded into this branch so the
merge does NOT trigger an Azure deploy (`.github/workflows/deploy-api.yml` is deleted).

### 2. D8 - Flutter release

The release pipeline (`.github/workflows/release-flutter.yml`) is now pointed at AWS (via
the `API_BASE_URL` repo variable, default = the prod API Gateway). To ship:

```powershell
# optional: make it explicit
gh variable set API_BASE_URL --body "https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com"

# bump src/FoodManager.Flutter/pubspec.yaml `version:` (e.g. 0.1.010+5), commit on main, then:
git tag v0.1.010+5
git push origin v0.1.010+5
```

The pipeline runs tests, signs, builds the AAB (baked with the prod API URL), publishes a
GitHub Release, and uploads to the Play Store **internal track as a draft**. Promote the
draft to release in the Play Console.

**Real-device check** (optional): on a phone whose account is linked to Alexa, say
"Alexa, ask food manager to add milk". Works without re-linking => the Alexa token
migration succeeded.

### 3. D7 - GATE: decommission Azure

Only after D8 has shipped and you've had a stability window (a day+). Irreversible.

```powershell
az group delete -n rg-foodmanager-prod-uksouth --yes
az group delete -n ai_appi-foodmanager-prod-uksouth_8354a6b7-9224-47d1-bc66-a2736ed54d8a_managed --yes
```

Then remove the leftover Azure redirect URI from the Google OAuth client, and the
`AZURE_CLIENT_ID`/`AZURE_TENANT_ID`/`AZURE_SUBSCRIPTION_ID` repo secrets.

### 4. Follow-ups (any time)

- Follow-up PR: delete `ICorrectionService`/`SqliteCorrectionService`/`CategoryCorrection`
  (dead code, `TODOS.md` T060).
- After ~1 week: AWS Cost Explorer vs the last Azure bill; record actual vs projected
  saving in `docs/designs/2026-09-05-aws-architecture-redesign.md`.
- `enable_canary_deploy` is `false` (CodeDeploy not activated on the account). To add
  canary + auto-rollback later: activate CodeDeploy in the eu-west-1 console, flip
  `prod.tfvars`, `terraform apply`.
- Optional: a custom domain for the API Gateway so the URL is stable/pretty, then update
  the `API_BASE_URL` repo variable + the Google/Alexa configs once.

### 5. Firebase / analytics backlog (deferred - post-launch)

- [ ] Create a Firebase project (dev + prod), add an Android app for the package name.
- [ ] Download `google-services.json` into `src/FoodManager.Flutter/android/app/`.
- [ ] Verify GA4 connect-funnel events land (spec 012 `AnalyticsService`).
- [ ] Add `google-services.json` to the release runbook / CI secrets.

---

## Phase E cleanup - DONE on this branch

Retired: `.github/workflows/deploy-api.yml`, `deploy/deploy-api.ps1`, `deploy/main.bicep`,
`deploy/deploy-alexa-lambda.ps1`, `deploy/alexa-lambda/index.mjs`. The Alexa voice
regression moved to `deploy/alexa/regression/` with its default `-FunctionName` now
`lambda-foodmgr-alexa-prod-euw1`. `deploy/deploy-all.ps1` no longer deploys to Azure (just
gates a release build on green tests). CLAUDE.md + the constitution describe the AWS stack.
