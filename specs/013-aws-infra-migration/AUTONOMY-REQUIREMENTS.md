# Autonomy requirements — what's needed to run spec 013 (dev + prod) end-to-end

**Written**: 2026-09-06 | **Branch**: `013-aws-infra-migration` | **Purpose**: the tool +
access checklist for taking the AWS migration all the way to a released, testable dev
environment and a live prod cutover, as autonomously as possible.

Legend: ✅ already satisfied · 🔧 I can set this up myself, no login · 🔑 needs you (a login,
a console click, or a value I can't/shouldn't read) · ⛔ currently blocked by this
environment's safety classifier

---

## 1. CLI tools

| Tool | Status | Notes |
|---|---|---|
| .NET SDK 10.0.301 | ✅ | |
| Docker (+ `dynamodb-local` container) | ✅ | already running on :8000 |
| AWS CLI v2.36 | ✅ | authed as IAM user `food-manager-deploy` (AdministratorAccess) in acct `328996809020` |
| AWS SAM CLI 1.166 | ✅ 🔧 | installed via pip this session; `sam.exe` is in `%APPDATA%\Python\Python313\Scripts` — I'll add it to PATH |
| `dotnet lambda` (Amazon.Lambda.Tools 7.0) | ✅ | |
| ask-cli 2.30 | ✅ | **authed** — vendor visible, skill `amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4` ("Food manager", en-GB) is still `DEVELOPMENT` (no live Alexa users yet) |
| GitHub CLI 2.92 | ✅ | authed as `humpopGaming`, repo `humpopGaming/food-manager` |
| Azure CLI | ✅ | authed, "Azure subscription 1"; prod RG `rg-foodmanager-prod-uksouth`, app `app-foodmanager-prod-42pt3vaj7pm3u` |
| Node 24 / npm 11 / Java 17 | ✅ | |
| Flutter + `FoodManager_API35` emulator | ✅ | |
| **Terraform >= 1.9** | 🔧 | not installed — I'll install via Chocolatey (present, v2.5.1) |
| `zip`, `jq` | 🔧 | not installed — convenience; I'll install via Chocolatey |
| `gcloud` CLI | 🔑 (maybe) | not installed. Only needed if we script anything in Google Cloud. **Redirect-URI editing is not exposed by gcloud** → browser instead (see §3.1) |

## 2. Access already in hand (no action from you)

- **AWS** — full admin; can bootstrap state, `terraform apply`, deploy Lambda code, create
  the synthetic test household.
- **Azure** — can read prod config and download prod data (see §4), and delete the RG at
  cutover.
- **Alexa / SMAPI** — ask-cli is authed; can `update-skill-manifest` (endpoint repoint) and
  `simulate-skill` (voice smoke check) **without** the "LWA token not provisioned" blocker
  the handover feared — *to be confirmed by a live `ask smapi simulate-skill` call*.
- **GitHub** — can set Actions secrets/variables and dispatch `deploy-aws.yml`.
- **Android signing** — `src/FoodManager.Flutter/android/key.properties` + keystore exist
  locally; local signed release builds work.

## 3. What I need from you

### 3.1 Google OAuth redirect URIs 🔑 ⛔
The OAuth 2.0 Client used for Alexa account-linking / Google Sign-In needs the **new API
Gateway URLs** (one for dev, one for prod) added to its *Authorized redirect URIs*. There is
no reliable CLI/API for this — it's a console edit. Options:
- **(a)** You add them when I hand you the exact 2 URIs (produced by `terraform apply`), or
- **(b)** I drive `console.cloud.google.com` in a browser with you logged in.

I also need to know **which GCP project** owns that OAuth client. (The client **ID/secret**
I can read from Azure app settings — *if* you allow it: see §5.)

### 3.2 Firebase `google-services.json` 🔑
Absent locally (`src/FoodManager.Flutter/android/app/`). Not needed for the API cutover or
for `flutter test` / debug builds, but **is** needed for a real analytics-enabled release
build. Provide the file (prod), and ideally a separate dev Firebase app too.

### 3.3 A few values 🔑
- `alert_email` — the address for the SNS ops-alert topic (Terraform var).
- Confirm the **OIDC deploy model**: replace the `food-manager-deploy` admin IAM user with
  the GitHub-OIDC `role-foodmgr-deploy-<env>` role that `infra/iam.tf` creates, and delete
  the admin user once the pipeline works. (Repo is `humpopGaming/food-manager` — already
  known.)

