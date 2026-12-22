# Food Manager Constitution

## Core Principles

### I. Flutter, Android-First
All UI, logic, and data layers are implemented in Flutter/Dart (`src/FoodManager.Flutter`), targeting Android for v1 — no `ios/` platform folder exists, and iOS-specific work is not undertaken without a concrete need. `FoodManager.Api` (ASP.NET) is not a second client; it exists solely to coordinate what a single device cannot do alone — voice-assistant integrations today, list sharing and cross-device sync as that work lands.

### II. Repository/Service Separation
Pages (`lib/pages`) hold only widget/UI state; domain logic and persistence live in `lib/services` (e.g. `ShoppingListRepository`, `CategoryRepository`, `CorrectionService`) and are wired through a single constructor-built `AppServices` bundle. No state-management package (Provider/Riverpod/BLoC, etc.) or DI framework is introduced without a concrete, present need — plain constructor injection is sufficient until proven otherwise.

### III. Test-First (NON-NEGOTIABLE)
TDD mandatory: tests written → approved → fail → implement; Red-Green-Refactor strictly enforced. Flutter code is tested with `flutter_test` (`src/FoodManager.Flutter/test`, mirroring `lib/`); `FoodManager.Api` and `FoodManager.Shared` are tested with xUnit (`tests/FoodManager.Api.Tests`).

### IV. Local-First by Default, Opt-In Server Sync
A user's shopping list, categories, items, and corrections are local-only and require no network call, by default. This *user data* is promoted to server-authoritative only when the user takes an explicit sharing or designation action (generating or joining a household invite, or designating a list as an assistant's voice list) — from that point, and only for that list, the server becomes the source of truth and offline-outbox/sync mechanics apply. Categorisation itself always runs on-device via the local embedding model; server involvement is for coordination and shared-state persistence only, and is never a hard dependency for using the app solo. Any decision to route more *user data* through the server requires explicit justification against this default.

This principle protects *user data* — lists, categories, items, and corrections — which never leave the device except via the explicit actions above. It does **not** forbid anonymous, consent-toggleable product analytics: telemetry that carries no user data and no personal identifier (no email, name, account id, or list/item content), defaults to a disclosed opt-out rather than a blocking opt-in, and never blocks or delays app functionality. Such analytics is permitted app-wide.

One further explicit action sends user data: **sharing Item names to improve Categorisation** (spec 033). It is off by default and happens only while the user has turned on its own toggle, which says what is sent. It sends the exact name (safety-cleaned only) of an Item Categorisation got wrong or was not sure about, with no identifier of the user, device, list or household. Turning it off stops sending and removes what is still queued on the device. The server keeps a shared name for 90 days and never writes it to a log. Categorisation itself stays on-device.

### V. Premium Features Are Online and Gated

Features behind the paywall (Recipes, Meal planner, list prediction, extra icons/colours — branch `feature/premium`) are **online features**: they may require a connection and the server may be authoritative for their data. Offline-first (Principle IV) applies to the Shopping List, categories, items and corrections only. A premium feature that cannot reach the server MUST show a plain message with a retry, never a broken screen, and the free Shopping List MUST keep working fully offline regardless. Every paid capability is gated through the single entitlement gate (`EntitlementService.has(Feature)`); no page checks purchase state any other way, so new paid features can be added without new purchase logic.

### VI. Simplicity and YAGNI
Start with the minimum viable implementation; No premature abstractions or over-engineering; Dependencies are added only when a concrete need arises; Complexity must be justified by a real, present requirement.

## Technology Stack

