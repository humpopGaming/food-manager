# Implementation Plan: Error Event Logging & Offline Outbox

**Branch**: `004-error-logging-outbox` | **Date**: 2026-07-18 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/004-error-logging-outbox/spec.md`

**Note**: This template is filled in by the `/speckit.plan` command. See `.specify/templates/plan-template.md` for the execution workflow.

## Summary

Give both halves of the app a place to put failures instead of losing them. On the server, extend the existing global exception-handling middleware in `FoodManager.Api` to send a structured event (rather than only returning an RFC 7807 problem response) whenever an unhandled exception occurs anywhere in the request pipeline, including inside `AlexaController`/`GoogleController`. Expose this same behavior behind one generic `POST /events` endpoint (`type` + `payload`) so later event types don't need new endpoints. Server-side, events are sent to Azure Application Insights (`TrackException`/`TrackEvent` via `TelemetryClient`) rather than persisted to a local file or database — this is a deliberate, documented exception to this project's usual JSON/SQLite storage convention (see research.md §9). On the client, add a generic, ordered on-device outbox (`lib/services`) that Flutter's global error hooks write to immediately regardless of connectivity, plus a background flush loop that POSTs queued records to `/events` and retries on failure — built so a future feature (List Sharing) can enqueue its own record types through the same mechanism. The client-side outbox introduces no new dependency and keeps this project's existing JSON-file storage convention; the server-side sink introduces one new dependency (an Application Insights SDK) in exchange for retiring the need to build any review/query surface ourselves.

**Deviation note**: an earlier iteration of this branch implemented server-side persistence as `JsonEventRepository` (per the original plan) and then, undocumented, as `SqliteEventRepository` (`events.db`). Both are superseded by the Application Insights sink described here; see research.md §9 for why local persistence was replaced rather than kept as a fallback.

## Technical Context

**Language/Version**: C# / .NET 10 (`FoodManager.Api`, `FoodManager.Shared`); Dart 3.3+ / Flutter (`FoodManager.Flutter`)

**Primary Dependencies**: ASP.NET Core (existing, ships the exception-handling middleware this feature extends); `Microsoft.ApplicationInsights.AspNetCore` (**new**, server-only — the Azure Application Insights SDK, used via `TelemetryClient.TrackException`/`TrackEvent`; see research.md §9 for why this is a justified exception to Principle V). Flutter side: `dart:io` `HttpClient` for the outbox's POST calls and `dart:io` `InternetAddress.lookup` (or an equivalent connectivity probe) for connectivity detection — both are SDK-provided, so no new pubspec dependency is added (see research.md §1–2 for why `http`/`connectivity_plus` were rejected).

**Storage**: Split by side. Client: unchanged — a JSON outbox document via the existing `JsonStore` read/update pattern, following this project's usual convention. Server: **no local persistence** — captured server exceptions and client-delivered events are sent directly to Azure Application Insights via `TelemetryClient`; there is no `events.json`/`events.db` file or table on the server (see research.md §9 for why this replaces the originally-planned `JsonEventRepository`/the undocumented `SqliteEventRepository` interim). `CategoryCorrection` remains the only server-side SQLite-backed data.

**Testing**: xUnit (`tests/FoodManager.Api.Tests`) for the events endpoint and exception-handler integration, asserting against a fake `ITelemetryEventSink` rather than a live Azure resource (no App Insights connection string is available in CI); `flutter_test` (`src/FoodManager.Flutter/test`) for the outbox and error-capture services, unchanged. Test-first per constitution Principle III.

**Target Platform**: Existing targets, unchanged — ASP.NET Core server (any .NET 10 host) and Android (Flutter, v1 scope).

**Project Type**: Mobile app (Flutter) + coordinating API (ASP.NET Core), matching the repo's existing `src/FoodManager.Flutter` + `src/FoodManager.Api` + `src/FoodManager.Shared` layout — not a fresh structural choice.

**Performance Goals**: Error capture and outbox writes/flushes must be non-blocking and add no perceptible delay (SC-004) to shopping-list interactions — capture is a fire-and-forget local write; network flush runs off the interaction path (background timer / connectivity-regained trigger), never inline with a user action.

**Constraints**: Client capture must never depend on network availability (FR-007); outbox is bounded with oldest-first eviction (FR-014); no new state-management/DI package (constitution Principle II); no new third-party dependency without a concrete need (constitution Principle V — satisfied here, see Technical Context above).

**Scale/Scope**: Single-device, low-volume diagnostic data (occasional crashes/errors, not high-frequency telemetry) — no throughput or multi-tenancy concerns.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Flutter, Android-First** — PASS. `FoodManager.Api` gains only a generic persistence endpoint; it does not duplicate client logic. All capture/UX logic lives in the Flutter client.
- **II. Repository/Service Separation** — PASS. New client logic is confined to `lib/services` (an `OutboxRepository` and an `ErrorReportingService`); no page gains domain logic. No state-management or DI package is introduced — both new services are plain classes wired through `AppServices`, same as existing services. Server-side, a new `IEventRepository`/`JsonEventRepository` mirrors the existing `IShoppingListRepository`/`JsonShoppingListRepository` split.
- **III. Test-First** — PASS (process gate, enforced at `/speckit.tasks` + `/speckit.implement`): exception-handler event logging, `EventsController` validation, the `ITelemetryEventSink` abstraction, outbox enqueue/flush/retry/eviction, and Flutter global-error wiring all get failing tests before implementation.
- **IV. Local-First by Default, Opt-In Server Sync** — PASS, with an explicit note: this principle governs the user's *shopping list, categories, and corrections* — it does not currently speak to diagnostic telemetry. This feature's outbox sends error events to the server (and onward to Application Insights) unconditionally (not gated on a list-sharing opt-in), which is a deliberate, spec-confirmed distinction (see spec.md Assumptions: "operational telemetry, not... sharing a shopping list"). Flagging this explicitly so the distinction is visible at review time rather than silently assumed. Categorisation itself remains fully on-device and untouched by this feature.
- **V. Simplicity and YAGNI** — **PASS, with a documented exception**: the server-side sink adds one new third-party dependency (`Microsoft.ApplicationInsights.AspNetCore`) where the original plan had none. This is justified, not incidental: it replaces both a storage mechanism (`JsonEventRepository`/`SqliteEventRepository`) *and* the review/query surface the spec explicitly excludes from this feature's scope ("Out of scope: any admin UI/dashboard for reviewing logged errors") — Application Insights' portal and KQL querying give that surface for free instead of requiring a follow-up feature to build one. The client side remains dependency-free, reusing the existing JSON-file storage pattern and existing exception-handling middleware extension point.

**Deviation flagged for review**: this Principle V exception, and the retirement of the originally-planned local server-side persistence, should be called out explicitly in code review — it is a real architectural change from what was originally approved, not a routine implementation detail.

## Project Structure

### Documentation (this feature)

```text
specs/004-error-logging-outbox/
├── plan.md              # This file (/speckit.plan command output)
├── research.md          # Phase 0 output (/speckit.plan command)
├── data-model.md        # Phase 1 output (/speckit.plan command)
├── quickstart.md        # Phase 1 output (/speckit.plan command)
├── contracts/
│   └── events-api.md    # Phase 1 output (/speckit.plan command)
└── tasks.md              # Phase 2 output (/speckit.tasks command - NOT created by /speckit.plan)
```

### Source Code (repository root)

```text
src/FoodManager.Shared/
└── Models/
    └── LoggedEvent.cs               # type, timestamp, source, payload — mirrors ShoppingItem/Category placement

