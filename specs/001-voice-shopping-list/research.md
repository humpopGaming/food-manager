# Research: Voice-Powered Home Shopping List

**Phase**: 0 — Research & Decisions
**Branch**: `001-voice-shopping-list`
**Date**: 2026-05-18

---

## 1. Voice Assistant Integration Architecture

### Decision
Amazon Alexa and Google Home each have their own cloud-side NLU that turns spoken phrases into structured intents. Both platforms deliver these intents to our backend via an **HTTPS webhook (POST)**. Our ASP.NET Core Web API receives these webhooks, performs the requested mutation on the JSON data store, and pushes the update to the MAUI app via SignalR.

```
[User speaks] → [Alexa Cloud / Google Cloud NLU]
                        ↓  HTTPS POST (intent + slots)
              [FoodManager.Api ASP.NET Core]
                        ↓
          [JsonShoppingListRepository] + [SignalR Hub]
                        ↓
              [FoodManager.Mobile MAUI App]
```

### Rationale
Webhook-first architecture keeps our API stateless (beyond the JSON file) and avoids polling. Both platforms require a publicly accessible HTTPS endpoint — local development uses ngrok or VS Dev Tunnels.

### Alternatives Considered
- **Polling from MAUI app**: Rejected — would not meet the ≤5s update requirement without impractical poll frequency.
- **Direct MQTT**: Rejected — adds broker infrastructure; SignalR is already available through ASP.NET Core.

---

## 2. Alexa Skills Kit Integration

### Decision
Use the `Alexa.NET` NuGet package (by timheuer) to handle `SkillRequest`/`SkillResponse` deserialization, intent routing, and response building in the `AlexaController`.

### Key Implementation Notes
- **Endpoint**: `POST /api/alexa` — must be registered in Alexa Developer Console as the Skill endpoint.
- **Request format**: `SkillRequest` object with `request.type = "IntentRequest"` and `request.intent.name` (e.g., `"AddItemIntent"`) and `request.intent.slots` (e.g., `ItemName`, `Quantity`).
- **Signature validation**: Required by Alexa. `Alexa.NET` provides `RequestVerification.Verify(request, headers, body)`. Skipping this is a security violation.
- **Timestamp check**: Requests older than 150 seconds must be rejected to prevent replay attacks.
- **Intents required**:
  - `AddItemIntent` — slots: `ItemName` (required), `Quantity` (optional), `Unit` (optional)
  - `EditItemIntent` — slots: `ItemName` (required), `NewQuantity` (optional), `NewCategory` (optional)
  - `DeleteItemIntent` — slots: `ItemName` (required)
  - `AMAZON.HelpIntent`, `AMAZON.CancelIntent`, `AMAZON.StopIntent` — built-in, required for certification

### Rationale
`Alexa.NET` is the de-facto community standard for C#; eliminates writing raw JSON deserialization and response builders manually.

### Alternatives Considered
- **Raw `System.Text.Json` deserialization**: Rejected — Alexa request/response schema is complex; manual implementation is error-prone and not maintainable.

---

## 3. Google Actions / Google Home Integration

