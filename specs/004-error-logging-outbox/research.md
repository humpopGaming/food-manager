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
