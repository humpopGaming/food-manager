# Contract: Google Home / Dialogflow Webhook

**Endpoint**: `POST /api/google`
**Direction**: Google Dialogflow ES → FoodManager.Api
**Format**: JSON (application/json)
**Security**: Shared secret in `X-Google-Shared-Secret` header, validated in controller

---

## Request

Dialogflow ES sends a `WebhookRequest` payload when it matches an intent and has fulfillment enabled. The `FoodManager.Api` validates the shared secret header before processing.

### Headers

| Header | Description |
|--------|-------------|
| `X-Google-Shared-Secret` | Shared secret string; must match API configuration value |
| `Content-Type` | `application/json` |

### Intent: Add Item

Triggered when user says: *"Hey Google, tell Food Manager to add [quantity] [unit] of [item name]"*

**Parameters**:

| Parameter | Dialogflow Entity | Required | Example Value |
|-----------|-------------------|----------|---------------|
| `item-name` | `@sys.any` | Yes | "milk" |
| `number` | `@sys.number` | No | 2 |
| `unit` | `@sys.unit-volume` / `@sys.unit-weight` | No | "litres" |

**Request body example**:
```json
{
  "responseId": "unique-response-id-xxx",
  "session": "projects/food-manager/agent/sessions/xxx",
  "queryResult": {
    "queryText": "add 2 litres of milk",
    "intent": {
      "name": "projects/food-manager/agent/intents/xxx",
      "displayName": "Add Item"
    },
    "intentDetectionConfidence": 0.96,
    "parameters": {
      "item-name": "milk",
      "number": 2,
      "unit": "l"
    },
    "allRequiredParamsPresent": true
  }
}
```

### Intent: Edit Item

Triggered when user says: *"Hey Google, tell Food Manager to change [item name] to [quantity] [unit]"*

| Parameter | Dialogflow Entity | Required | Example Value |
|-----------|-------------------|----------|---------------|
| `item-name` | `@sys.any` | Yes | "milk" |
| `new-quantity` | `@sys.number` | No | 3 |
| `new-unit` | `@sys.unit-volume` | No | "pints" |
| `new-category` | Custom Entity | No | "Dairy" |

### Intent: Delete Item

Triggered when user says: *"Hey Google, tell Food Manager to remove [item name]"*

| Parameter | Dialogflow Entity | Required | Example Value |
|-----------|-------------------|----------|---------------|
| `item-name` | `@sys.any` | Yes | "milk" |

---

## Response

Dialogflow expects a `WebhookResponse` with `fulfillmentText` (spoken by Google Assistant) and optionally `fulfillmentMessages`.

**Success response example (Add Item)**:
```json
{
  "fulfillmentText": "I've added 2 litres of milk to your shopping list under Dairy.",
  "fulfillmentMessages": [
    {
      "text": {
        "text": ["I've added 2 litres of milk to your shopping list under Dairy."]
      }
    }
  ]
}
```

**Error response example (item not found)**:
```json
{
  "fulfillmentText": "I couldn't find milk on your shopping list. Check the app and try again.",
  "fulfillmentMessages": [
    {
      "text": {
        "text": ["I couldn't find milk on your shopping list. Check the app and try again."]
      }
    }
  ]
}
```

---

## Controller Pseudo-Code

```csharp
[ApiController]
[Route("api/google")]
public class GoogleController : ControllerBase
{
    [HttpPost]
    public async Task<IActionResult> HandleWebhook([FromBody] JsonElement payload)
    {
        // 1. Validate X-Google-Shared-Secret header
        // 2. Extract queryResult.intent.displayName and queryResult.parameters
        // 3. Route by intent name:
        //    - "Add Item"    → _shoppingListService.AddAsync(...)
        //    - "Edit Item"   → _shoppingListService.UpdateAsync(...)
        //    - "Delete Item" → _shoppingListService.DeleteAsync(...)
        // 4. Notify SignalR hub
        // 5. Return WebhookResponse JSON
    }
}
```
