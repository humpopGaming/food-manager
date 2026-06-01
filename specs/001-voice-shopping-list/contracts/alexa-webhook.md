# Contract: Alexa Webhook

**Endpoint**: `POST /api/alexa`
**Direction**: Amazon Alexa Cloud → FoodManager.Api
**Format**: JSON (application/json)
**Security**: Request signature validation via `Alexa.NET` `RequestVerification.Verify()`

---

## Request

The Alexa cloud sends a `SkillRequest` JSON payload. The `FoodManager.Api` validates the signature and timestamp before processing.

### Headers (required for validation)

| Header | Description |
|--------|-------------|
| `SignatureCertChainUrl` | URL to the Alexa signing certificate |
| `Signature` | Base64-encoded signature of the request body |

### Intent: AddItemIntent

Triggered when user says: *"Alexa, ask Food Manager to add [quantity] [unit] of [item name] to my shopping list"*

**Slot definitions**:

| Slot | Type | Required | Example Value |
|------|------|----------|---------------|
| `ItemName` | `AMAZON.SearchQuery` | Yes | "milk" |
| `Quantity` | `AMAZON.NUMBER` | No | "2" |
| `Unit` | Custom `UnitType` | No | "litres" |

**Request body example**:
```json
{
  "version": "1.0",
  "session": { "sessionId": "amzn1.echo-api.session.xxx", "new": true },
  "request": {
    "type": "IntentRequest",
    "requestId": "amzn1.echo-api.request.xxx",
    "timestamp": "2026-05-18T10:00:00Z",
    "intent": {
      "name": "AddItemIntent",
      "confirmationStatus": "NONE",
      "slots": {
        "ItemName":  { "name": "ItemName",  "value": "milk",   "confirmationStatus": "NONE" },
        "Quantity":  { "name": "Quantity",  "value": "2",      "confirmationStatus": "NONE" },
        "Unit":      { "name": "Unit",      "value": "litres", "confirmationStatus": "NONE" }
      }
    }
  }
}
```

### Intent: EditItemIntent

Triggered when user says: *"Alexa, ask Food Manager to change [item name] to [quantity] [unit]"*

| Slot | Type | Required | Example Value |
|------|------|----------|---------------|
| `ItemName` | `AMAZON.SearchQuery` | Yes | "milk" |
| `NewQuantity` | `AMAZON.NUMBER` | No | "3" |
| `NewUnit` | Custom `UnitType` | No | "pints" |
| `NewCategory` | Custom `CategoryType` | No | "Dairy" |

### Intent: DeleteItemIntent

Triggered when user says: *"Alexa, ask Food Manager to remove [item name] from my shopping list"*

| Slot | Type | Required | Example Value |
|------|------|----------|---------------|
| `ItemName` | `AMAZON.SearchQuery` | Yes | "milk" |

---

## Response

All intents respond with an Alexa `SkillResponse` containing a spoken `outputSpeech` confirmation and no card (simplified for v1).

**Success response example (AddItemIntent)**:
```json
{
  "version": "1.0",
  "response": {
    "outputSpeech": {
      "type": "PlainText",
      "text": "I've added 2 litres of milk to your shopping list under Dairy."
    },
    "shouldEndSession": true
  }
}
```

**Error response example (item not found for Delete/Edit)**:
```json
{
  "version": "1.0",
  "response": {
    "outputSpeech": {
      "type": "PlainText",
      "text": "I couldn't find milk on your shopping list. Please check the app and try again."
    },
    "shouldEndSession": true
  }
}
```

---

## Controller Pseudo-Code

```csharp
[ApiController]
[Route("api/alexa")]
public class AlexaController : ControllerBase
{
    [HttpPost]
    public async Task<IActionResult> HandleSkillRequest()
    {
        // 1. Read raw body
        // 2. Validate Alexa signature + timestamp (reject if > 150s old)
        // 3. Deserialize SkillRequest
        // 4. Route by intent name:
        //    - "AddItemIntent"    → _shoppingListService.AddAsync(...)
        //    - "EditItemIntent"   → _shoppingListService.UpdateAsync(...)
        //    - "DeleteItemIntent" → _shoppingListService.DeleteAsync(...)
        // 5. Notify SignalR hub
        // 6. Return SkillResponse
    }
}
```
