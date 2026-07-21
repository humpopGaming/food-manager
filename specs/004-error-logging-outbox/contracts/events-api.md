# Contract: Generic Events Endpoint

## `POST /events`

Accepts a single event submission and sends it to the server's telemetry sink (Azure Application Insights) as a `LoggedEvent`. Generic across event types — introducing a new `type` value never requires a change to this endpoint (FR-003). This contract is unchanged by the switch to Application Insights (research.md §9) — clients see no difference in request/response shape regardless of what backs the server-side sink.

### Request

```json
{
  "type": "client-error",
  "payload": {
    "message": "string",
    "stackTrace": "string",
    "screen": "string (optional)",
    "device": {
      "model": "string",
      "osVersion": "string",
      "appVersion": "string"
    },
    "userContent": "string (optional, only when directly relevant to the crash, per FR-013)"
  }
}
```

- `type` — required, non-empty string.
- `payload` — required; any JSON value. The shape above is the convention for `client-error`; other event types define their own shape without needing endpoint changes.

### Responses

| Status | When | Body |
|---|---|---|
| `201 Created` | `type` and `payload` are present; event sent to the telemetry sink. | `{ "id": "guid" }` |
| `400 Bad Request` | `type` missing/empty, or `payload` missing. | RFC 7807 problem details, consistent with the existing global exception-handler response shape. |
| `500 Internal Server Error` | Sending to the telemetry sink itself fails (e.g., Application Insights unreachable). | RFC 7807 problem details. The server does not crash (FR-005); the client's outbox treats this the same as any other failed flush attempt — record stays queued and is retried later. Note: `TelemetryClient.TrackEvent`/`TrackException` calls are normally fire-and-forget/buffered rather than synchronously confirmed against Azure, so a `201` here means "accepted into the local telemetry buffer," not "confirmed durable in Application Insights" — see research.md §9 for why this is an accepted at-least-once tradeoff, not a stronger guarantee than the original local-persistence design gave. |

### Notes for client implementation

- The client outbox treats any non-`201` response (including network failure/timeout) as "not delivered" — the record stays queued (FR-010) and is retried on the next flush trigger.
- Delivery is at-least-once (research.md §5): a record is only removed from the client outbox after a `201` is observed for that specific send attempt. A `201` that the client fails to observe (e.g., connection dropped after the server accepted it) results in a duplicate `LoggedEvent` on the next retry — accepted for this feature per research.md §5.

## Reuse by server-side unhandled exceptions

Server-side unhandled exceptions (FR-001/FR-002) do **not** go through this HTTP endpoint — they're captured in-process by the exception-handling middleware and sent directly via the same `ITelemetryEventSink` the endpoint uses, with `type: "server-error"` and a `source` identifying the controller/action or middleware stage where the exception occurred. This keeps one sink path (`ITelemetryEventSink` → Application Insights) behind two entry points (in-process capture, and the generic HTTP endpoint for client-delivered events).
