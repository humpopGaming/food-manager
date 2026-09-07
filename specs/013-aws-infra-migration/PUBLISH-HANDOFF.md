# Handoff prompt — get Food Manager published to the Play Store

Copy everything below the line into a new agent session.

---

## Task

Take the Food Manager Android app through to a **live Play Store production release**, and
then decommission the old Azure backend. The AWS backend migration (spec 013) is already
**done and live in production** — do not redo it. There are zero real users; the maintainer
wants the full publish process done properly, not shortcuts.

## Current state (2026-09-07)

- **Branch `013-aws-infra-migration` is MERGED to `main`** (squash commit `b5052c1`, PR #27).
- **Prod backend is live on AWS and verified:**
  - API: `https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com` (Lambda + API Gateway + DynamoDB `ddb-foodmgr-core-prod-euw1`)
  - Production data already migrated (125 items: 7 households, 2 users, 70 categories, 25 items, 16 memberships, 3 Alexa tokens)
  - Live Alexa skill `amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4` repointed to the prod Lambda; account linking → prod API; manifest + interaction model SUCCEEDED
  - Verified: `/health` ok, DynamoDB read path, Alexa regression PASS, `/oauth/authorize` → 302 to Google with the prod callback
  - Dev env also exists: API `https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com`, dev skill `amzn1.ask.skill.b15064ad-3808-4646-bff1-c3d6f31d74a6`
- **Azure is still running** (`rg-foodmanager-prod-uksouth` / `app-foodmanager-prod-42pt3vaj7pm3u`). It gets no new Alexa/OAuth traffic but is still the backend for any app build currently installed. Delete it only AFTER the Play release is live and stable (step 6).
- **The release pipeline failed once already.** The maintainer pushed tag `v0.1.010+5` but
  `src/FoodManager.Flutter/pubspec.yaml` still says `version: 0.1.009+4`. `.github/workflows/release-flutter.yml`
  fails the build when the pushed tag ≠ `v<pubspec version>`. Fix: bump pubspec to `0.1.010+5`,
  commit to main, delete + re-push the tag.

## Read these first

- `specs/013-aws-infra-migration/RUNBOOK.md` — the migration runbook; "Remaining" section covers D7/D8
- `.github/workflows/release-flutter.yml` — the release pipeline (tag-triggered)
- `deploy/store-listing/` — screenshots, feature graphic, icon, `descriptions.md`, `data_safety_export.csv`
- Your persistent memory file `spec-013-aws-migration-execution.md` (loaded automatically) — full history
- `CLAUDE.md` — Definition of Done, commands

## Steps

### 1. Fix + run the release build

```powershell
# on main, up to date
# bump src/FoodManager.Flutter/pubspec.yaml:  version: 0.1.010+5
git add src/FoodManager.Flutter/pubspec.yaml
git commit -m "release: v0.1.010+5"
git push origin main
git push origin :refs/tags/v0.1.010+5   # delete the stale tag on origin
git tag -d v0.1.010+5
git tag v0.1.010+5
git push origin v0.1.010+5
```

The pipeline: `flutter test` → decode keystore from secrets → build signed AAB with
`--dart-define=API_BASE_URL=` from the `API_BASE_URL` repo *variable* (falls back to the AWS
prod URL — optionally `gh variable set API_BASE_URL --body https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com`
to make it explicit) → GitHub Release → upload to Play **internal** track as a **draft**.

Watch it: `gh run watch <id> --exit-status`. All the signing/Play secrets already exist
(`gh secret list`): `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`,
`ANDROID_STORE_PASSWORD`, `PLAY_STORE_SERVICE_ACCOUNT_JSON`.

### 2. Verify the Alexa path (no app install needed)

The maintainer says "Alexa, ask food manager to add milk" to an Echo or the Alexa app.
Then check it landed: scan `ddb-foodmgr-core-prod-euw1` for a new `ITEM#` under one of the
`HOUSEHOLD#` PKs (`aws dynamodb scan` works for the agent). If Alexa says "link your
account", the token migration failed — investigate `DynamoDbAlexaOAuthTokenRepository`
+ the GSI on the token hash.

### 3. Complete the Play Console for a production release

**This is browser work the maintainer does** (the agent on this machine cannot drive a
signed-in browser — Aside is macOS-only, headless has no session). Guide them through:
- Store listing (use `deploy/store-listing/descriptions.md` + the screenshots/graphics there)
- Content rating questionnaire
- Target audience & content
- Data safety form (`deploy/store-listing/data_safety_export.csv` has the answers)
- Privacy policy URL — **check this is hosted and reachable** (the Alexa skill manifest
  currently points privacy policy at `https://www.humpop.co.uk/food-manager/privacy-policy.html`
  — confirm that resolves; `deploy/alexa/deploy-skill.ps1` has a TODO on it)
- App access (if any part needs login credentials for Google's reviewers)

### 4. Promote to production

The workflow uploads to `internal` / `status: draft`. Either:
- (recommended) maintainer promotes the release in the Play Console: internal → closed →
  open → production, OR straight to a production release, or
- change `.github/workflows/release-flutter.yml`'s `tracks:` to `production` and `status:`
  to `completed` and re-tag — only after step 3 is done, or Google rejects it.

First production release goes through Google review (hours to a few days).

### 5. Post-release checks

- Install the production app on the maintainer's phone via the Play Store, sign in with
  Google, confirm household sync + the Alexa connect flow work against prod.
- Watch CloudWatch: `/aws/lambda/lambda-foodmgr-api-prod-euw1` for errors; the smoke Lambda
  (`lambda-foodmgr-smoke-prod-euw1`, runs every 15 min) should stay green.

### 6. GATE — decommission Azure (maintainer runs)

Only after the production release is live and stable for a day+:

```powershell
az group delete -n rg-foodmanager-prod-uksouth --yes
az group delete -n ai_appi-foodmanager-prod-uksouth_8354a6b7-9224-47d1-bc66-a2736ed54d8a_managed --yes
```

Then: remove the leftover Azure redirect URI from the Google OAuth client (project
"food-manager"), and delete the `AZURE_CLIENT_ID` / `AZURE_TENANT_ID` /
`AZURE_SUBSCRIPTION_ID` repo secrets.

### 7. Follow-ups (any time, separate PRs)

- Delete dead code: `ICorrectionService` / `SqliteCorrectionService` / `CategoryCorrection`
  in `FoodManager.Shared` (`TODOS.md` T060).
- After ~1 week: compare AWS Cost Explorer vs the last Azure bill; note it in
  `docs/designs/2026-09-05-aws-architecture-redesign.md`.
- Firebase analytics (`google-services.json`) — deferred backlog, see RUNBOOK.md.

## Environment notes (this Windows machine)

- **The Claude Code safety classifier blocks the agent from:** `aws`/`terraform` *mutating*
  commands, Alexa `ask smapi` mutations, reading `az webapp config appsettings list` *values*,
  and starting a browser to a real site. The maintainer runs those. The agent CAN: `git`,
  `gh`, `flutter build`/`test`, `dotnet`, `aws logs` / `aws dynamodb scan` / `aws lambda invoke`
  (read-only), reading files.
- PowerShell is **5.1** — scripts must be pure ASCII, must not name a param `$Args` (reserved),
  and must not let native-command stderr abort them (`$ErrorActionPreference='Continue'` +
  check `$LASTEXITCODE`). `az` prints a first-run banner to stdout — parse JSON from the first
  `[`/`{` line. `ask` CLI mangles `file://` on Windows — use `file:<path>`.
- `terraform` is at `C:\Users\atSim\bin\terraform.exe` (not on PATH). `sam` is at
  `%APPDATA%\Python\Python313\Scripts\sam.exe`. Docker Desktop must be running for the
  DynamoDB-Local contract tests.
- `aws` / `az` / `gh` / `ask` are all authenticated. AWS account `328996809020`.