src/FoodManager.Api/
├── Controllers/
│   └── EventsController.cs          # POST /events — accepts {type, payload}, delegates to ITelemetryEventSink
├── Services/
│   ├── ITelemetryEventSink.cs       # TrackAsync(string type, string source, JsonElement payload)
│   ├── AppInsightsEventSink.cs      # wraps TelemetryClient.TrackEvent; BuildEventTelemetry() flattens payload into custom properties (research.md §10); TrackAsync swallows send failures (SDK throws when misconfigured — research.md §9)
│   └── NoOpTelemetryEventSink.cs    # used instead of AppInsightsEventSink when no connection string is configured (research.md §9) — drops events rather than registering the AI SDK at all
└── Program.cs                       # UseExceptionHandler extended to call ITelemetryEventSink before responding; AddApplicationInsightsTelemetry()/AppInsightsEventSink registered only when ApplicationInsights:ConnectionString is non-empty, NoOpTelemetryEventSink otherwise

tests/FoodManager.Api.Tests/
├── EventsControllerTests.cs
├── AppInsightsEventSinkTests.cs     # BuildEventTelemetry asserted directly (pure function); TrackAsync smoke-tested via a DI-built TelemetryClient, with and without a connection string — no live Azure call (research.md §10 testing note)
├── NoOpTelemetryEventSinkTests.cs
└── ExceptionHandlerLoggingTests.cs  # integration: unhandled exception (incl. via Alexa/Google routes) → ITelemetryEventSink invoked, via a fake sink

src/FoodManager.Flutter/lib/
└── services/
    ├── outbox_repository.dart       # generic ordered queue: enqueue/peek/ack/evict, JsonStore-backed
    ├── error_reporting_service.dart # wires FlutterError.onError + PlatformDispatcher.onError, enqueues via OutboxRepository
    └── events_client.dart           # POST {type, payload} to the server's /events endpoint

src/FoodManager.Flutter/test/services/
├── outbox_repository_test.dart
├── error_reporting_service_test.dart
└── events_client_test.dart
```

**Structure Decision**: Follows the existing three-project layout (`FoodManager.Shared` models, `FoodManager.Api` controllers/services, `FoodManager.Flutter` lib/services) rather than introducing a new module or project. `LoggedEvent` still lives in `FoodManager.Shared` alongside `ShoppingItem`/`Category`/`CategoryCorrection` for consistency — it remains the in-flight DTO passed from `EventsController`/the exception handler into `ITelemetryEventSink`, it's just no longer itself persisted to a local file or table; `AppInsightsEventSink` is where it's translated into an Application Insights telemetry call. The Flutter client still does not share this type across the language boundary — it defines its own `OutboxRecord` shape independently, unchanged by this revision, same as it already does for shopping-list domain types.

## Complexity Tracking

*No Constitution Check violations — table not needed.*
