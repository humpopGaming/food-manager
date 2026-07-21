---

description: "Task list for Error Event Logging & Offline Outbox"
---

# Tasks: Error Event Logging & Offline Outbox

**Input**: Design documents from `/specs/004-error-logging-outbox/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/events-api.md, quickstart.md (all present)

**Tests**: Included. This project's constitution mandates Test-First (Principle III, NON-NEGOTIABLE) — every implementation task below is preceded by a task to write its failing test(s).

**Organization**: Tasks are grouped by user story (from spec.md) to enable independent implementation and testing of each story.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: Which user story this task belongs to (US1, US2, US3)
- Exact file paths are included in every task description

## Path Conventions

Existing repo layout (not a fresh choice): `src/FoodManager.Shared`, `src/FoodManager.Api` + `tests/FoodManager.Api.Tests` (.NET), `src/FoodManager.Flutter/lib` + `src/FoodManager.Flutter/test` (Flutter).

---

## Phase 1: Setup

**Purpose**: Confirm a clean baseline before touching either codebase (no new project scaffolding needed — both projects already exist).

- [X] T001 Verify baseline: `dotnet build FoodManager.slnx -c Release` and `dotnet test tests/FoodManager.Api.Tests` both succeed on branch `004-error-logging-outbox`, from the repo root
- [X] T002 [P] Verify baseline: `flutter test` succeeds from `src/FoodManager.Flutter`

---

## Phase 2: Foundational (Blocking Prerequisites)

**⚠️ SUPERSEDED**: T003-T007 below implemented server-side persistence as `JsonEventRepository` (`events.json`), which was then replaced, undocumented, by `SqliteEventRepository` (`events.db`). Both are retired by the Application Insights decision (research.md §9) — see **Phase 7** for the tasks that replace this phase's server-side output. T003 (`LoggedEvent` model) still stands as an in-flight DTO (data-model.md). Left as-is below for historical record; do not use T004/T006/T007 as the current server-side design.

**Purpose**: The shared persistence layer every story needs — server-side exception capture (US1) persists directly through it, and the client outbox (US2) delivers to it via the endpoint built on top of it.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete

- [X] T003 [P] Create `LoggedEvent` model in `src/FoodManager.Shared/Models/LoggedEvent.cs` — fields `Id` (Guid), `Type` (string), `Source` (string), `OccurredAt` (DateTimeOffset), `Payload` (JsonElement), per data-model.md
- [X] T004 [P] Create `IEventRepository` interface in `src/FoodManager.Api/Services/IEventRepository.cs` — an `AppendAsync(string type, string source, JsonElement payload)` method returning the persisted `LoggedEvent`
- [X] T005 Write failing tests in `tests/FoodManager.Api.Tests/JsonEventRepositoryTests.cs` covering: appending a record persists it to `events.json` with a generated `Id` and server-set `OccurredAt`; multiple appends preserve insertion order (depends on T003, T004)
- [X] T006 Implement `JsonEventRepository` in `src/FoodManager.Api/Services/JsonEventRepository.cs` to make T005 pass — mirrors the read/lock/write shape of `JsonShoppingListRepository`, storing `events.json` alongside `shopping-list.json`/`categories.json` (depends on T005)
- [X] T007 Register `IEventRepository` → `JsonEventRepository` as a singleton in `src/FoodManager.Api/Program.cs`, using the same `dataDir` as the existing repositories (depends on T006)

**Checkpoint**: Foundation ready — server-side persistence exists; US1, US2, and US3 can now proceed.

---

## Phase 3: User Story 1 - Server captures every unhandled failure, including in voice-assistant handlers (Priority: P1) 🎯 MVP

**Goal**: Every unhandled server-side exception, including inside `AlexaController`/`GoogleController`, is persisted as a structured `LoggedEvent` — and a failure while persisting it can never crash the server.

**Independent Test**: Trigger an unhandled exception in a request handler (including a webhook handler) and verify a `LoggedEvent` is persisted with type/timestamp/source/error detail, and that the caller still receives the existing RFC 7807 error response.

### Tests for User Story 1

- [X] T008 [US1] Write failing tests in `tests/FoodManager.Api.Tests/ExceptionHandlerLoggingTests.cs` covering: (a) an unhandled exception during request handling results in a persisted `LoggedEvent` with `Type == "server-error"`, while the caller still receives the existing RFC 7807 problem response; (b) the same behavior when the exception originates inside `AlexaController`/`GoogleController` request handling; (c) a simulated failure inside the persistence step itself does not crash the server or the response pipeline (spec Acceptance Scenarios 1–3; FR-001, FR-002, FR-005)

### Implementation for User Story 1

- [X] T009 [US1] Extend `app.UseExceptionHandler(...)` in `src/FoodManager.Api/Program.cs` to resolve `IEventRepository` inside the handler delegate and persist a `LoggedEvent` (`Type: "server-error"`, `Source`: controller/action or middleware stage, `Payload`: exception message + type name + stack trace) before writing the existing problem response — wrap the persistence call in its own try/catch so a failure there is swallowed (not rethrown) and never blocks the response (depends on T008, T007; makes T008 pass)

**Checkpoint**: User Story 1 is fully functional and independently testable — this is the MVP slice.

---

## Phase 4: User Story 2 - Client captures on-device errors without ever depending on connectivity (Priority: P1)

**Goal**: On-device unhandled errors are queued locally the instant they happen, with no dependency on network state, and are automatically delivered to the server once connectivity is available, with failed deliveries retried rather than lost.

**Independent Test**: With the device offline, trigger a client-side error and verify it's queued locally. Restore connectivity and verify it's delivered to the server without further user action.

### Tests for User Story 2

- [X] T010 [P] [US2] Write failing tests in `tests/FoodManager.Api.Tests/EventsControllerTests.cs` covering: a valid `POST /events` body (`{type, payload}`) persists a `LoggedEvent` and returns `201 Created` with an `id`; a body missing `type` or `payload` returns `400` and persists nothing (contracts/events-api.md; FR-003, FR-004)
- [X] T012 [P] [US2] Write failing tests in `src/FoodManager.Flutter/test/services/outbox_repository_test.dart` covering: enqueueing a record writes it to the local JSON store immediately with no network call involved; records are read back in insertion order; enqueueing beyond the 200-record cap evicts the oldest record first (data-model.md OutboxRecord; FR-007, FR-008, FR-014)
- [X] T014 [P] [US2] Write failing tests in `src/FoodManager.Flutter/test/services/events_client_test.dart` covering: a successful `POST /events` reports the record as delivered; a non-2xx response, a network error, or a timeout reports it as not delivered (contracts/events-api.md)
- [X] T016 [P] [US2] Write failing tests in `src/FoodManager.Flutter/test/services/error_reporting_service_test.dart` covering: capturing an error enqueues it via `OutboxRepository` immediately, independent of network availability; a flush attempt sends all queued records through `EventsClient` in queue order; only records confirmed delivered are removed; a failed/undelivered record remains queued for the next flush trigger (spec Acceptance Scenarios 1–4; FR-007, FR-009, FR-010, FR-011)

### Implementation for User Story 2

- [X] T011 [US2] Implement `EventsController` (`POST /events`) in `src/FoodManager.Api/Controllers/EventsController.cs` — validates `type` (non-empty) and `payload` (present), delegates to `IEventRepository.AppendAsync`, returns `201`/`400` per contracts/events-api.md (depends on T010, T007; makes T010 pass)
- [X] T013 [US2] Implement `OutboxRepository` in `src/FoodManager.Flutter/lib/services/outbox_repository.dart` — a generic ordered queue backed by the existing `JsonStore` pattern, records shaped `{id, type, payload, capturedAt}` (uuid via the existing `uuid` package), capped at 200 records with oldest-first eviction; exposes enqueue/list/ack operations (depends on T012; makes T012 pass)
- [X] T015 [US2] Implement `EventsClient` in `src/FoodManager.Flutter/lib/services/events_client.dart` — POSTs `{type, payload}` to the server's `/events` endpoint via `dart:io` `HttpClient`, returning a delivered/not-delivered result per record (depends on T014; makes T014 pass)
- [X] T017 [US2] Implement `ErrorReportingService` in `src/FoodManager.Flutter/lib/services/error_reporting_service.dart` — wires `FlutterError.onError` and `PlatformDispatcher.instance.onError` to build a `client-error` payload (message, stack trace, screen context where available, device details via `package_info_plus`, and user content only when directly relevant per FR-013) and enqueue it via `OutboxRepository`; implements a flush routine triggered on app resume/foreground and a periodic timer that sends queued records through `EventsClient` in order and acks only confirmed-delivered records (depends on T013, T015, T016; makes T016 pass)
- [X] T018 [US2] Wire `OutboxRepository` → `EventsClient` → `ErrorReportingService` into `AppServices` (`src/FoodManager.Flutter/lib/services/app_services.dart`) and register the global error handlers from `main()` (`src/FoodManager.Flutter/lib/main.dart`) (depends on T017)

**Checkpoint**: User Stories 1 AND 2 both work independently — client errors are captured offline and delivered once connectivity returns.

---

## Phase 5: User Story 3 - Event pipeline and outbox are reusable, not error-specific (Priority: P3)

**Goal**: Prove the events endpoint and the client outbox are genuinely generic — a new event/record type works through both without any code change.

**Independent Test**: Submit an event of a previously-unused type through the same server endpoint and confirm it's accepted; enqueue a non-error record type through the same client outbox and confirm it queues/flushes identically.

### Tests for User Story 3

- [X] T019 [P] [US3] Add a test in `tests/FoodManager.Api.Tests/EventsControllerTests.cs` that submits a previously-unused `type` value (e.g., `"corrections-review-placeholder"`) with an arbitrary payload and asserts it is accepted and persisted with no server-side code change (spec Acceptance Scenario 1, SC-005) — should pass against the existing T011 implementation; if it doesn't, that's a genericity regression to fix (depends on T011)
- [X] T020 [P] [US3] Add a test in `src/FoodManager.Flutter/test/services/outbox_repository_test.dart` that enqueues a non-`client-error` record type and asserts it queues, is listed, and can be acked identically to an error record, with no error-specific branching in `OutboxRepository` (spec Acceptance Scenario 2) — should pass against the existing T013 implementation; if it doesn't, that's a genericity regression to fix (depends on T013)

**Checkpoint**: All three user stories are independently functional — the pipeline is proven reusable for future event/record types (corrections-review, List Sharing) without further work here.

---

## Phase 6: Polish & Cross-Cutting Concerns

- [X] T021 [P] Run the full suites — `dotnet test tests/FoodManager.Api.Tests` and `flutter test` (from `src/FoodManager.Flutter`) — and confirm everything passes together
- [X] T022 [P] Execute the manual verification steps in `specs/004-error-logging-outbox/quickstart.md` against a running API + emulator (server capture, generic endpoint, offline client capture/flush, bounded eviction)
- [X] T023 Review every place a `LoggedEvent`/`OutboxRecord` payload is constructed (`Program.cs`, `error_reporting_service.dart`) against FR-013 — device details always included, user-entered content included only when directly relevant to the crash, nothing broader captured incidentally

---

## Phase 7: Migrate server-side event sink to Azure Application Insights

**Purpose**: Replace the local server-side persistence built in Phase 2/3 (`JsonEventRepository`, then the undocumented `SqliteEventRepository`) with Azure Application Insights as the server's telemetry sink, per research.md §9-10. Client-side (US2/US3) is untouched — `POST /events`'s contract doesn't change.

**⚠️ CRITICAL**: Requires an Application Insights resource + connection string for full end-to-end manual/quickstart verification (T031, still open — no Azure resource available in this environment); unit tests (T026-T029) pass with no connection string present, matching CI.

- [X] T024 [P] Add `Microsoft.ApplicationInsights.AspNetCore` to `src/FoodManager.Api/FoodManager.Api.csproj`; add `ApplicationInsights:ConnectionString` to `appsettings.json` (empty — real value via user-secrets or environment variable, never committed)
- [X] T025 [P] Create `ITelemetryEventSink` interface in `src/FoodManager.Api/Services/ITelemetryEventSink.cs` — `Task TrackAsync(string type, string source, JsonElement payload)` (replaces `IEventRepository.AppendAsync`'s role; no return value needed since there's no local ID to hand back beyond the DTO already assigned in T003)
- [X] T026 Write failing tests in `tests/FoodManager.Api.Tests/AppInsightsEventSinkTests.cs`. **Deviation from the task as originally written**: the planned "in-memory `TelemetryConfiguration`/`ITelemetryChannel` fake" doesn't exist in this SDK version (v3.1.2 is OpenTelemetry-backed, no public channel-interception seam) — discovered while writing this task. Actual coverage: telemetry shape (`type` as event name; `type`/`source`/`payload` as custom properties, payload serialized to a JSON string per research.md §10) is asserted against the pure `AppInsightsEventSink.BuildEventTelemetry` helper directly; `TrackAsync` itself is smoke-tested (doesn't throw) via a `TelemetryClient` built through the same DI path production code uses, both with and without a connection string configured (depends on T025)
- [X] T027 Implement `AppInsightsEventSink` in `src/FoodManager.Api/Services/AppInsightsEventSink.cs` to make T026 pass. **Also discovered while implementing**: `TelemetryClient.TrackEvent` throws (`NullReferenceException`) when the underlying `TelemetryClient` wasn't built via `AddApplicationInsightsTelemetry()`'s DI registration with a connection string present — `TrackAsync` wraps the send in try/catch so the sink's "never throws" contract holds regardless of cause (depends on T026)
- [X] T028 Update `tests/FoodManager.Api.Tests/ExceptionHandlerLoggingTests.cs` and `EventsControllerTests.cs` to assert against a fake `ITelemetryEventSink` instead of reading back from `JsonEventRepository`/`SqliteEventRepository` (depends on T025)
- [X] T029 Update `app.UseExceptionHandler(...)` in `src/FoodManager.Api/Program.cs` and `EventsController` to depend on `ITelemetryEventSink` instead of `IEventRepository` (depends on T027, T028; makes T028 pass)
- [X] T029a **Not in the original plan — added after a real startup failure was found by smoke-testing.** `AddApplicationInsightsTelemetry()` itself throws at host startup (`InvalidOperationException: A connection string was not found`) when registered with no connection string, so the server would fail to start at all in local dev/CI, not just fail to log. Fix: `Program.cs` now only calls `AddApplicationInsightsTelemetry()`/registers `AppInsightsEventSink` when `ApplicationInsights:ConnectionString` is non-empty; otherwise it registers `NoOpTelemetryEventSink` (`src/FoodManager.Api/Services/NoOpTelemetryEventSink.cs`, covered by `NoOpTelemetryEventSinkTests.cs`) — see research.md §9. Confirmed by running the API locally with no connection string configured: host starts, `POST /events` returns 201, malformed submissions still return 400 (depends on T029)
- [X] T029b **Also not in the original plan — a deliberate product decision made after discussion.** A hard startup crash on missing connection string was considered (fail-fast, impossible to miss) and rejected: it would make an optional diagnostics dependency a hard dependency for the whole API (Alexa/Google/shopping-list endpoints included), in tension with FR-005's intent. Instead `Program.cs` emits `app.Logger.LogWarning(...)` immediately after build whenever no connection string is configured, so the gap is loud in startup/deploy logs without an outage (research.md §9). Confirmed via local smoke test: the warning appears in console output right before "Now listening on..." (depends on T029a)
- [X] T030 Remove `IEventRepository.cs`, `SqliteEventRepository.cs`, and any remaining `events.json`/`events.db` read/write code and tests now dead after T029 (depends on T029)
- [X] T031 Executed the quickstart.md server-capture and generic-endpoint steps against a real Application Insights resource (`appi-foodmanager-prod-uksouth`, `rg-foodmanager-prod-uksouth`, uksouth — created for this verification). Connection string set via `dotnet user-secrets` in `src/FoodManager.Api` (not committed); ran with `ASPNETCORE_ENVIRONMENT=Development` so user secrets load (they don't load under the default `Production` environment — worth knowing for next time). Sent a `client-error` via `POST /events` and triggered a real unhandled `NullReferenceException` through `AlexaController` (a null `Intent` on an `IntentRequest`, a genuine reachable bug, not synthetic). Confirmed via `az monitor app-insights query` (`customEvents` table) that both landed with the exact designed shape — `type`/`source`/`payload` custom properties, full stack trace, correct `source: "FoodManager.Api.Controllers.AlexaController.Post (FoodManager.Api)"`. **Note**: ingestion took ~5 minutes to become queryable on this newly-created resource — don't assume "no data yet" after a minute or two means something's broken (depends on T029)

**Checkpoint**: Server-side events flow to Application Insights when configured (verified end-to-end against a real resource), and the server starts and behaves correctly (dropping events via `NoOpTelemetryEventSink`, with a startup warning) when it isn't; local server-side persistence is fully retired; client outbox behavior (US2/US3) is unaffected. Phase 7 complete.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies — can start immediately
- **Foundational (Phase 2)**: Depends on Setup — BLOCKS all user stories
- **User Story 1 (Phase 3)**: Depends on Foundational only
- **User Story 2 (Phase 4)**: Depends on Foundational only (not on US1 — independently testable, though both build on the same `IEventRepository`)
- **User Story 3 (Phase 5)**: Depends on US2's `EventsController` (T011) and `OutboxRepository` (T013) already existing to prove they're generic — cannot start before Phase 4 completes
- **Polish (Phase 6)**: Depends on all three user stories being complete
- **Application Insights Migration (Phase 7)**: Depends on Phase 3/4 existing (there must be an `EventsController`/exception handler to retarget); independent of Phase 5/6 — can run any time after Phase 4, though doing it before Polish (Phase 6) avoids re-running the full suite twice

### Within Each User Story

- Tests are written first and must fail before the corresponding implementation task
- Foundational model/interface before repository before DI registration
- Server persistence (Foundational) before anything that writes through it (US1, US2)
- Client repository/HTTP client before the service that composes them (US2: T013, T015 before T017)

### Parallel Opportunities

- T001/T002 (Setup) in parallel
- T003/T004 (Foundational model + interface) in parallel; T005 onward is sequential within Foundational
- T010, T012, T014, T016 (all US2 test-writing tasks, four different files) in parallel
- T019, T020 (US3, two different files) in parallel
- T021/T022 (Polish) in parallel

---

## Parallel Example: User Story 2

```bash
# Launch all US2 test-writing tasks together (different files):
Task: "Write failing tests in tests/FoodManager.Api.Tests/EventsControllerTests.cs"
Task: "Write failing tests in src/FoodManager.Flutter/test/services/outbox_repository_test.dart"
Task: "Write failing tests in src/FoodManager.Flutter/test/services/events_client_test.dart"
Task: "Write failing tests in src/FoodManager.Flutter/test/services/error_reporting_service_test.dart"
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Complete Phase 1: Setup
2. Complete Phase 2: Foundational (blocks everything)
3. Complete Phase 3: User Story 1
4. **STOP and VALIDATE**: trigger a real unhandled exception (including via an Alexa/Google route) and confirm `events.json` gets a `server-error` record while the caller still gets a clean error response
5. This alone already turns previously-invisible server crashes into diagnosable data — ship it

### Incremental Delivery

1. Setup + Foundational → persistence layer ready
2. Add User Story 1 → validate independently → server-side visibility (MVP)
3. Add User Story 2 → validate independently (airplane-mode test from quickstart.md) → client-side visibility, offline-durable
4. Add User Story 3 → validate independently → pipeline proven reusable for corrections-review/List Sharing later
5. Polish → full-suite run + FR-013 payload audit

---

## Notes

- [P] tasks touch different files and have no unmet dependency
- [Story] labels map every user-story-phase task back to spec.md for traceability
- Constitution Principle III is NON-NEGOTIABLE here: every implementation task has a preceding failing-test task — don't skip ahead to implementation
- US3 tasks are deliberately test-only: if the design in US1/US2 was actually kept generic, no new production code is needed to satisfy US3
