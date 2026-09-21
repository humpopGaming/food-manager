# Pre-release checklist

**The single home for everything to verify before a release.** When a new pre-release
item comes up (in a review, a bug, a Play policy change), add it here, not in a spec,
a status file or a chat. When asked "what's left before release?", read this file.

Status key: `[ ]` open, `[x]` done. "Unverified" means carried over from an older
document and not re-checked. Confirm before ticking or removing.

_Consolidated 2026-09-20 from CLAUDE.md (Definition of done),
`specs/013-aws-infra-migration/PLAY-RELEASE-STATUS.md` (2026-09-07),
`specs/PROGRAM-mvp-testability.md` (2026-09-10) and the 2026-09-20 device session._

## 1. Definition of done (every release)

- [ ] `dotnet test FoodManager.slnx` passes
- [ ] `flutter test` passes
- [ ] If the change touches categorisation, the Alexa/voice path, sync, or the Alexa connect flow: the relevant `integration_test/` suites were run on the `FoodManager_API35` emulator
- [ ] If the change touches the Alexa connect flow: verified against the real Alexa app on a connected device
- [ ] Anything that could not be run is named explicitly (which suites, why) in the summary and PR description. Do not call the work PR-ready otherwise
- [ ] A green PR check is not treated as sufficient (CI does not run Flutter or the emulator suites)

## 2. Before inviting testers (MVP program order)