### 3.4 Alexa dev/prod model 🔑 — pick one
There is **one** skill today (unpublished). For a dev environment:
- **(a)** Keep the single skill; point its `development` stage endpoint at the **dev**
  Lambda while iterating, then repoint to **prod** Lambda for release. Simple, but you
  can't A/B them.
- **(b)** I clone a second skill "Food Manager (dev)" via ask-cli, permanently pointed at
  dev. Cleaner separation; two skills to maintain.

### 3.5 Still gated on an explicit go/no-go from you (per the handover's risk posture)
Even fully tooled, I will stop and ask before: **prod `terraform apply`**, **prod data
migration** (`tools/migrate-to-dynamodb` live run), and **Azure RG deletion**.

### 3.6 Play Store
Release upload stays manual in the Play Console — your step, unchanged.

## 4. Data I extract myself (once §5 is resolved)

- **Prod config + OAuth secrets** — `az webapp config appsettings list` on the prod app
  (keys seen: `GoogleSignIn__ClientId/Secret`, `Alexa__OAuthClientId/Secret`,
  `Alexa__SkillId`, `ApplicationInsights__ConnectionString`, `DataStore__BasePath`,
  `Server__BaseUrl`).
- **Prod data for migration** — download `households.db` + `households/` from the App
  Service via the Kudu VFS API (`https://<app>.scm.azurewebsites.net/api/vfs/`), from the
  path in `DataStore__BasePath`.

## 5. Environment blocker to clear ⛔

This session's safety classifier is **blocking `az webapp config appsettings list` when it
returns values** (treated as secret extraction) and blocked one `cat` of `key.properties`.
To run autonomously I need either:
- a Bash permission allow-rule for `az webapp config appsettings list` and
  `az webapp deployment list-publishing-credentials` (and Kudu `curl` to `*.scm.azurewebsites.net`), **or**
- you paste the 6 config values above into a local gitignored file I can read.

## 6. Build/refactor work included (no external dependency — I just do it)

1. Parameterize `infra/*.tf` resource names by `var.env`; partial S3 backend config so dev
   and prod keep separate state; `infra/dev.tfvars` + `infra/prod.tfvars`.
2. One-off bootstrap script for the TF state bucket + lock table.
3. `template.yaml` + `events/` fixtures; run `sam local invoke` for both Lambda handlers (T039).
4. Fill `deploy-aws.yml` placeholders (`<account-id>`, role ARN, `<github-org>`,
   `<alexa-skill-id>`), add an `env` input, add the CodeDeploy canary trigger step.
5. Provision the synthetic test household + set `SYNTHETIC_HOUSEHOLD_ID` (T44).
6. Implement the `ask smapi simulate-skill` voice-flow check in `FoodManager.SmokeTest` (T41).
7. Run Flutter `integration_test/` on the emulator against the dev backend (T058).
8. Tick `tasks.md` as phases actually complete.

## 7. Proposed order of execution

1. Install Terraform/zip/jq; PATH-fix `sam`. **(§5 must be cleared first for anything past step 4.)**
2. Refactor Terraform for env-parameterization; SAM template + fixtures; `sam local invoke` (T039).
3. Flutter `integration_test/` on emulator (T058).
4. Bootstrap TF remote state.
5. `terraform apply` **dev** → deploy code → smoke-test dev → run integration tests against dev.
6. Google redirect URI (dev) — §3.1. Alexa dev endpoint — §3.4. Prove the full dev flow.
7. Prep prod: `prod.tfvars`, workflow placeholders, secrets → Secrets Manager.
8. **[GATE]** `terraform apply` **prod** (non-destructive; runs alongside Azure).
9. **[GATE]** prod data migration — dry-run, then live.
10. Google redirect URI (prod), Alexa endpoint → prod Lambda, deploy + canary.
11. Smoke-verify prod healthy.
12. **[GATE]** delete Azure RG `rg-foodmanager-prod-uksouth`.
13. Cut the Flutter release (`--dart-define=API_BASE_URL=<prod API GW>`); you upload to Play.
14. Retire Azure-era deploy scripts (T053); measure billing (T052).
