# Phase 1 Data Model: Error Event Logging & Offline Outbox

## LoggedEvent (in-flight DTO, `FoodManager.Shared/Models/LoggedEvent.cs`)

A structured record of something the server was told about — an unhandled server exception, or a client-delivered record forwarded through the generic events endpoint. **Not persisted server-side by this project's own code** — it's constructed by `EventsController`/the exception handler and passed to `ITelemetryEventSink`, which sends it to Azure Application Insights (research.md §9). Application Insights, not this repo, is the system of record from that point on.

| Field | Type | Notes |
|---|---|---|
| `Id` | `Guid` | Assigned when the DTO is constructed (client-request correlation only). App Insights assigns its own operation/telemetry ID independently on ingestion — the two are not the same identifier, and nothing in this feature relies on them matching. |
| `Type` | `string` | Non-empty; e.g. `"server-error"`, `"client-error"`. Not a closed enum — new types must not require a code change to the sink/endpoint layer (FR-003). Sent as the `TrackEvent`/`TrackException` name and as a custom property. |
| `Source` | `string` | Where it originated, e.g. `"AlexaController"`, `"GoogleController"`, `"client"`. For server-captured exceptions, the request path/controller/action. Sent as a custom property. |
| `OccurredAt` | `DateTimeOffset` | UTC. Set server-side at capture time (not trusted from client payloads, to keep ordering meaningful even if a device's clock is wrong). Application Insights additionally stamps its own ingestion timestamp; `OccurredAt` is sent as a custom property so the original capture time isn't lost to ingestion delay. |
| `Payload` | `JsonElement` (opaque) | Type-specific detail. For `server-error`: exception message, exception type name, and stack trace. For `client-error`: the client's captured error detail (see `OutboxRecord.Payload` below) plus device details. Serialized to a single JSON-string custom property at the sink boundary, unflattened (research.md §10). |

**Validation rules** (server, FR-004):
- `Type` must be present and non-empty.
- `Payload` must be present (a JSON value; may be an object or other JSON type — not schema-validated beyond "present").
- Malformed submissions (missing `type` or `payload`) are rejected with a client error response; nothing is sent to the sink.

**State/lifecycle**: Write-once, fire-and-forget to the sink. No update or delete path — this project has no mechanism to modify or remove a record after it's sent (no admin UI, per spec's out-of-scope). Retention follows Application Insights' policy, not this project's control (FR-015, updated from "indefinite").

## OutboxRecord (client-persisted, `lib/services/outbox_repository.dart`)

A pending record queued on-device, awaiting delivery to the server's events endpoint.

| Field | Type | Notes |
|---|---|---|
| `id` | `String` (uuid) | Generated on enqueue (existing `uuid` package already used elsewhere in the client). |
| `type` | `String` | Matches the `LoggedEvent.Type` this record will become server-side once delivered, e.g. `"client-error"`. Not error-specific — any future record type (e.g. a List Sharing sync operation) enqueues through the same field. |
| `payload` | `Map<String, dynamic>` | Type-specific detail. For `client-error`: error message, stack trace, screen/widget context where available, plus device details (device model, OS version, app version) and any user-entered content directly relevant to the crash (per clarified FR-013). |
| `capturedAt` | `DateTime` | Local capture time, set at enqueue. |
| `deliveryState` | enum: `pending` \| `sending` | In-memory/transient during a flush attempt; persisted state is effectively always `pending` until the record is removed on confirmed delivery — no separate "failed" state is persisted (a failed attempt just leaves it `pending` for the next trigger, per research.md §4). |

**Validation rules**:
- `type` and `payload` are required at enqueue time (mirrors the server's FR-004 requirement, enforced client-side too so a malformed record is never queued).

**State/lifecycle**:
1. **Enqueue** — written immediately on capture (FR-007), appended to the end of the ordered queue (oldest-first ordering preserved for both delivery order and eviction order).
2. **Bounded** — if enqueueing would exceed the configured cap (200 records, research.md §3), the oldest record is evicted first.
3. **Flush attempt** — on a foreground/resume or periodic trigger, records are sent in queue order (oldest first) to `POST /events`.
4. **Ack / removal** — a record is removed from the queue only after the server responds with a success status for that record (FR-011). A failed or errored attempt leaves the record in place, unchanged, for the next trigger.

## Relationship

`OutboxRecord` (client) → delivered via `POST /events` → becomes a `LoggedEvent` DTO (server) → sent to Application Insights via `ITelemetryEventSink`, with the server assigning `Id`/`OccurredAt` and wrapping the client's `payload` (plus any client-supplied detail) into its own `Payload`. The two are related by delivery, not by a shared identity — the server does not need to know a record's client-side `id` beyond what's useful for idempotency in a later iteration (see research.md §5, at-least-once for this feature). Application Insights, not this project's storage, is the durable end state of that chain.