- [ ] 015 Shopping-list interaction: category reorder reflects on the list, category dropdown in the edit sheet, quantity at add-time
- [ ] 016 Sharing completion: share from the list menu (owner-only), collaborators sheet with real data, invite TTL cleanup. Share/invite generation confirmed working on a phone against the **dev** API (2026-09-20: works, code generated)
- [ ] 017 Alexa voice path: "Alexa, ask Food Manager to add milk" lands on the Food Manager list, not Amazon's native list (spec 017 candidate causes: interaction model not deployed to live, wrong Lambda ARN, prod AlexaLambda erroring, skill still in Development stage)
- [ ] 018-minimal: server error events persist. CloudWatch sink live (no silent `NoOp` sink), client `POST /events` errors visible, plus the four priority analytics events. Code is written (2026-09-20) and **verified in dev** (client report reached CloudWatch, `ClientErrorEvents` metric counted, alarms OK). Prod rollout still open, in this order:
  - [ ] Work on its own branch (not the spec 014 branch), tests green, PR merged or pushed for the workflow
  - [ ] Prod Terraform: `terraform init -reconfigure "-backend-config=backend-prod.hcl"`, import the 3 prod log groups (`terraform import "-var-file=prod.tfvars" aws_cloudwatch_log_group.<api|alexa|smoke> /aws/lambda/lambda-foodmgr-<api|alexa|smoke>-prod-euw1`), plan (review: no destroys, no DynamoDB/Lambda code/alias changes), apply the saved plan
  - [ ] Prod SNS alert subscription confirmed (dev's was not confirmed until the Terraform apply recreated it) and all `cw-alarm-foodmgr-*-prod` alarms read OK
  - [ ] Before the code deploy: prod API Lambda has `DYNAMODB_TABLE_NAME` and `Storage__DynamoDbTableName`, Alexa Lambda has `DYNAMODB_TABLE_NAME` (the prod-table fallback was removed, so a missing variable now fails at startup)
  - [ ] Deploy through the pipeline (`deploy-aws.yml`, `env=prod`, `canary=false`), smoke check green
  - [ ] Prod check: a test `POST /events` shows as a `logged-event origin=client` line and a `ClientErrorEvents` datapoint; no more `ApplicationInsights` warning in the prod API log
  - [ ] Client 401-while-signed-out false alarm fix (`alexa.refresh_status`) shipped in the release build
- [ ] 014 P1 polish items
- [ ] Firebase `android/app/google-services.json` supplied. Without it analytics is inert in the shipped build, which defeats the tester signal (was listed as backlog, treat as blocker for testers)

## 3. Android build and Play policy

- [ ] **16 KB page-size alignment — CONFIRMED FAILING 2026-09-21.** The app targets SDK 36 and Play requires 16 KB alignment for Android 15+ targets. All four ABIs of the committed `libonnxruntime.so` have ELF LOAD `p_align` 0x1000 (4 KB); arm64-v8a and x86_64 are the ones that matter. Play will reject the upload. Fix: swap in an onnxruntime Android build linked with 16 KB alignment (recent Microsoft onnxruntime-android releases), then re-run the categorisation integration suites. Original note: `libonnxruntime.so` (committed prebuilt in `src/FoodManager.Flutter/third_party/onnxruntime/android/src/main/jniLibs/`) failed the check on a debug build (2026-09-20). Check a **release** AAB to see which libraries really fail. Replace with an aligned build if `libonnxruntime.so` still fails. Confirm Play's current requirement for the target SDK (believed enforced for Android 15+ targets, unverified)
- [ ] **Play policy audit 2026-09-21 — blockers found in code:**
  - [ ] **Account deletion (User Data policy).** The app creates an account (Google sign-in) but the only in-app action is "Disconnect Alexa"; full deletion is by email (`data-deletion.html`). Play requires an in-app way to start account deletion plus the web link. Needs a server endpoint (e.g. `DELETE /users/me`: user account, Alexa link, session tokens, owned shared households) and a Settings row. Own spec/branch, test-first
  - [ ] **In-app privacy policy link.** Settings has no Privacy Policy row (`settings_page.dart` `_aboutCard` comment says none existed; the URL now does). Needs a way to open a URL (`url_launcher` was dropped 2026-09-04, re-adding needs sign-off under YAGNI)
  - [ ] **Analytics disclosure before collection.** Firebase Analytics is on by default with only a Settings toggle; confirm that is acceptable for the target regions (UK/EU consent expectations) or add a first-run notice
  - [ ] Data safety form: `docs/google-play/data_safety_export.csv` corrected 2026-09-21 (encrypted in transit true, App interactions added, diagnostics purposes Analytics/App functionality and optional, device ID not ephemeral) and copied to `deploy/store-listing/`. **Re-import into Play Console** and re-check against what Firebase actually collects
  - [ ] Privacy policy (`wwwroot/privacy-policy.html`) updated 2026-09-21 to disclose Firebase Analytics, the opt-out and 30-day error-report retention. **Deploy the API** so the live URL matches; the "30 days" matches the `log_retention_days` default, re-check if prod overrides it
- [ ] Release build points at the **prod** API only via the release pipeline (`release-flutter.yml` / `deploy-all.ps1`, `API_BASE_URL` named explicitly). Dev/debug builds never point at prod
- [ ] `pubspec.yaml` `version:` bumped. It is the single source of truth for the release tag

## 4. Play Console (browser, maintainer-run) — unverified since 2026-09-07

- [ ] Main store listing from `deploy/store-listing/` (descriptions, icon, feature graphic, 2+ phone screenshots)
- [ ] Privacy policy URL set
- [ ] App content: content rating, target audience (not for children), data safety (`data_safety_export.csv`), ads (none), app access, government app (no)
- [ ] Promote the internal draft to production (console, or change `release-flutter.yml` `tracks`/`status` and re-tag). First production submission goes through Google review

## 5. Post-release

- [ ] Install the prod app from the Play Store on a phone: Google sign-in, household sync, Alexa connect flow against prod
- [ ] Watch `/aws/lambda/lambda-foodmgr-api-prod-euw1` for errors. Smoke Lambda stays green
- [ ] Review real client reports (CloudWatch Logs Insights on the API log group: `filter @message like /origin=client/`) for new false alarms or missing context, and tune what the client reports. Offline/timeout errors are deliberately not reported (accepted 2026-09-20; optional aggregate counter later)
- [ ] Alexa: re-scan `ddb-foodmgr-core-prod-euw1` after "add milk" and confirm a new item landed (2026-09-07 baseline: 25 `ITEM#` rows)

## 6. Gated / later (not blocking a release)

- [ ] Decommission Azure (irreversible, wait until prod has been stable for a day or more): delete the resource groups, remove the Azure redirect URI from the Google OAuth client, delete the `AZURE_*` repo secrets
- [ ] Smoke test is health-only until a synthetic household is created and its id set in the `synthetic_household_id` Terraform variable (per env)
- [ ] Terraform is applied by hand (the deploy workflow only ships Lambda code): add a plan-on-PR / apply-on-dispatch workflow per env so infra changes stop being manual and environments can't drift
- [ ] Tighten the GitHub OIDC deploy-role trust policy (`infra/iam.tf`): it allows `repo:humpopGaming/food-manager:*`, so any branch or PR workflow can assume the prod deploy role. Restrict to the environment/branch subjects
- [ ] Dev and prod share one Google OAuth client and (for dev) secrets seeded from prod's Azure config: consider separate dev credentials
- [ ] Analytics disclosure copy and Settings toggle text should name crash diagnostics (spec 018 FR-011); error reports follow the analytics toggle
- [ ] Spec 018 remainder: DynamoDB error table with dedup signature rows; native (non-Dart) crash capture via Crashlytics (needs `google-services.json`)
- [ ] Delete or retire the Azure-reading scripts (`infra/scripts/push-secrets.*`, `download-prod-data.ps1`, `tools/migrate-to-dynamodb`) once no longer needed, and scrub Azure mentions from `docs/designs/2026-09-05-aws-architecture-redesign.md` and the specs
- [ ] Add Flutter to `pr-check.yml` (part of spec 019)
- [ ] Cost check about one week after cutover (AWS Cost Explorer vs the last Azure bill)
