# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Food Manager: a Flutter mobile app (`src/FoodManager.Flutter`, Android-only for v1) for a shopping list with on-device AI categorisation of items into user-defined categories. The original .NET MAUI client (`src/FoodManager.Mobile`) was removed in favor of this Flutter rewrite (`45f78f5`) — don't expect to find it. `FoodManager.Api` (ASP.NET) remains as a server, currently for voice-assistant integrations, with list sharing and cross-device sync as active roadmap items (see Constitution's local-first-by-default/opt-in-sync principle below).

See `CONTEXT.md` for the project's ubiquitous language (Shopping List, Item, Category, Categorisation, Strike-through, Delete) — use these exact terms, and avoid the listed synonyms, in code, comments, and commit messages.

## Commands

.NET solution (`FoodManager.slnx`) now covers only `src/FoodManager.Api`, `src/FoodManager.Shared`, and `tests/FoodManager.Api.Tests`.

```powershell
dotnet restore FoodManager.slnx
dotnet build FoodManager.slnx -c Release
dotnet test FoodManager.slnx                                    # all tests
dotnet test tests/FoodManager.Api.Tests                          # one project
dotnet test tests/FoodManager.Api.Tests --filter "FullyQualifiedName~SomeTestClass"  # one class
```

Flutter app (`src/FoodManager.Flutter`) is a standard Flutter project — `flutter pub get`, `flutter test`, `flutter run` from that directory.

Run on the Android emulator (`FoodManager_API35` AVD):
```powershell
./deploy/run.ps1             # boots emulator if needed, then builds/installs/launches the Flutter app
./deploy/deploy-flutter.ps1  # build + install + launch only, assumes emulator already running
```

Release: `./deploy/deploy-all.ps1` runs `dotnet test`/`flutter test`, and on success deploys `FoodManager.Api` to Azure (`deploy/deploy-api.ps1`) and builds the signed Flutter release AAB (`build/app/outputs/bundle/release/app-release.aab`, requires `src/FoodManager.Flutter/android/key.properties`, gitignored). Play Store upload itself is still manual via the Play Console — not automated. `-SkipApiDeploy` / `-SkipFlutterBuild` run just one half.

CI (`.github/workflows/pr-check.yml`) on PRs builds/tests only `tests/FoodManager.Api.Tests` on `ubuntu-latest` — Flutter is not yet wired into that PR check, treat it as a known gap. `.github/workflows/release-flutter.yml` runs on pushed `v*` tags (or manual `workflow_dispatch`): the release tag is always derived from `pubspec.yaml`'s `version:` field (prefixed with `v`), and a tag push whose tag doesn't match that derived version fails the workflow before any build runs — pubspec.yaml is the single source of truth for the version. It then runs `flutter test`, builds the signed release AAB, and publishes it as a GitHub Release asset — signing uses the `ANDROID_KEYSTORE_BASE64`/`ANDROID_KEY_ALIAS`/`ANDROID_KEY_PASSWORD`/`ANDROID_STORE_PASSWORD` repo secrets (mirroring `android/key.properties`, gitignored, used for local builds). Play Store upload itself is still manual via the Play Console — this workflow only gets the AAB onto the GitHub Releases page, it does not publish to the store.

## Definition of done — before a change is called PR-ready

1. `dotnet test FoodManager.slnx` and `flutter test` must pass.
2. If the change touches the categorisation pipeline, the Alexa/voice path, sync, or the Alexa connect flow, the relevant `integration_test/` suites MUST be run on the `FoodManager_API35` emulator (and, for the connect flow, verified against the real Alexa app on a connected device).
3. If you CANNOT run the emulator / device suites in your environment, do NOT call the work PR-ready — state explicitly, in both your summary to the user and the PR description, exactly which suites were not run and why, so a human runs them before merge.
4. CI does not cover these — a green PR check is NOT sufficient.

## Architecture

