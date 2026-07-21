# Quickstart: Error Event Logging & Offline Outbox

## Verify server-side capture against a real Application Insights resource

0. Set the connection string locally via user-secrets rather than `appsettings.json` (never commit a real connection string):
   ```powershell
   cd src/FoodManager.Api
   dotnet user-secrets init   # one-time; adds a UserSecretsId to the csproj, no secret in the repo
   dotnet user-secrets set "ApplicationInsights:ConnectionString" "<connection string, e.g. from az monitor app-insights component show>"
   ```
   **Gotcha (found during testing)**: user secrets are only auto-loaded when `ASPNETCORE_ENVIRONMENT=Development` — this project has no `launchSettings.json`, and `dotnet run` defaults to `Production`, where the secret is silently ignored and `NoOpTelemetryEventSink` is used instead. Run with the environment set explicitly:
   ```powershell
   $env:ASPNETCORE_ENVIRONMENT = "Development"
   dotnet run --project src/FoodManager.Api
   ```
1. Trigger an unhandled exception in a request path (e.g., a temporary throw in a controller action during dev, or an existing endpoint edge case known to throw — a `POST /api/alexa` with `request.type: "IntentRequest"` and `intent: null` reliably triggers a real `NullReferenceException` in `AlexaController.Post` without modifying any code).
2. Confirm:
   - The caller still receives an RFC 7807 problem response (not a raw 500 crash page).
   - The Azure Portal's Application Insights resource (or `az monitor app-insights query --analytics-query "customEvents | order by timestamp desc"`) shows a new `customEvents` entry with `type: "server-error"`, a `source` custom property identifying the controller/action, and exception detail (message/type/stack trace) in the `payload` custom property. **On a newly-created resource, ingestion can take several minutes to become queryable** — absence of data after a minute or two doesn't mean something's broken; poll rather than giving up early.
   - If no connection string is configured (e.g., running locally without Azure access, or forgetting the `ASPNETCORE_ENVIRONMENT` step above), `Program.cs` registers `NoOpTelemetryEventSink` instead of `AppInsightsEventSink`/`AddApplicationInsightsTelemetry()` — the server starts normally and responds normally, and logged events are dropped rather than sent anywhere. (The Application Insights SDK itself was found not to degrade gracefully when registered unconfigured — it throws at host startup — which is why this is a conditional registration rather than relying on the SDK's own behavior; see research.md §9.) A `LogWarning` is emitted at startup in this case — check for it in the console/log output ("ApplicationInsights:ConnectionString is not configured...") to confirm the gap is visible rather than silent. `AppInsightsEventSinkTests`/`NoOpTelemetryEventSinkTests`/`ExceptionHandlerLoggingTests` verify the no-op path without needing live Azure.
3. Repeat against an Alexa or Google webhook route to confirm the same capture happens inside those handlers.

## Verify the generic events endpoint

```
POST /events
Content-Type: application/json

{ "type": "corrections-review", "payload": { "note": "placeholder future event type" } }
```

Expect `201 Created` and, with a connection string configured, a corresponding entry in Application Insights with that `type` — confirming a new event type required no endpoint change (User Story 3 / SC-005).

## Verify client-side offline capture and flush

1. Run the Flutter app on the emulator with network disabled (airplane mode / disable the AVD's network).
2. Trigger an unhandled error on-device (e.g., a temporary throw in a widget's build/callback during dev).
3. Confirm the error is written to the local outbox file immediately (inspect the app's documents directory, or add a temporary debug log of the outbox's record count) — this must succeed with no network present.
4. Re-enable network connectivity and bring the app to the foreground (or wait for the periodic flush trigger).
5. Confirm the queued record disappears from the local outbox and a corresponding `client-error` event appears in Application Insights (or, in a test/dev setup without a live connection string, confirm via the fake `ITelemetryEventSink` that it received the call).

## Verify bounded outbox eviction

1. With the device offline, enqueue enough records to exceed the configured cap (200) — e.g., temporarily lower the cap in a debug build to make this practical to exercise by hand, or drive it via the `outbox_repository_test.dart` unit tests instead of manual reproduction.
2. Confirm the oldest record is evicted first and the queue never exceeds the cap.
