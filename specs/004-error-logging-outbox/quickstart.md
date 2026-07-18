# Quickstart: Error Event Logging & Offline Outbox

## Verify server-side capture

1. Run the API: `dotnet run --project src/FoodManager.Api`.
2. Trigger an unhandled exception in a request path (e.g., a temporary throw in a controller action during dev, or an existing endpoint edge case known to throw).
3. Confirm:
   - The caller still receives an RFC 7807 problem response (not a raw 500 crash page).
   - `Data/events.json` (next to `shopping-list.json`) now contains a new record with `type: "server-error"`, a `source`, an `OccurredAt`, and exception detail in `payload`.
4. Repeat against an Alexa or Google webhook route to confirm the same capture happens inside those handlers.

## Verify the generic events endpoint

```
POST /events
Content-Type: application/json

{ "type": "corrections-review", "payload": { "note": "placeholder future event type" } }
```

Expect `201 Created` and a new entry in `events.json` with that `type` — confirming a new event type required no endpoint change (User Story 3 / SC-005).

## Verify client-side offline capture and flush

1. Run the Flutter app on the emulator with network disabled (airplane mode / disable the AVD's network).
2. Trigger an unhandled error on-device (e.g., a temporary throw in a widget's build/callback during dev).
3. Confirm the error is written to the local outbox file immediately (inspect the app's documents directory, or add a temporary debug log of the outbox's record count) — this must succeed with no network present.
4. Re-enable network connectivity and bring the app to the foreground (or wait for the periodic flush trigger).
5. Confirm the queued record disappears from the local outbox and a corresponding `client-error` `LoggedEvent` appears server-side in `events.json`.

## Verify bounded outbox eviction

1. With the device offline, enqueue enough records to exceed the configured cap (200) — e.g., temporarily lower the cap in a debug build to make this practical to exercise by hand, or drive it via the `outbox_repository_test.dart` unit tests instead of manual reproduction.
2. Confirm the oldest record is evicted first and the queue never exceeds the cap.
