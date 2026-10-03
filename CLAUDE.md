# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Food Manager: a Flutter mobile app (`src/FoodManager.Flutter`, Android-only for v1) for a shopping list with on-device AI categorisation of items into user-defined categories. The original .NET MAUI client (`src/FoodManager.Mobile`) was removed in favor of this Flutter rewrite (`45f78f5`) — don't expect to find it. `FoodManager.Api` (ASP.NET) is the server for voice-assistant integrations and list sharing / cross-device sync; it runs on AWS (Lambda + API Gateway + DynamoDB) as of the spec 013 migration — see Architecture below and Constitution's local-first-by-default/opt-in-sync principle.

See `CONTEXT.md` for the project's ubiquitous language (Shopping List, Item, Category, Categorisation, Strike-through, Delete) — use these exact terms, and avoid the listed synonyms, in code, comments, and commit messages.

## Commands

.NET solution (`FoodManager.slnx`): `src/FoodManager.Api`, `src/FoodManager.Shared`, `src/FoodManager.AlexaLambda`, `src/FoodManager.SmokeTest`, `tests/FoodManager.Api.Tests`, and `tools/migrate-to-dynamodb`.

```powershell
dotnet restore FoodManager.slnx
dotnet build FoodManager.slnx -c Release
dotnet test FoodManager.slnx                                    # all tests
dotnet test tests/FoodManager.Api.Tests                          # one project
dotnet test tests/FoodManager.Api.Tests --filter "FullyQualifiedName~SomeTestClass"  # one class
```

Flutter app (`src/FoodManager.Flutter`) is a standard Flutter project with two build flavors: `dev` (package `com.humpopgaming.foodmanager.dev`, shows as "Food Manager DEV", food-manager-dev Firebase) and `prod` (release-only). Locally always use the dev flavor: `flutter run --flavor dev`, `flutter test --flavor dev integration_test/<suite>.dart`. Plain `flutter test` (unit/widget tests) needs no flavor. Firebase config lives in `android/app/src/dev|prod/google-services.json` (gitignored). `./deploy/test-all.ps1` runs every automated test.

Run on the Android emulator (`FoodManager_API35` AVD):
```powershell
./deploy/run.ps1             # boots emulator if needed, then builds/installs/launches the dev app against the local API
./deploy/deploy-flutter.ps1 -ApiBaseUrl <url>  # build + install + launch only; -ApiBaseUrl is required (no default). Phone: the dev API below. Emulator: run.ps1 passes https://10.0.2.2:5001
```

Feature Factory (spec 021, `.claude/skills/feature-factory/`, config `.claude/feature-factory.yml`): `/feature-factory <issue>` takes a GitHub "Feature idea" issue through research, spec, test-first code, the **full** `integration_test/` suite on the emulator against the branch's API run locally, reviews and a fix loop to a PR; after you merge, it reruns the full suite against the Deploy to Dev build and gives you the Promote to Prod command (it never runs it). `/feature-factory status` shows every feature in flight; `/feature-factory unlock` frees the emulator lock. Its helper CLI is `ff/` (`dart test` there).

Bug pipeline (spec 022, two skills sharing Feature Factory's engine, not duplicating it): `/bug-triage <issue>` investigates a plain bug issue (code-read first, emulator only if needed), posts a root-cause/repro comment, and labels it `factory:bug-triaged`. The maintainer reviews the comment and approves by swapping that label for `factory:bug-approved` by hand — a GitHub label is the gate, not a chat confirmation. `/bug-factory <issue>` then requires that label, calls `ff begin --issue <issue> --bug` (`RunKind.bug`, same `ff` CLI as Feature Factory — see `run_state.dart`'s `RunKind` doc comment for how `bug` differs from the pre-existing `fix` kind used for main-regression auto-remediation), which starts the run at the **code** stage with no research/spec stage (the triage comment already has the root cause) and otherwise runs the exact same code→verify→review→fix→pr→release pipeline, stage prompts, hard rules and PR template as Feature Factory — except the review stage skips the UX/accessibility reviewer for a `bug`/`fix` run (`stages/5-review.md`): no spec or design-doc scope of its own, so a dedicated UX pass was unnecessary overhead for ordinary bug fixes.