### Decision
Use **Conversational Actions** with Dialogflow ES for NLU. The fulfillment webhook receives a `WebhookRequest` JSON payload. Deserialize manually with `System.Text.Json` (no suitable official C# NuGet for Dialogflow fulfillment webhooks).

### Key Implementation Notes
- **Endpoint**: `POST /api/google` — registered as Dialogflow fulfillment webhook URL.
- **Request format**: JSON with `queryResult.intent.displayName` (e.g., `"Add Item"`) and `queryResult.parameters` dictionary (e.g., `item-name`, `number`, `unit`).
- **Response format**: JSON `{ "fulfillmentText": "...", "fulfillmentMessages": [...] }`.
- **Security**: No built-in signature verification. Mitigate by requiring a shared secret in a custom header, validated in the controller.
- **Intents required** (mirroring Alexa):
  - `Add Item` — parameters: `item-name`, `number`, `unit`
  - `Edit Item` — parameters: `item-name`, `new-quantity`, `new-category`
  - `Delete Item` — parameters: `item-name`

### Rationale
Dialogflow's NLU is powerful for handling natural language variations (e.g., "add 2 litres of milk" → `item-name=milk, number=2, unit=litre`). Manual deserialization is straightforward for this payload structure.

### Alternatives Considered
- **Google Actions SDK v3 (direct)**: Considered but Dialogflow ES is more mature for shopping-domain entity extraction and has a visual training console.
- **Google.Cloud.Dialogflow.V2 NuGet (gRPC)**: Rejected — designed for the Dialogflow management API, not fulfillment webhooks; adds unnecessary gRPC dependency.

---

## 4. Real-Time Push: SignalR

### Decision
Use `Microsoft.AspNetCore.SignalR` (server) and `Microsoft.AspNetCore.SignalR.Client` (MAUI client) for real-time list updates. The API pushes updates to all connected clients after any voice-triggered mutation.

### Key Implementation Notes
- **Hub**: `ShoppingHub` at `/hubs/shopping`. Methods: `BroadcastItemAdded`, `BroadcastItemUpdated`, `BroadcastItemDeleted`, `BroadcastCategoryChanged`.
- **MAUI client**: `HubConnectionBuilder.WithUrl(...).WithAutomaticReconnect(new[] { TimeSpan.FromSeconds(2), TimeSpan.FromSeconds(5), TimeSpan.FromSeconds(10), TimeSpan.FromSeconds(30) }).Build()`
- **Registration order**: All `connection.On<T>(...)` handlers must be registered **before** `await connection.StartAsync()`.
- **UI thread dispatch**: Handlers execute on a background thread; use `MainThread.BeginInvokeOnMainThread(...)` to update ObservableCollections safely.

### Rationale
SignalR is natively supported in ASP.NET Core; no additional infrastructure (broker, queue) needed for v1 scale (single user).

### Alternatives Considered
- **Polling**: Rejected — polling interval would need to be ≤5s to meet SLA, producing unnecessary server load.
- **Firebase Cloud Messaging (FCM)**: Considered for Android push — rejected because it requires a round-trip through Google's servers, adds auth complexity, and FCM delivery is not guaranteed within 5 seconds.
- **WebSockets (raw)**: Rejected — SignalR provides reconnection, protocol negotiation, and fallback out of the box; no benefit to raw WebSockets.

---

## 5. JSON File Storage in .NET MAUI

### Decision
Use `System.Text.Json` with `FileSystem.AppDataDirectory` for writable runtime storage. Initial data is seeded from embedded resources on first launch.

### Key Implementation Notes
- **Seed check**: On `JsonShoppingListService` construction, check `File.Exists(dataPath)`. If false, copy the embedded `shopping-list.json` resource to `AppDataDirectory`.
- **Embedded resource**: Set `Build Action = EmbeddedResource` in the MAUI `.csproj`. Access via `Assembly.GetExecutingAssembly().GetManifestResourceStream("FoodManager.Mobile.Resources.Data.shopping-list.json")`.
- **Thread safety**: `SemaphoreSlim(1, 1)` wraps all read/write operations to prevent concurrent file corruption from SignalR background thread + UI thread.
- **Serialization options**: `new JsonSerializerOptions { WriteIndented = true, PropertyNameCaseInsensitive = true }`.

### Rationale
`System.Text.Json` is built into .NET; no extra NuGet, no licensing concern. Embedded resources are bundled into the app binary ensuring mock data is always available.

### Alternatives Considered
- **SQLite via sqlite-net-pcl** (Constitution default): Deferred by explicit product decision — JSON is simpler for the mock data phase and allows the team to iterate on the data shape without schema migrations.
- **Preferences API**: Rejected — suitable only for key-value pairs, not collections.
- **In-memory only**: Rejected — data would not survive app restarts.

---

## 6. AI Categorization (v1: Rule-Based Mock)

### Decision
Implement `IAiCategorizationService` with a `MockAiCategorizationService` backed by a hardcoded keyword-to-category JSON lookup table. The interface is designed so a real AI implementation (Azure OpenAI, on-device ML) can be swapped in later with zero changes to consuming ViewModels.

### Key Implementation Notes
- **Lookup file**: `category-rules.json` — array of `{ "keywords": ["milk", "cheese", "yogurt"], "category": "Dairy" }` entries.
- **Matching**: Lowercase item name is checked against each keyword list; first match wins. If no match, returns `"Uncategorized"`.
- **Baseline categories** (system-default, non-deletable): Dairy, Bakery, Produce, Meat & Fish, Tinned & Jarred, Frozen, Drinks, Snacks, Household, Uncategorized.
- **Interface**:
  ```csharp
  public interface IAiCategorizationService
  {
      Task<string> SuggestCategoryAsync(string itemName);
  }
  ```

### Rationale
YAGNI: real AI integration involves API keys, costs, and latency. For mock data phase, a JSON lookup is functionally equivalent for demonstration and testing.

### Alternatives Considered
- **Azure OpenAI (GPT-4o)**: Planned for v2 — excellent category accuracy but requires deployment, cost management, and adds network latency to the manual add flow.
- **ML.NET on-device model**: Rejected for v1 — requires training data and model packaging; overkill for mock phase.
- **Hardcoded C# dictionary**: Rejected — JSON file is editable without recompiling, making it easier to tune categories during development.

---

## 7. Cross-Platform Build Strategy (Android-Only v1)

### Decision
Create the MAUI project targeting Android only. The `FoodManager.Mobile.csproj` will include `<TargetFrameworks>net9.0-android</TargetFrameworks>`. When iOS is added, the target framework string expands to include `net9.0-ios` with zero code changes needed.

### Key Implementation Notes
- All shared code lives in `Models/`, `ViewModels/`, `Services/` — no Android-specific code unless platform API is required.
- `Platforms/Android/` contains only `MainActivity.cs` and `MainApplication.cs` (MAUI boilerplate).
- CI must build `net9.0-android` target; iOS build gate is waived for v1 (documented deviation from Constitution I).

### Rationale
Android-first accelerates delivery; MAUI's architecture means iOS is added by changing one line in the project file.

---

## Resolved Unknowns Summary

| Unknown | Resolution |
|---------|-----------|
| How does Alexa call our API? | HTTPS webhook POST to `POST /api/alexa`; use `Alexa.NET` NuGet |
| How does Google Home call our API? | Dialogflow ES fulfillment webhook POST to `POST /api/google`; manual JSON deserialization |
| How do voice changes reach the MAUI app within 5s? | SignalR hub at `/hubs/shopping`; `Microsoft.AspNetCore.SignalR.Client` in MAUI |
| Where is data stored (no DB)? | `FileSystem.AppDataDirectory` JSON files; seeded from embedded resources |
| How is AI categorization done for v1? | Mock rule-based JSON keyword lookup via `MockAiCategorizationService` |
| iOS exclusion strategy | Android-only `TargetFrameworks` in `.csproj`; iOS added later with no code changes |