- **`src/FoodManager.Flutter`** — the app. `lib/pages` holds screen widgets (UI/widget state only); domain logic and persistence live in `lib/services` (`ShoppingListRepository`, `CategoryRepository`, `CorrectionService`, `AiCategorizationService`, `CategoryMatcher`, `SeedDictionary`, `SettingsService`), wired through a single constructor-built `AppServices` bundle in `main.dart` — deliberately no state-management package or DI framework. Categorisation runs on-device via ONNX Runtime (`services/embedder.dart`, an int8-quantized model — see `tools/categorization/`) against `assets/model/model.onnx`; no network dependency in the shopping-list path. `AiCategorizationService` assembles a weighted k-NN pool (`category_matcher.dart`) from three sources — the user's own corrections (weight 1.0), a shipped seed grocery dictionary (`assets/data/seed_embeddings.json`, weight 0.7), and category names (weight 0.5) — and `AppServices` accepts a test-only `embedder` override so widget tests that don't exercise AI suggestion quality skip the real ONNX isolate. Navigation today is a fixed 3-tab bottom `NavigationBar` + `IndexedStack` in `main.dart` (no named routes). Storage is JSON files under the app documents directory (`json_store.dart`) for the shopping list/categories/corrections — no SQLite on this side. Tests live in `test/`, mirroring `lib/`; the accuracy/parity/latency gates for the categorisation pipeline live in `integration_test/` and require the `FoodManager_API35` emulator — they do not run in CI (see below).
- **`tools/categorization/`** (Python, gitignored `.venv/`) — one-time, non-shipping tooling for the on-device categorisation model: converts/quantizes `assets/model/model.onnx`, generates `assets/data/seed_embeddings.json` from `seed_grocery_items.json`, and produces the Python↔Dart tokenizer parity fixture consumed by `integration_test/embedder_parity_test.dart`. See `tools/categorization/README.md` for the mandatory order of operations — editing the seed dictionary or the model requires regenerating and committing the derived assets in the same commit.
- **`src/FoodManager.Shared`** (.NET) — models (`ShoppingItem`, `Category`, `CategoryCorrection`) and services consumed only by `FoodManager.Api` now that the MAUI client is gone: `IShoppingListService`, `ICategoryService`, `IAiCategorizationService`/`EmbeddingCategorizationService`, `ICorrectionService`/`SqliteCorrectionService`, `UndoDeleteService`. The Flutter client independently reimplements this same domain in Dart rather than sharing code across the language boundary.
- **`src/FoodManager.Api`** — ASP.NET server, currently for voice-assistant integrations (`Controllers/AlexaController.cs`, `Controllers/GoogleController.cs`) and a SignalR `Hubs/ShoppingHub.cs`; not used by the local-only shopping list flow. Local `IShoppingListRepository`/`ICategoryRepository` (JSON-file backed) mirror the Shared interfaces server-side. `AlexaController` operates against a single global list today — it has no per-household concept yet.
- Storage: shopping items/categories persist as JSON files on both client and server; `CategoryCorrection` records additionally persist in SQLite (`sqlite-net-pcl`) on the .NET/server side only — a deliberately separate, narrower store than the JSON data.
- **Alexa Connect Experience (spec 012, revised 2026-09-04)** — a single **guided, in-app-only** connect journey: no launch of the Alexa app at all (Amazon App-to-App "one-tap" was removed 2026-09-01; the `alexa://`/web hand-off was removed 2026-09-04 — see spec.md "Revision 2026-09-04"). Flow: "Connect to Alexa" → one instructions screen (enable the "Food Manager" skill yourself in the Alexa app, sign in there with the same Google account you use here) → "Check connection" → the app ensures an in-app Google sign-in (silent when already signed in), then polls `POST /link-status/poll` **by Google identity** (with the originating list id + device id so an owned list auto-designates). Linked → connected + session token minted; still not linked (or the poll/sign-in fails) → pushes straight into `AlexaTroubleshootingPage`, which offers its own **"Try again"** (re-runs the same check; success pops the page to reveal the connected state underneath) rather than an inline "didn't finish" screen. Client services in `lib/services`: `AlexaConnectionService` (the single `ValueNotifier<VoiceLinkStatus?>` every Alexa-showing view listens to + the connect-flow state machine: `idle → confirming → succeeded|failed`; `hydrate()`/`refresh()`/`maybeRefresh()`/`markSignedOut()`; `beginConnect()`/`confirmLink()`/`abandonFlow()`; designation orchestration), `SessionTokenStore` (`flutter_secure_storage`-backed, long-lived app session token only — never `JsonStore`), `AnalyticsService` (Firebase Analytics/GA4 behind an injectable `AnalyticsSink`, consent gate, ~8-event connect funnel, no PII, no `setUserId`), `VoiceLinkStatusStore` (`JsonStore`-backed last-known-status cache; `hydrate()` seeds `status` before the first frame — no "Couldn't refresh / Retry" row in the Lists Home drawer), `ConnectivityService` (`connectivity_plus` behind an injectable `ConnectivityProbe` seam — never reached under `flutter test` — `ValueNotifier<bool> isOffline` drives an `Icons.cloud_off` glyph + muted "No network connection" caption, and re-checks Alexa status on every offline→online transition; **supersedes spec 009's manual-retry-only posture**). All are test-overridable params on `AppServices`. Server: `LinkStatusController` — `POST /link-status/poll` by-identity mode mints an opaque **app session token** (honoured by `UserAccountsController` as `Authorization: Bearer` alongside the `googleIdToken` path) and applies originating-list designation. `AppSessionToken` SQLite table (hashed bearer → `UserAccountId` + optional `DeviceId`, no expiry, revoked only on sign-out; issuing a new token for a `(UserAccountId, DeviceId)` pair that already has a live one revokes the old one first, so repeated polling from the same device doesn't accumulate orphaned live tokens). The nonce/PKCE machinery — `GET /alexa/linked`, the nonce branch of the poll, the `ConnectAttempt` table, `OAuthController.ConnectNonce` — is dead code the client no longer calls, safe to delete in a later pass. Flutter deps: `flutter_secure_storage`, `firebase_core`, `firebase_analytics`, `connectivity_plus` (`url_launcher` dropped 2026-09-04 along with the removed hand-off). Firebase needs `android/app/google-services.json` (maintainer-supplied) — `main.dart` guards `Firebase.initializeApp` so tests/debug builds run without it.
all code added must allow for slow connection or no connection and fail gracefully, with a message where necessary to help a user understand and a background graceful fail where the user would not need to care

## Constitution (`.specify/memory/constitution.md`)

This repo follows a spec-driven workflow (spec-kit: `.specify/`, `specs/00N-*/{spec,plan,tasks}.md`). Non-negotiable project rules, enforced in review (v2.0.0):
- **Flutter, Android-first**: `FoodManager.Api` coordinates, it doesn't duplicate the client.
- **Repository/service separation**: pages bind only, domain logic and persistence live in `lib/services`; no state-management/DI package without a concrete need.
- **Test-first**: tests before implementation, red-green-refactor.
- **Local-first by default, opt-in server sync**: a list is local-only and network-free until its owner explicitly shares it; only then does the server become authoritative for that list. Categorisation always stays on-device regardless.
- **YAGNI**: no dependencies or abstractions without a present, concrete need.

When starting a new feature, follow the existing `specs/00N-feature-name/` pattern (spec.md → plan.md → tasks.md) rather than inventing a different structure.