**Dev and prod are always separate — never point dev work at production.** No debug/dev build, script, test, or "quick fix" may target the prod API (`imdefmjo6a…`), its data, or its accounts — not even to "just check" whether a bug is server-side. Reading/inspecting prod is fine; pointing a dev build or dev tooling at it is not, and it is never an acceptable fix for a dev-environment problem. When a dev build can't reach a server, fix the dev setup (the dev API is `https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com`, deployed by the "Deploy to Dev" workflow) and make sure the failure is visible in dev logs; do not suggest `-ApiBaseUrl <prod>`. Note `10.0.2.2` only exists inside the emulator, so a phone build with no `API_BASE_URL` fails every server call (share/invite, Alexa link, sync) with a misleading "check your connection".

## Release process

The API and the app always move together: one commit, one build number, dev first, then prod.

1. **Merge a PR to `main`.** The **Tests** workflow ran on the PR (.NET tests, `flutter analyze`, `flutter test`). There is no branch protection on this plan, so a red PR can still merge — step 2 re-runs the tests and stops there if they fail.
2. **Deploy to Dev runs automatically.** Tests → API to dev AWS → smoke test → "Food Manager DEV" uploaded to its Play internal testing track. Build number = 100 + the run number. Docs-only changes (`*.md`, `specs/`, `docs/`) don't trigger it.
3. **Test on your phone.** Update Food Manager DEV from Play; Settings shows "Version … (Build N)". Run the `integration_test/` emulator suites against that commit.
4. **Run Promote to Prod** (Actions tab) with build N, ticking that the emulator suites passed. It refuses unless dev is running exactly build N, then deploys that commit's API to prod, uploads the prod app to the prod listing's internal track, and creates GitHub Release `v<version>+<N>`.
5. **Publish to users:** run **Play Store: Update Listing or Publish to Production** (or promote in the Play Console).

No manual version bump: the build number comes from the pipeline. Edit `pubspec.yaml`'s version name (e.g. `0.2.0`) only when you want the user-visible version to change.

Other workflows: **Deploy Alexa Skill** (manual, skill config in `src/FoodManager.Alexa/skill-package/`, also `deploy/alexa/deploy-skill.ps1`), **Report Deployment Status** (daily, writes `docs/DEPLOYMENTS.md`). **Deploy stage** holds the steps shared by Deploy to Dev and Promote to Prod.

AWS access is OIDC only: `role-foodmgr-deploy-<env>` trusts only jobs in the `api-<env>`/`alexa-<env>` GitHub environments and runs on `main`. `deploy/aws/deploy-code.ps1 -Env dev` deploys the API to dev with your own AWS creds for quick iteration; it cannot target prod. Infra is Terraform in `infra/`, applied by hand (`terraform init -backend-config=backend-<env>.hcl`; `terraform apply -var-file=<env>.tfvars`). `infra/scripts/` holds the one-off bootstrap + secret-push helpers.

Secrets the pipeline uses: `ANDROID_KEYSTORE_BASE64`/`ANDROID_KEY_ALIAS`/`ANDROID_KEY_PASSWORD`/`ANDROID_STORE_PASSWORD` (upload key, shared by both listings), `GOOGLE_SERVICES_JSON_DEV_BASE64`/`GOOGLE_SERVICES_JSON_BASE64` (dev/prod Firebase), `PLAY_STORE_SERVICE_ACCOUNT_JSON`.

## Pre-release checklist — one file, `RELEASE-CHECKLIST.md`

