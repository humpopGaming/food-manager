# Play Store release — status & maintainer checklist

_Last updated 2026-09-07 by the publish agent._

> The open items below are now tracked in `/RELEASE-CHECKLIST.md` (repo root), the single
> pre-release list. Update that file, not this one.

## DONE (agent)

| Step | Result |
|------|--------|
| Version mismatch fix | `pubspec.yaml` -> `0.1.010+5` (commit `f77eedb`), stale tag `v0.1.010+5` deleted + re-pushed at `f77eedb` |
| `API_BASE_URL` repo variable | set to `https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com` (was relying on the workflow fallback) |
| Release pipeline | run `34163941901` **green** — `flutter test` passed, signed AAB built with the prod API URL baked in |
| GitHub Release | `v0.1.010+5` published with `app-release.aab` attached |
| Play upload | AAB uploaded to the **internal** track as a **draft** (edit `12828892990450830445`), package `com.humpopgaming.foodmanager` |
| Privacy policy URL | store listing + `deploy/alexa/deploy-skill.ps1` moved off Azure / the non-resolving `www.humpop.co.uk` to `https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com/privacy-policy.html` (API serves it from `wwwroot`, verified 200, survives the Azure decommission) — commit `4ba5865` |
| Backend health | prod `/health` 200; smoke Lambda ran 21:53 UTC clean (health-only — see note 1) |

## BLOCKED ON MAINTAINER

Everything below needs either a voice device, a signed-in browser, or an irreversible cloud
delete — the agent cannot do these on this machine.

### 1. Verify the Alexa path (5 min, no app install)

Say to an Echo or the Alexa app: **"Alexa, ask food manager to add milk"**

Then tell the agent — it will re-scan `ddb-foodmgr-core-prod-euw1` (baseline: **25 `ITEM#`
rows** as of 2026-09-07) and confirm a new `milk` item landed. If Alexa says "link your
account", the token migration regressed — stop and investigate `DynamoDbAlexaOAuthTokenRepository`.

### 2. Play Console — production listing (browser)

Open Play Console -> Food Manager. Copy from `deploy/store-listing/`:

- **Main store listing**: short + full description from `descriptions.md`; `icon-512.png`,
  `feature-graphic-1024x500.png`, `screenshot-1-*.png`, `screenshot-2-*.png`
  (2 phone screenshots is Google's minimum — add more later if you have them).
- **Privacy policy**: `https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com/privacy-policy.html`
- **App content**:
  - Content rating questionnaire (utility app, no objectionable content -> Everyone / PEGI 3)
  - Target audience: not directed at children (13+)
  - Data safety: use `deploy/store-listing/data_safety_export.csv` (App interactions +
    Diagnostics collected, not shared, not linked to identity, analytics opt-out in Settings;
    no advertising ID; no list/item/PII collection)
  - Ads: **No ads**
  - App access: the shopping list works with no login; Alexa linking needs a Google account —
    provide reviewers a test Google account **only if** they can't review without it.
  - Government app: No

### 3. Promote internal -> production

Either promote the draft in the console (Testing -> Internal -> promote release ->
Production), or change `.github/workflows/release-flutter.yml` `tracks: internal` ->
`production` / `status: draft` -> `completed` and re-tag. **First production submission goes
through Google review (hours to a few days).**

### 4. Post-release checks (after Google approves)

- Install prod app from the Play Store on your phone, Google sign-in, confirm household sync
  + the Alexa connect flow against prod.
- Watch `/aws/lambda/lambda-foodmgr-api-prod-euw1` for errors; smoke Lambda stays green.

### 5. GATE — decommission Azure (irreversible; a day+ after prod is live & stable)

```powershell
az group delete -n rg-foodmanager-prod-uksouth --yes
az group delete -n ai_appi-foodmanager-prod-uksouth_8354a6b7-9224-47d1-bc66-a2736ed54d8a_managed --yes
```

Then:
- Remove the Azure redirect URI from the Google OAuth client (project "food-manager").
- Delete repo secrets `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` (still present).

## Notes / follow-ups

1. **Smoke test is health-endpoint-only** — `SYNTHETIC_HOUSEHOLD_ID` isn't configured, so the
   DynamoDB data-path assertion is skipped. Optional hardening: provision a synthetic household
   and set that Lambda env var.
2. T060 dead-code deletion PR (`ICorrectionService` / `SqliteCorrectionService` /
   `CategoryCorrection` in `FoodManager.Shared`).
3. ~1 week out: AWS Cost Explorer vs the last Azure bill -> record in
   `docs/designs/2026-09-05-aws-architecture-redesign.md`.
4. Firebase `google-services.json` still not supplied — analytics is inert in the shipped
   build (guarded in `main.dart`). Backlog.
