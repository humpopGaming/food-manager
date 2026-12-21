# Implementation Plan: Categorisation quality data — richer analytics, opt-in item-name sharing and a maintainer report

**Branch**: `033-categorisation-quality-data-richer` | **Date**: 2026-12-21 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/033-categorisation-quality-data-richer/spec.md`

## Summary

Record richer, anonymous Categorisation outcomes (winning source, similarity, margin, exact seed match, model/seed versions, add path, `not_sure`, `late_correction`) in GA4 **and** on our own server via the existing outbox; add an off-by-default "Help improve categorisation" toggle that, when on, sends the exact typed Item name for three cases (wrong suggestion moved, not-sure later filed, not-sure struck through/deleted unfiled) to a new API endpoint that stores it for 90 days with a daily-salted sender hash; and add a read-only report script plus an improvement guide. Categorisation itself is unchanged and stays on-device.

Technical approach (details in [research.md](research.md)):

- **Client**: `matchCategory` additionally returns the winning source, top-two margin; `AiCategorizationService` adds exact-seed-match and the asset versions; a new `CategorisationTelemetryService` (replacing the page-driven `CategorisationOutcomeTracker` calls) owns the stored suggestion on the Item, outcome resolution, GA4 calls through `AnalyticsService`, and outbox records of two new types; a new `CategorisationTelemetrySender` flushes those two types with the same triggers as error reports and a tri-state result (delivered / rejected → drop / retry).
- **Server**: `EventsController` routes the new `categorisation-outcome` type to a new `ICategorisationQualityRepository` instead of the error sinks; new `CategorisationSharedNamesController` (`POST /categorisation/shared-names`); `SenderHasher` with a random per-UTC-day salt stored with a 2-day TTL; per-sender daily cap; DynamoDB implementation on a new dedicated table (TTL), JSON-file implementation for local dev; Development-only `/dev/categorisation/*` read/reset endpoints for the device suite and local report.
- **Report**: `deploy/monitoring/categorisation-report.ps1` (fetch) + `CategorisationReport.psm1` (pure aggregation and escaping, Pester-tested), `-Env local|dev|prod`.
- **Versions**: `tools/categorization/embed_seeds.py` writes `modelSha`/`seedSha` content fingerprints into `seed_embeddings.json`; a unit test fails if they don't match the shipped assets.

## Technical Context

**Language/Version**: Dart (Flutter, SDK ^3.3.0) for the app; C# / .NET 10 (ASP.NET Core) for `FoodManager.Api`; PowerShell 5.1-compatible script for the report; Python for the existing categorisation tooling.

**Primary Dependencies**: existing only — `firebase_analytics` (via `AnalyticsService`), the outbox (`OutboxRepository`), `AWSSDK.DynamoDBv2`. No new packages.

**Storage**: Client — JSON files (`json_store.dart`): new optional `suggestion` object on each Item, new `shareCategorisationNames` setting. Server — new dedicated DynamoDB table `ddb-foodmgr-catquality-<env>-euw1` (native TTL on `ExpiresAtEpoch`), opt-in via `Storage:DynamoDbCategorisationTableName` like the error table; JSON-file store when unset (local dev).

**Testing**: `flutter_test` (unit/widget), xUnit + DynamoDB Local contract tests, Pester for the report module, the new device suite `integration_test/categorisation_quality_data_richer_test.dart` on `FoodManager_API35`, and the existing `categorization_accuracy_test.dart` gate (must still pass — no Categorisation change).

**Target Platform**: Android (app); AWS Lambda + API Gateway HTTP API (server); Windows PowerShell 5.1 (report).

**Project Type**: Mobile app + API.

**Performance Goals**: zero added latency on add/file/move (all telemetry work after the Item is saved, off the UI path); report over 90 days of data in under 2 minutes.

**Constraints**: offline-capable (outbox); no identifiers; analytics and sharing toggles independent; additive server changes only; API deploys before the app; Item name cap 80 (`kMaxItemNameLength`).

**Scale/Scope**: small user base (tens to low hundreds of devices); at most a few outcome records per Item; outbox cap 200 records shared with errors and household sync.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Principle | Status | Notes |
|---|---|---|
| I. Flutter, Android-first; API coordinates | PASS | All capture in Flutter; API only stores what a device cannot aggregate (cross-user counts). |
| II. Repository/service separation | PASS (improves) | Outcome logic moves out of `shopping_list_page.dart` into `CategorisationTelemetryService`; the page only calls one service method per user action. Settings page only binds the toggle. No DI/state package. |
| III. Test-first | PASS | tasks.md starts with the red device suite; every production task is preceded by its failing tests. |
| IV. Local-first, opt-in sync | CONFLICT until amended → resolved by T019 | Phase 1 is anonymous, consent-toggleable analytics with no user data — explicitly allowed. Phase 2 sends user data (Item names) for a non-sync reason: justified because it is **off by default, needs an explicit action, carries no identifier, can be withdrawn (purges the queue), and Categorisation stays on-device**. Today's text says items "never leave the device except via the explicit actions above", so phase 2 conflicts with it as written. Resolution: decision D-1 (research.md) and a Principle IV amendment (tasks.md T019, MINOR bump to v2.4.0 per the v2.1.0 precedent) that lands **before any phase 2 code** and is flagged for the maintainer's explicit approval in the PR. Phase 1 needs no amendment. |
| V. Premium online/gated | N/A | Not a premium feature. |
| VI. YAGNI | PASS | No BigQuery, no GA4 custom dimensions, no new packages; one new table (separate from core for TTL churn and to keep the core table's access pattern clean, same reasoning as the error table); JSON store only because local dev must run without AWS. |

Post-design re-check (after Phase 1): Principles I–III, V, VI PASS; IV passes once T019's amendment is approved.

## Project Structure

### Documentation (this feature)

```text
specs/033-categorisation-quality-data-richer/
├── spec.md
├── plan.md                 # this file
├── research.md             # decisions D-1..D-12
├── data-model.md
├── quickstart.md           # the 8 device-suite scenarios
├── contracts/
│   ├── categorisation-outcome-event.md   # /events record type + GA4 events
│   ├── shared-names-api.md               # POST /categorisation/shared-names + dev endpoints
│   └── report-output.md                  # report script parameters and output
├── checklists/requirements.md
└── tasks.md
```

### Source Code (repository root)

```text
src/FoodManager.Flutter/
├── lib/models/
│   ├── shopping_item.dart                     # + optional `suggestion` (CategorisationSuggestion)
│   └── categorisation_suggestion.dart         # NEW
├── lib/services/
│   ├── category_matcher.dart                  # CategoryMatch + winningSource, margin
│   ├── ai_categorization_service.dart         # + exactSeedMatch, versions, full result
│   ├── seed_dictionary.dart                   # + modelSha / seedSha
│   ├── category_keys.dart                     # NEW: id -> fixed key | custom
│   ├── categorisation_telemetry_service.dart  # NEW (supersedes categorisation_outcome_tracker.dart)
│   ├── categorisation_telemetry_sender.dart   # NEW: flush of the two new outbox types
│   ├── shared_name_cleaner.dart               # NEW: safety-only cleaning
│   ├── analytics_service.dart                 # extended categorisation_outcome, + late_correction
│   ├── events_client.dart                     # + tri-state sendWithResult
│   ├── outbox_repository.dart                 # + removeWhereType
│   ├── settings_service.dart                  # + share toggle (default false)
│   ├── household_sync_service.dart            # voice_sync outcome; preserve local `suggestion` on merge
│   ├── shopping_list_repository.dart          # persist suggestion
│   └── app_services.dart                      # wiring
├── lib/pages/
│   ├── shopping_list_page.dart                # call telemetry service on add/move/strike/delete
│   └── settings_page.dart                     # "Help improve categorisation" toggle
├── test/...                                   # mirrors lib/
└── integration_test/categorisation_quality_data_richer_test.dart   # NEW device suite

src/FoodManager.Api/
├── Controllers/EventsController.cs                       # route categorisation-outcome
├── Controllers/CategorisationSharedNamesController.cs    # NEW
├── Controllers/DevCategorisationController.cs            # NEW, Development only
├── Services/ICategorisationQualityRepository.cs          # NEW
├── Services/DynamoDbCategorisationQualityRepository.cs   # NEW
├── Services/JsonCategorisationQualityRepository.cs       # NEW (local dev)
├── Services/CategorisationRecordValidator.cs             # NEW (closed sets, lengths, text safety)
├── Services/SenderHasher.cs                              # NEW (daily salt HMAC)
└── Program.cs                                            # registration
tests/FoodManager.Api.Tests/
├── EventsControllerTests.cs (extended), CategorisationSharedNamesControllerTests.cs,
├── CategorisationRecordValidatorTests.cs, SenderHasherTests.cs,
└── CategorisationQualityRepositoryContractTests.cs (JSON + DynamoDB Local)

infra/catquality-table.tf, infra/lambda.tf (route + throttle, IAM, env var)   # maintainer applies
deploy/monitoring/categorisation-report.ps1, CategorisationReport.psm1, CategorisationReport.Tests.ps1
tools/categorization/embed_seeds.py           # writes modelSha/seedSha
docs/CATEGORISATION-IMPROVEMENT.md
RELEASE-CHECKLIST.md                          # new items (privacy policy, Data Safety, infra apply)
.specify/memory/constitution.md               # Principle IV note (decision D-1)
```

**Structure Decision**: Mobile + API, using the existing `src/FoodManager.Flutter`, `src/FoodManager.Api`, `tests/FoodManager.Api.Tests`, `infra/` and `deploy/monitoring/` layout. No new projects.

## Delivery order and gating

1. Device suite (red), then client phase 1, server phase 1 routing, client phase 2, server phase 2, report, docs.
2. **Deploy order**: maintainer applies `infra/` (new table, route, IAM) to dev → API deploy (Deploy to Dev) → app. Same for prod via Promote to Prod. An app build with this feature against an API without it would have its outcome records stored as client errors by the old `/events` (they pass the old type check) — so the API **must** be live first; RELEASE-CHECKLIST.md records this.
3. Maintainer-only steps (agent cannot do): `terraform apply` for dev and prod, privacy policy update on the companion website, Play Data Safety form update, approval of toggle copy.

## Risks

- **Household sync overwriting local fields**: merging server Items could drop the device-only `suggestion`; the merge must copy it across (unit-tested).
- **Outbox pressure**: new records share the 200-record cap with error reports and household sync records. Outcome records are small and drop oldest first; household sync records must never be evicted by telemetry — research D-9 makes telemetry use its own cap (50) inside the shared outbox.
- **`/events` throttle** (10 rps, burst 20) is shared by all devices; outcome volume is low, and a 429/503 just leaves records queued.
- **Personal details in names**: accepted by the maintainer; mitigated by opt-in, copy, 90-day TTL, no identifiers, escaped report output.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| New DynamoDB table | TTL-churned, write-heavy telemetry with its own retention; keeps core-table access patterns and IAM clean | Core table: mixes 90-day telemetry with user data, widens the core table's write surface from an unauthenticated route |
| JSON-file repository alongside DynamoDB | Local dev and the device suite must run with no AWS (CLAUDE.md DoD item 0) | DynamoDB-Local-only: would force Docker for every `dotnet run` |