**Every pre-release item lives in `RELEASE-CHECKLIST.md` at the repo root, and nowhere else.** When a new item comes up (review finding, Play policy, a bug that must be fixed before release), add it to that file in the same change — do not park it only in a spec, `PLAY-RELEASE-STATUS.md`, or a chat reply. When the user asks what is left before release, read that file first and report from it, marking anything you have not re-verified.

## Definition of done — before a change is called PR-ready

(The same items appear in `RELEASE-CHECKLIST.md` §1; keep the two in step.)

1. `dotnet test FoodManager.slnx` and `flutter test` must pass. If the change touches `.claude/skills/feature-factory/ff/`, `dart test` there must pass too.
2. If the change touches the categorisation pipeline, the Alexa/voice path, sync, or the Alexa connect flow, the relevant `integration_test/` suites MUST be run on the `FoodManager_API35` emulator (and, for the connect flow, verified against the real Alexa app on a connected device).
3. If you CANNOT run the emulator / device suites in your environment, do NOT call the work PR-ready — state explicitly, in both your summary to the user and the PR description, exactly which suites were not run and why, so a human runs them before merge.
4. CI does not run the emulator suites — a green Tests run is NOT sufficient.

## Architecture

- **`src/FoodManager.Flutter`** — the app. `lib/pages` holds screen widgets (UI/widget state only); domain logic and persistence live in `lib/services` (`ShoppingListRepository`, `CategoryRepository`, `CorrectionService`, `AiCategorizationService`, `CategoryMatcher`, `SeedDictionary`, `SettingsService`, `OnboardingMilestoneTracker`, `CategorisationOutcomeTracker` — the latter two spec 018, firing the `onboarding_milestone`/`categorisation_outcome`/`item_added`/`add_abandoned` analytics events), wired through a single constructor-built `AppServices` bundle in `main.dart` — deliberately no state-management package or DI framework. Categorisation runs on-device via ONNX Runtime (`services/embedder.dart`, an int8-quantized model — see `tools/categorization/`) against `assets/model/model.onnx`; no network dependency in the shopping-list path. `AiCategorizationService` assembles a weighted k-NN pool (`category_matcher.dart`) from three sources — the user's own corrections (weight 1.0), a shipped seed grocery dictionary (`assets/data/seed_embeddings.json`, weight 0.7), and category names (weight 0.5) — and `AppServices` accepts a test-only `embedder` override so widget tests that don't exercise AI suggestion quality skip the real ONNX isolate. Navigation today is a 4-tab bottom `NavigationBar` + `IndexedStack` (`RootShellPage`, `main.dart`'s `home:` — spec 014 T-SL-17, added 2026-09-14): List (`ListsHomePage`) / Fridge / Recipes / Settings, no named routes. Fridge/Recipes (`lib/pages/fridge_page.dart`/`recipes_page.dart`) are "Coming soon" placeholder tabs only — no fridge/recipe feature exists yet. No nested per-tab `Navigator`s: each tab's root page still pushes onto the app's single `Navigator` (e.g. `ListsHomePage` → `ShoppingListPage`), which covers the shell (bar included) full-screen and reveals it again, same tab still selected, on pop. `Settings` is the same `SettingsPage` also reachable via a list's List Options sheet — both entry points show the same widget. Storage is JSON files under the app documents directory (`json_store.dart`) for the shopping list/categories/corrections — no SQLite on this side. Tests live in `test/`, mirroring `lib/`; the accuracy/parity/latency gates for the categorisation pipeline live in `integration_test/` and require the `FoodManager_API35` emulator — they do not run in CI (see below).
- **`tools/categorization/`** (Python, gitignored `.venv/`) — one-time, non-shipping tooling for the on-device categorisation model: converts/quantizes `assets/model/model.onnx`, generates `assets/data/seed_embeddings.json` from `seed_grocery_items.json`, and produces the Python↔Dart tokenizer parity fixture consumed by `integration_test/embedder_parity_test.dart`. See `tools/categorization/README.md` for the mandatory order of operations — editing the seed dictionary or the model requires regenerating and committing the derived assets in the same commit.
- **`src/FoodManager.Shared`** (.NET) — models (`ShoppingItem`, `Category`, `CategoryCorrection`) and services consumed only by `FoodManager.Api` now that the MAUI client is gone: `IShoppingListService`, `ICategoryService`, `IAiCategorizationService`/`EmbeddingCategorizationService`, `ICorrectionService`/`SqliteCorrectionService`, `UndoDeleteService`. The Flutter client independently reimplements this same domain in Dart rather than sharing code across the language boundary.
- **`src/FoodManager.Api`** — ASP.NET server, for voice-assistant integrations (`Controllers/AlexaController.cs`, `Controllers/GoogleController.cs`), the Alexa account-linking OAuth flow (`Controllers/OAuthController.cs`), and household sharing/sync. Not used by the local-only shopping list flow. Repository interfaces (`IShoppingListRepository`/`ICategoryRepository`/etc.) have two implementation sets selected by the `Storage:Backend` config setting: `Json*`/`Sqlite*` (default for local dev) and `DynamoDb*` (**production**, spec 013). `AlexaController` operates against a single per-Alexa-account-designated household, not a global list — see spec 007/012. Shared-list sync is poll-based, not push: the client calls `GET /households/{id}/items` (`HouseholdItemsController.GetItems`) on page open, a 30s timer, app resume, and pull-to-refresh (`ShoppingListPage._syncWithServer`/`AppServices.syncListWithServer`) rather than listening for a live push. A SignalR `Hubs/ShoppingHub.cs` (and the client's `shopping_hub_client.dart`) existed for this earlier but was removed 2026-09-30 — it could never actually connect against the AWS Lambda + HTTP API Gateway backend (no WebSocket-capable API Gateway exists), so no client ever received an update through it; an item added by Alexa (or another device) simply never appeared until the affected user found this and diagnosed it. Don't reintroduce a hub/WebSocket push without first standing up an API Gateway WebSocket API + connection-tracking table — HTTP API + Lambda cannot host one.
- **AWS migration (spec 013 — LIVE as of 2026-09-07)** — `FoodManager.Api` runs on AWS Lambda (behind API Gateway HTTP API, via `Amazon.Lambda.AspNetCoreServer.Hosting` on the `provided.al2023` custom runtime, self-contained + `InvariantGlobalization`), storage on a single DynamoDB table (`ddb-foodmgr-core-prod-euw1`), OAuth client secrets in AWS Secrets Manager (folded into config by `Services/AwsSecretsConfiguration.cs`). A thin `src/FoodManager.AlexaLambda` (own bootstrap, Newtonsoft Lambda serializer for Alexa.NET, no ASP.NET Core host) serves the Alexa skill on a direct Lambda-ARN endpoint. `src/FoodManager.SmokeTest` is an EventBridge-scheduled post-deploy health check. Prod API: `https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com`. Terraform in `infra/` (env-parameterized: `dev.tfvars`/`prod.tfvars`, `backend-<env>.hcl`); naming in `NAMING.md`; ordered history + any remaining steps in `specs/013-aws-infra-migration/RUNBOOK.md`. `enable_canary_deploy=false` — CodeDeploy is not activated on the account, so deploys move the `live` alias directly; the smoke Lambda + CloudWatch alarms are the safety net.
- Storage: the Flutter client persists shopping items/categories/corrections as JSON files under the app documents directory (`json_store.dart`) — local-first, no SQLite. The server persists to DynamoDB in production. `ICorrectionService`/`SqliteCorrectionService`/`CategoryCorrection` in `FoodManager.Shared` are dead server-side code (never registered or called) — tracked in `TODOS.md` for a follow-up deletion PR, not migrated.
- **`tools/migrate-to-dynamodb/`** — one-shot ETL used for the spec 013 production data migration (already run). Kept for reference; not part of a normal build path.
- **Alexa Connect Experience (spec 012, revised 2026-09-04)** — a single **guided, in-app-only** connect journey: no launch of the Alexa app at all (Amazon App-to-App "one-tap" was removed 2026-09-01; the `alexa://`/web hand-off was removed 2026-09-04 — see spec.md "Revision 2026-09-04"). Flow: "Connect to Alexa" → one instructions screen (enable the "Food Manager" skill yourself in the Alexa app, sign in there with the same Google account you use here) → "Check connection" → the app ensures an in-app Google sign-in (silent when already signed in), then polls `POST /link-status/poll` **by Google identity** (with the originating list id + device id so an owned list auto-designates). Linked → connected + session token minted; still not linked (or the poll/sign-in fails) → pushes straight into `AlexaTroubleshootingPage`, which offers its own **"Try again"** (re-runs the same check; success pops the page to reveal the connected state underneath) rather than an inline "didn't finish" screen. Client services in `lib/services`: `AlexaConnectionService` (the single `ValueNotifier<VoiceLinkStatus?>` every Alexa-showing view listens to + the connect-flow state machine: `idle → confirming → succeeded|failed`; `hydrate()`/`refresh()`/`maybeRefresh()`/`markSignedOut()`; `beginConnect()`/`confirmLink()`/`abandonFlow()`; designation orchestration), `SessionTokenStore` (`flutter_secure_storage`-backed, long-lived app session token only — never `JsonStore`), `AnalyticsService` (Firebase Analytics/GA4 behind an injectable `AnalyticsSink`, consent gate, ~8-event connect funnel, no PII, no `setUserId`), `VoiceLinkStatusStore` (`JsonStore`-backed last-known-status cache; `hydrate()` seeds `status` before the first frame — no "Couldn't refresh / Retry" row in the Lists Home drawer), `ConnectivityService` (`connectivity_plus` behind an injectable `ConnectivityProbe` seam — never reached under `flutter test` — `ValueNotifier<bool> isOffline` drives an `Icons.cloud_off` glyph + muted "No network connection" caption, and re-checks Alexa status on every offline→online transition; **supersedes spec 009's manual-retry-only posture**). All are test-overridable params on `AppServices`. Server: `LinkStatusController` — `POST /link-status/poll` by-identity mode mints an opaque **app session token** (honoured by `UserAccountsController` as `Authorization: Bearer` alongside the `googleIdToken` path) and applies originating-list designation. `AppSessionToken` store (SQLite or DynamoDB, per `Storage:Backend` — see spec 013) keyed by hashed bearer → `UserAccountId` + optional `DeviceId`, no expiry, revoked only on sign-out; issuing a new token for a `(UserAccountId, DeviceId)` pair that already has a live one revokes the old one first, so repeated polling from the same device doesn't accumulate orphaned live tokens). The nonce/PKCE machinery — `GET /alexa/linked`, the nonce branch of the poll, the `ConnectAttempt` table, `OAuthController.ConnectNonce` — was dead code the client no longer called, and has been deleted (spec 013 AWS migration, decision 3): `LinkStatusController` now only serves the by-identity poll. Flutter deps: `flutter_secure_storage`, `firebase_core`, `firebase_analytics`, `connectivity_plus` (`url_launcher` dropped 2026-09-04 along with the removed hand-off). Firebase needs `android/app/google-services.json` (maintainer-supplied) — `main.dart` guards `Firebase.initializeApp` so tests/debug builds run without it.
all code added must allow for slow connection or no connection and fail gracefully, with a message where necessary to help a user understand and a background graceful fail where the user would not need to care

## Error reporting

Every error must be capturable, without exposing user data. Client: `ErrorReportingService` captures unhandled errors (Flutter, platform, main-isolate errors) and, via `ErrorReporter` callbacks injected into services, errors that are caught and handled (`report(error, stack, 'area.action')`) — any new `catch` that swallows a non-connectivity error should report it. Connectivity failures (`SocketException`/`TimeoutException`) are deliberately not reported. Reports are sanitised/size-capped, deduped, follow the analytics consent toggle, queue in the outbox (`client-error` records only — the outbox is shared with household sync) and flush to `POST /events`. Server: `CloudWatchLogEventSink` writes each event as a `logged-event origin=client|server {json}` log line; `infra/monitoring.tf` metric-filters those lines and alarms (server errors page, client reports alarm on a spike) alongside API Gateway 5xx and Lambda `Errors` alarms. The Alexa Lambda logs failures in the same shape.

## Constitution (`.specify/memory/constitution.md`)

This repo follows a spec-driven workflow (spec-kit: `.specify/`, `specs/00N-*/{spec,plan,tasks}.md`). Non-negotiable project rules, enforced in review (v2.0.0):
- **Flutter, Android-first**: `FoodManager.Api` coordinates, it doesn't duplicate the client.
- **Repository/service separation**: pages bind only, domain logic and persistence live in `lib/services`; no state-management/DI package without a concrete need.
- **Test-first**: tests before implementation, red-green-refactor.
- **Local-first by default, opt-in server sync**: a list is local-only and network-free until its owner explicitly shares it; only then does the server become authoritative for that list. Categorisation always stays on-device regardless.
- **YAGNI**: no dependencies or abstractions without a present, concrete need.

When starting a new feature, follow the existing `specs/00N-feature-name/` pattern (spec.md → plan.md → tasks.md) rather than inventing a different structure.

## Workflow: one spec per branch

- **One spec per branch/worktree, never mixed.** Each `specs/00N-feature-name/` gets its own git worktree and branch (via `/new-feature`, or created by Feature Factory for its own runs), isolated from any other spec's in-flight work. Don't pick up work for a different spec on a branch that already has another spec's changes in progress — finish or park the current one (commit/push what's done, or explicitly agree with the user to switch) before starting another.
- **Commit logical units as you go, don't batch into one giant end-of-task commit.** Each meaningful, self-contained chunk of work (a task from `tasks.md`, a fix, a red-green-refactor cycle) gets its own commit with a message describing that chunk.
- **Push after each commit, automatically, no need to ask first.** This is standing authorization for routine `git push` on the current feature branch as part of this workflow — it does not extend to force-push, pushing to `main` directly, or anything else destructive, which still need explicit confirmation per the usual safety rules.

## Design System

Always read `DESIGN.md` before making any visual or UI decisions. All font choices, colours, spacing, radii, and aesthetic direction are defined there — it is the source of truth and **supersedes** the `Food Manager.dc.html` Claude Design prototype (project `766524e8-…`) that `lib/design/tokens/*` were originally traced from. The token *architecture* (`FmColorScheme`, `FmDensity`, the `lib/design/` component library + widgetbook) stays; the values are being re-tuned to `DESIGN.md` (spec 014 / MVP polish). Do not deviate from `DESIGN.md` without explicit user approval. In QA / review mode, flag any code that doesn't match it.

## Skill routing

When the user's request matches an available skill, invoke it via the Skill tool. When in doubt, invoke the skill.

Key routing rules:
- Product ideas/brainstorming → invoke /office-hours
- Strategy/scope → invoke /plan-ceo-review
- Architecture → invoke /plan-eng-review
- Design system/plan review → invoke /design-consultation or /plan-design-review
- Full review pipeline → invoke /autoplan
- Bugs/errors → invoke /investigate
- QA/testing site behavior → invoke /qa or /qa-only
- Code review/diff check → invoke /review
- Visual polish → invoke /design-review
- Ship/deploy/PR → invoke /ship or /land-and-deploy
- Save progress → invoke /context-save
- Resume context → invoke /context-restore
- Author a backlog-ready spec/issue → invoke /spec

