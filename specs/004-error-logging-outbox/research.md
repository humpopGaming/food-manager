# Phase 0 Research: Error Event Logging & Offline Outbox

## 1. Client HTTP transport for the outbox flush

**Decision**: Use `dart:io`'s `HttpClient` directly for the `POST /events` call.

**Rationale**: The outbox needs exactly one capability — send a JSON body to one URL and read the status code. `dart:io` already ships this in the Flutter SDK. Adding the `http` package for a single POST call is complexity without a concrete need, which constitution Principle V (YAGNI) rules out absent a real requirement `http` uniquely satisfies (it doesn't here).

**Alternatives considered**:
- `http` package — more ergonomic API, but strictly redundant for one call site; rejected as an unjustified new dependency.
- `dio` — adds interceptors/retry/cancellation machinery this feature doesn't need (the outbox already owns its own retry loop); rejected as over-scoped for the need.

## 2. Client connectivity detection

**Decision**: Don't watch OS-level connectivity state. Instead, attempt a flush on a recurring trigger (app foreground/resume, and a periodic timer while the app is active) and treat a failed/timed-out POST as "not connected right now" — leave the record queued and try again on the next trigger.

**Rationale**: Proactive OS connectivity-change watching (`connectivity_plus` or platform channels) reports reachability of a network interface, not reachability of *this* server — a device can show "connected" on Wi-Fi with no path to the API, or vice versa on a captive portal. Attempting the actual request and reacting to its outcome is both simpler (no new dependency, satisfying Principle V) and more accurate (it's the real signal FR-009 cares about — "connectivity available" as observed by a successful send, not as reported by the OS).

**Alternatives considered**:
- `connectivity_plus` package — common choice, but adds a dependency to approximate a signal a direct request already gives for free, and can still lie (interface up, server unreachable).
- Push-based server notification of client reachability — no mechanism exists for the server to reach an unregistered device; rejected as inapplicable here.

## 3. Outbox bound and eviction (FR-014)

**Decision**: Cap the outbox at a fixed record count (200) rather than an age window. When a new record would exceed the cap, evict the single oldest queued record before enqueuing the new one.

**Rationale**: A count-based cap is simpler to reason about and test than an age-based one (no clock/timezone edge cases), and 200 comfortably covers realistic offline stretches for a low-volume signal like unhandled errors (a device would need hundreds of distinct crashes before reconnecting) without risking meaningful on-device storage growth. Oldest-first eviction matches FR-014 and keeps the most recent (most actionable) failures.

**Alternatives considered**:
- Age-based cap (e.g., drop records older than 30 days) — plausible, but adds clock-handling complexity for a scenario (30 days fully offline) that's not the common case; count-based cap already bounds worst-case storage.
- Unbounded — rejected explicitly by the clarified FR-014.

## 4. Retry/backoff strategy for flush attempts

**Decision**: No custom backoff schedule. A flush attempt runs on each trigger (foreground/resume, periodic timer while active); a failed attempt simply leaves records queued for the next trigger. The periodic timer interval itself (not a per-record backoff) is the throttle.

**Rationale**: With retries driven by app-lifecycle/timer triggers rather than continuous polling, there's no tight failure loop to back off from — the natural trigger cadence already rate-limits retry attempts. A dedicated exponential-backoff implementation would be complexity solving a problem this design doesn't have.

**Alternatives considered**:
- Exponential backoff per record — standard for high-frequency delivery systems, but this is a low-volume, non-real-time signal; rejected as unneeded complexity (Principle V).

## 5. Delivery semantics (at-least-once vs. exactly-once)

**Decision**: At-least-once delivery. The server's events endpoint persists whatever valid `{type, payload}` it receives; duplicate delivery (e.g., client resends because it didn't see the confirmation) results in a duplicate persisted event, not a rejected request.

**Rationale**: Exactly-once delivery would require idempotency keys, server-side dedup storage, and client-side record IDs threaded through the whole pipeline — real complexity for a feature whose consumer is a maintainer reading diagnostic events, where an occasional duplicate crash report is a non-issue (no admin UI/alerting is in scope per the spec, so duplicate-count accuracy isn't load-bearing yet).

**Alternatives considered**:
- Exactly-once via idempotency keys — deferred; can be layered on later (e.g., when List Sharing reuses the outbox for data where duplicates matter more) without reshaping this feature's contract.

## 6. Server-side exception capture point

**Decision**: Extend the existing `app.UseExceptionHandler(...)` middleware in `Program.cs` (currently builds an RFC 7807 problem response only) to also persist a `LoggedEvent` via `IEventRepository` before writing the response. No per-controller try/catch is added.

**Rationale**: `UseExceptionHandler` already sits above every controller action, including `AlexaController` and `GoogleController` (confirmed: neither controller currently catches exceptions itself), so this one extension point satisfies FR-001/FR-002 for the whole API surface without touching controller code. Persistence failures inside the handler are caught locally so they can't crash the middleware itself (FR-005).

**Alternatives considered**:
- Per-controller try/catch in `AlexaController`/`GoogleController` — duplicates logic per controller and would miss any future controller unless remembered every time; rejected in favor of the single cross-cutting middleware extension.

## 7. `LoggedEvent` model placement

**Decision**: Define `LoggedEvent` in `FoodManager.Shared/Models`, alongside `ShoppingItem`/`Category`/`CategoryCorrection`.

**Rationale**: Matches this project's existing convention for API-side domain models, even though (per the project's established pattern) the Flutter client doesn't share this type across the language boundary and defines its own local `OutboxRecord` representation.

**Alternatives considered**:
- Define directly under `FoodManager.Api/Models` — would be a one-off inconsistency with where every other server-side domain model already lives; rejected for consistency, not for a functional reason.

## 8. Event/outbox payload shape

**Decision**: `payload` is an opaque JSON value (`System.Text.Json.JsonElement` server-side; a `Map<String, dynamic>` client-side before encoding) rather than a fixed schema — the generic events endpoint validates only that `type` (non-empty string) and `payload` (present) exist. Each event type (error, future corrections-review, etc.) owns its own internal payload shape by convention, not by server-enforced schema.

**Rationale**: This is exactly what FR-003/User Story 3 asks for — a new event type must not require server-side schema changes. Enforcing a fixed payload schema would defeat that goal.

**Alternatives considered**:
- Per-type strongly-typed payload DTOs validated server-side — would require a new endpoint or a type registry per event type, contradicting FR-003's explicit goal.

## 9. Server-side event sink: Azure Application Insights vs. local file/DB persistence

**Decision**: Server-side captured events (both in-process unhandled exceptions and events forwarded through `POST /events`) are sent to Azure Application Insights via `TelemetryClient.TrackException`/`TrackEvent`, behind a new `ITelemetryEventSink` abstraction. No local server-side persistence (`events.json` or `events.db`) is kept.

**Rationale**: This branch's implementation already drifted once — from the originally-planned `JsonEventRepository` to an undocumented `SqliteEventRepository` — motivated by wanting the data to be inspectable with a normal client rather than by hand-editing JSON. Application Insights satisfies that same underlying need more completely: it gives queryable (KQL), retained, timestamped storage *and* a review surface (Azure Portal dashboards/alerts) for free, which directly retires this feature's explicit out-of-scope item ("any admin UI/dashboard for reviewing logged errors") instead of merely deferring it. Building and maintaining a local store only to eventually need a dashboard on top of it would be the redundant path. This is a deliberate, documented exception to constitution Principle V (YAGNI/no dependency without a concrete need) — the concrete need is exactly the review capability the spec chose not to build itself.

**Consequences accepted**:
- **New dependency**: `Microsoft.ApplicationInsights.AspNetCore` (3.1.2, OpenTelemetry-backed) is added server-side — the first Azure SDK dependency in this project. A connection string becomes required server-side configuration. **Discovered during implementation**: this SDK version does not degrade gracefully when unconfigured — `AddApplicationInsightsTelemetry()` throws at host startup (`InvalidOperationException: A connection string was not found`) if registered with no connection string present, and `TelemetryClient.TrackEvent` throws (`NullReferenceException`) if called against a `TelemetryClient` built without going through that DI registration. Neither matches the "no-ops rather than throwing" behavior this plan originally assumed. The fix actually shipped: `Program.cs` only calls `AddApplicationInsightsTelemetry()`/registers `AppInsightsEventSink` when `ApplicationInsights:ConnectionString` is non-empty; otherwise it registers `NoOpTelemetryEventSink` (`Services/NoOpTelemetryEventSink.cs`) — a trivial `ITelemetryEventSink` that drops events — so local dev/CI never touch the Application Insights SDK at all rather than relying on it to fail safely.
- **Fail-fast vs. stay-up, explicitly decided**: crashing the whole host on a missing connection string was considered and rejected — it would make an optional diagnostics dependency a hard dependency for the entire API (Alexa/Google webhook handlers, shopping-list endpoints included), which is a bigger blast radius than losing some error events, and is in tension with FR-005's intent that logging-pipeline failures must not take down the primary service. Instead, `Program.cs` logs a `LogWarning` immediately after the host builds ("ApplicationInsights:ConnectionString is not configured — ... events will be dropped") whenever no connection string is present, so the gap is loud and visible in startup logs without an outage. Local dev/CI see this warning on every run (expected, harmless); a real deployment missing the connection string sees it too and should treat it as an actionable misconfiguration.
- **Retention is no longer indefinite**: Application Insights retention is capped (90-day default, up to 730 days configurable) rather than the spec's original "indefinite" (FR-015 updated to match — see spec.md).
- **Payload is no longer arbitrary nested JSON at the sink**: App Insights custom properties are a flat `string → string` dictionary; the opaque `JsonElement` payload (research.md §8) is preserved unchanged over the wire (`POST /events` contract is untouched) but flattened at the sink boundary — see §10.
- **No client-facing change**: the outbox and `POST /events` contract are identical regardless of what's behind them, which is exactly what making the events pipeline generic (User Story 3) was for — this swap only touches the sink, not the interface.

**Alternatives considered**:
- Keep `SqliteEventRepository`/`JsonEventRepository` as the store, and build a lightweight custom viewer/export later — rejected: this is the "build it twice" path the generic-events design was meant to avoid, and this feature explicitly excludes building any such viewer.
- Application Insights *in addition to* local persistence (belt-and-braces) — rejected for now as unneeded complexity (Principle V): two write paths to keep consistent, for a feature whose only consumer is a maintainer querying one store. Revisit only if a concrete offline-server-write or Azure-outage scenario emerges.
- `Azure.Monitor.OpenTelemetry.AspNetCore` (the newer OpenTelemetry-based Azure Monitor exporter) instead of the classic `Microsoft.ApplicationInsights.AspNetCore` SDK — a reasonable alternative with the same net effect; either satisfies this decision. `Microsoft.ApplicationInsights.AspNetCore` is named here only because it's the more directly `TrackException`/`TrackEvent`-shaped API matching the `ITelemetryEventSink` abstraction below; revisit if OpenTelemetry becomes this project's broader observability direction.

## 10. Payload shape at the Application Insights boundary

**Decision**: `ITelemetryEventSink` keeps the `(type, source, JsonElement payload)` signature (matching what `IEventRepository.AppendAsync` had). Internally, `AppInsightsEventSink` serializes `payload` to a single JSON string and sends it as one custom property (e.g. `"payload"`) on the `TrackEvent`/`TrackException` call, alongside `type` and `source` as their own custom properties. No attempt is made to flatten the payload's internal structure into multiple custom properties.

**Rationale**: Application Insights custom properties are `IDictionary<string, string>` — they don't accept nested JSON natively. Flattening arbitrary nested payloads into multiple dotted-key properties (e.g. `device.model`, `device.osVersion`) would require recursive flattening logic and would break the moment a future event type nests differently, which directly fights FR-003/User Story 3's "new event type needs no server-side change" goal. Storing the whole payload as one JSON-string property keeps the sink genuinely type-agnostic — it never inspects `payload`'s shape — at the cost of losing native per-field KQL querying inside the payload (still substring/`parse_json()`-queryable in Application Insights' query language when needed). Implemented as `AppInsightsEventSink.BuildEventTelemetry` — a pure `(type, source, payload) -> EventTelemetry` function kept separate from the `TrackAsync` call that actually sends it, specifically so it's unit-testable without touching the SDK (see the testing note below).

**Testing note (discovered during implementation)**: the classic `ITelemetryChannel` fake-channel pattern used to unit-test Application Insights integrations in SDK v2.x has no equivalent in this v3/OpenTelemetry-backed package — there is no public seam to intercept what `TrackEvent` sends. `AppInsightsEventSinkTests.cs` therefore asserts telemetry shape against `BuildEventTelemetry` directly (a pure function, no SDK interaction) and only smoke-tests `TrackAsync` itself (via a `TelemetryClient` built through the same DI path `AddApplicationInsightsTelemetry()` uses) to confirm it never throws, with and without a connection string configured.

**Alternatives considered**:
- Recursive flattening into per-field custom properties — rejected: couples the sink to payload shape, contradicting §8's opaque-payload decision, for a query convenience that isn't required by any FR/SC here.
- `TrackTrace` with payload as the trace message — rejected: loses the structured `type`/`source` distinction that FR-002 asks for ("enough error detail to identify what failed and where"), which `TrackEvent`/`TrackException`'s named event + properties model preserves better.