- **Client**: Flutter (Dart SDK ^3.3.0), Android-only for v1
- **Server**: ASP.NET Core (.NET 10), `FoodManager.Api` — voice-assistant integrations (Alexa, Google) + SignalR (`ShoppingHub`, currently unused); not a general backend for the local-only flow. Hosted on AWS Lambda behind API Gateway HTTP API (spec 013), via `Amazon.Lambda.AspNetCoreServer.Hosting`'s `AddAWSLambdaHosting` — the same `Program.cs` runs unchanged under Kestrel locally and under Lambda in production. The Alexa skill's voice path is served by a separate, thin `FoodManager.AlexaLambda` project (direct Lambda-ARN endpoint, no ASP.NET Core host) to protect Alexa's 8-second response timeout.
- **Shared .NET domain code**: `FoodManager.Shared` (models + services), currently consumed only by `FoodManager.Api` — the Flutter client independently reimplements the same domain in Dart rather than sharing code across the language boundary
- **Client storage**: JSON files (shopping list, categories, corrections) via `path_provider`
- **Server storage**: DynamoDB (spec 013 — single table `ddb-foodmgr-core-*`, key schema in `specs/013-aws-infra-migration/data-model.md`), replacing the pre-migration JSON files + SQLite (`sqlite-net-pcl`) stack. `ICorrectionService`/`SqliteCorrectionService`/`CategoryCorrection` in `FoodManager.Shared` were found to be dead server-side code during the migration (never registered/called by `FoodManager.Api`) and are tracked in `TODOS.md` for deletion, not migrated.
- **Infrastructure**: Terraform (`infra/`) — DynamoDB, both Lambda functions, API Gateway, IAM, CloudWatch, SNS, EventBridge, Secrets Manager. See `NAMING.md` for the AWS resource-naming convention.
- **On-device AI**: ONNX Runtime sentence-embedding model (`assets/model/model.onnx`), loaded via the `onnxruntime` package
- **Testing**: `flutter_test` (Flutter) + xUnit (.NET), including interface-level contract tests (`tests/FoodManager.Api.Tests/*ContractTests.cs`) run against both the pre-migration and DynamoDB repository implementations, backed by DynamoDB Local in CI

## Development Workflow

- New Flutter pages/services require at least one unit or widget test before implementation begins.
- The app must build and pass tests in CI (`pr-check.yml`) before a feature branch is merged. CI currently builds/tests `FoodManager.Api.Tests` only — Flutter is not yet wired into CI; treat this as a known gap, not a standard to design around.
- Breaking changes to shared data shapes (`lib/models`, `FoodManager.Shared`) require updating all affected call sites and tests in the same commit.

## Governance

This constitution supersedes all other practices and decisions; Amendments require a written rationale and must be reflected in the version and amendment date below; All code reviews must verify compliance with repository/service separation, local-first-by-default data handling, and test-first workflow.

**Amendment note (2026-07-17)**: v2.0.0 supersedes the MAUI-era constitution. The .NET MAUI app was removed in favor of the Flutter rewrite (`45f78f5`), so Principles I, II, and IV (Cross-Platform/MAUI, MVVM, Shell Navigation) no longer described real code and were replaced. Principle V (Local-First Processing) was loosened to local-first-by-default with opt-in server sync, ahead of the List Sharing feature, which requires a server-authoritative model for lists a user explicitly shares.

**Amendment note (2026-08-31)**: v2.1.0 narrows Principle IV. The principle's guarantee is now expressed explicitly in terms of *user data* (lists, categories, items, corrections) rather than *any network call*, and a carve-out is added for anonymous, consent-toggleable product analytics that carries no user data or personal identifier. This is a MINOR bump: the principle is materially widened to permit the Alexa Connect Experience feature's Firebase Analytics (spec 012, research.md §11), not redefined — user data protections are unchanged and, if anything, stated more precisely (items are now named alongside lists/categories/corrections).

**Amendment note (2026-09-05)**: v2.2.0 updates the Technology Stack section to describe `FoodManager.Api`'s AWS hosting (Lambda + API Gateway + DynamoDB, spec 013) in place of Azure App Service + JSON/SQLite. MINOR bump: no principle changed — the migration was explicitly designed to preserve every existing capability (spec 013 FR-001) and was verified via interface-level contract tests proving behavioral parity between the old and new storage implementations; only the factual description of where the stack runs needed correcting.

**Amendment note (2026-10-09)**: v2.3.0 adds Principle V (Premium Features Are Online and Gated) ahead of the paywall work, and renumbers Simplicity and YAGNI to VI. MINOR bump: Principle IV is unchanged for the Shopping List and user data it protects; the new principle only states that paid, online features (recipe discovery, planning) sit outside offline-first, and that all of them share one entitlement gate.

**Amendment note (2026-12-22)**: v2.4.0 adds opt-in Item-name sharing to Principle IV as a permitted, explicit action (spec 033, research.md D-1). Rationale: the maintainer can only fix wrong Categorisation from the words people actually typed, which anonymous analytics may not carry; the Principle requires explicit justification for routing more user data through the server, and that is it, bounded by an off-by-default toggle, no identifier, withdrawal with a queue purge and 90-day retention. MINOR bump: the Principle is widened by one opt-in action, not redefined.

**Version**: 2.4.0 | **Ratified**: 2026-05-18 | **Last Amended**: 2026-12-22
