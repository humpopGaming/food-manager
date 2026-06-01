# Data Model: Voice-Powered Home Shopping List

**Phase**: 1 — Design
**Branch**: `001-voice-shopping-list`
**Date**: 2026-05-18

---

## Entities

### 1. ShoppingItem

Represents a single item on the shopping list.

| Field | Type | Required | Notes |
|-------|------|----------|-------|
| `Id` | `Guid` | Yes | Stable identity across voice and manual operations |
| `Name` | `string` | Yes | Display name (e.g., "Milk", "Red Pepper") |
| `Quantity` | `decimal?` | No | Numeric quantity (e.g., 2.0). Null if unspecified |
| `Unit` | `string?` | No | Unit of measure (e.g., "litres", "cans", "packs"). Null if unspecified |
| `CategoryId` | `Guid` | Yes | FK to Category. Defaults to "Uncategorized" category ID |
| `Source` | `ItemSource` (enum) | Yes | `Voice` or `Manual` |
| `IsPurchased` | `bool` | Yes | Whether the item has been marked as purchased/checked off |
| `CreatedAt` | `DateTimeOffset` | Yes | UTC timestamp of creation |
| `UpdatedAt` | `DateTimeOffset` | Yes | UTC timestamp of last mutation |

**Enum: ItemSource**
```csharp
public enum ItemSource { Manual, Voice }
```

**Validation Rules**:
- `Name` must be non-empty and ≤ 100 characters
- `Quantity` must be > 0 when present
- `Unit` ≤ 50 characters when present
- `CategoryId` must reference a valid Category Id

**State Transitions**:
```
Active (IsPurchased=false) → Purchased (IsPurchased=true) → Deleted
                           ← Unpurchased (toggle back)
```

---

### 2. Category

Represents a named grouping for shopping items.

| Field | Type | Required | Notes |
|-------|------|----------|-------|
| `Id` | `Guid` | Yes | Stable identity |
| `Name` | `string` | Yes | Display name (e.g., "Dairy", "Uncategorized") |
| `DisplayOrder` | `int` | Yes | 0-based position in the list; lower = higher in list |
| `IsSystemDefault` | `bool` | Yes | If `true`, cannot be deleted or renamed |
| `CreatedAt` | `DateTimeOffset` | Yes | UTC timestamp |

**System Default Categories** (seeded in `categories.json`):

| Name | Display Order |
|------|--------------|
| Produce | 0 |
| Dairy | 1 |
| Bakery | 2 |
| Meat & Fish | 3 |
| Tinned & Jarred | 4 |
| Frozen | 5 |
| Drinks | 6 |
| Snacks | 7 |
| Household | 8 |
| Uncategorized | 9 |

**Validation Rules**:
- `Name` must be non-empty and ≤ 50 characters
- `Name` must be unique across all categories
- `DisplayOrder` must be ≥ 0
- System-default categories: `IsSystemDefault = true`; renaming and deletion are blocked at the service layer

**State Transitions**:
```
User-Created → Renamed → Deleted (items moved to Uncategorized)
System-Default → Reordered (rename/delete blocked)
```

---

### 3. VoiceAssistantConnection

Tracks the link between the app and a voice assistant account. Stored in a separate JSON file (`voice-connections.json`).

| Field | Type | Required | Notes |
|-------|------|----------|-------|
| `Id` | `Guid` | Yes | Stable identity |
| `AssistantType` | `AssistantType` (enum) | Yes | `Alexa` or `GoogleHome` |
| `IsLinked` | `bool` | Yes | Whether the OAuth link is currently active |
| `LastSyncedAt` | `DateTimeOffset?` | No | UTC timestamp of last successful voice command sync |
| `LinkedAt` | `DateTimeOffset?` | No | UTC timestamp when the account was linked |

**Enum: AssistantType**
```csharp
public enum AssistantType { Alexa, GoogleHome }
```

---

## JSON Store Files

### `shopping-list.json` (embedded seed + writable)

```json
{
  "items": [
    {
      "id": "a1b2c3d4-0001-0001-0001-000000000001",
      "name": "Milk",
      "quantity": 2.0,
      "unit": "litres",
      "categoryId": "cat-0001-dairy",
      "source": "Manual",
      "isPurchased": false,
      "createdAt": "2026-05-18T08:00:00Z",
      "updatedAt": "2026-05-18T08:00:00Z"
    },
    {
      "id": "a1b2c3d4-0002-0002-0002-000000000002",
      "name": "Baked Beans",
      "quantity": 3.0,
      "unit": "cans",
      "categoryId": "cat-0004-tinned",
      "source": "Manual",
      "isPurchased": false,
      "createdAt": "2026-05-18T08:01:00Z",
      "updatedAt": "2026-05-18T08:01:00Z"
    },
    {
      "id": "a1b2c3d4-0003-0003-0003-000000000003",
      "name": "Red Pepper",
      "quantity": null,
      "unit": null,
      "categoryId": "cat-0000-produce",
      "source": "Voice",
      "isPurchased": false,
      "createdAt": "2026-05-18T08:02:00Z",
      "updatedAt": "2026-05-18T08:02:00Z"
    }
  ]
}
```

### `categories.json` (embedded seed + writable)

```json
{
  "categories": [
    { "id": "cat-0000-produce",    "name": "Produce",         "displayOrder": 0, "isSystemDefault": true,  "createdAt": "2026-05-18T00:00:00Z" },
    { "id": "cat-0001-dairy",      "name": "Dairy",           "displayOrder": 1, "isSystemDefault": true,  "createdAt": "2026-05-18T00:00:00Z" },
    { "id": "cat-0002-bakery",     "name": "Bakery",          "displayOrder": 2, "isSystemDefault": true,  "createdAt": "2026-05-18T00:00:00Z" },
    { "id": "cat-0003-meat",       "name": "Meat & Fish",     "displayOrder": 3, "isSystemDefault": true,  "createdAt": "2026-05-18T00:00:00Z" },
    { "id": "cat-0004-tinned",     "name": "Tinned & Jarred", "displayOrder": 4, "isSystemDefault": true,  "createdAt": "2026-05-18T00:00:00Z" },
    { "id": "cat-0005-frozen",     "name": "Frozen",          "displayOrder": 5, "isSystemDefault": true,  "createdAt": "2026-05-18T00:00:00Z" },
    { "id": "cat-0006-drinks",     "name": "Drinks",          "displayOrder": 6, "isSystemDefault": true,  "createdAt": "2026-05-18T00:00:00Z" },
    { "id": "cat-0007-snacks",     "name": "Snacks",          "displayOrder": 7, "isSystemDefault": true,  "createdAt": "2026-05-18T00:00:00Z" },
    { "id": "cat-0008-household",  "name": "Household",       "displayOrder": 8, "isSystemDefault": true,  "createdAt": "2026-05-18T00:00:00Z" },
    { "id": "cat-0009-uncategorized", "name": "Uncategorized","displayOrder": 9, "isSystemDefault": true,  "createdAt": "2026-05-18T00:00:00Z" }
  ]
}
```

### `category-rules.json` (embedded, read-only — AI categorization rules)

```json
{
  "rules": [
    { "keywords": ["milk", "cheese", "yogurt", "butter", "cream", "brie", "cheddar"], "category": "Dairy" },
    { "keywords": ["bread", "bagel", "croissant", "roll", "baguette", "muffin", "loaf"], "category": "Bakery" },
    { "keywords": ["apple", "banana", "pepper", "onion", "tomato", "lettuce", "carrot", "potato", "garlic", "lemon"], "category": "Produce" },
    { "keywords": ["chicken", "beef", "pork", "salmon", "tuna", "mince", "sausage", "bacon", "ham"], "category": "Meat & Fish" },
    { "keywords": ["baked beans", "soup", "chopped tomatoes", "chickpeas", "lentils", "kidney beans", "pasta sauce"], "category": "Tinned & Jarred" },
    { "keywords": ["frozen peas", "ice cream", "frozen pizza", "fish fingers", "frozen chips"], "category": "Frozen" },
    { "keywords": ["water", "juice", "cola", "beer", "wine", "coffee", "tea", "squash"], "category": "Drinks" },
    { "keywords": ["crisps", "biscuits", "chocolate", "sweets", "nuts", "popcorn"], "category": "Snacks" },
    { "keywords": ["washing powder", "toilet roll", "bin bags", "bleach", "washing up liquid", "fabric softener"], "category": "Household" }
  ]
}
```

---

## Relationships

```
Category (1) ──────< ShoppingItem (many)
                        CategoryId → Category.Id
                        (Uncategorized is the default/fallback)
```

---

## C# Model Classes (shared between MAUI and API via FoodManager.Shared)

```csharp
// FoodManager.Shared/Models/ShoppingItem.cs
public class ShoppingItem
{
    public Guid Id { get; set; }
    public string Name { get; set; } = string.Empty;
    public decimal? Quantity { get; set; }
    public string? Unit { get; set; }
    public Guid CategoryId { get; set; }
    public ItemSource Source { get; set; }
    public bool IsPurchased { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
}

public enum ItemSource { Manual, Voice }

// FoodManager.Shared/Models/Category.cs
public class Category
{
    public Guid Id { get; set; }
    public string Name { get; set; } = string.Empty;
    public int DisplayOrder { get; set; }
    public bool IsSystemDefault { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
}

// FoodManager.Shared/Models/VoiceAssistantConnection.cs
public class VoiceAssistantConnection
{
    public Guid Id { get; set; }
    public AssistantType AssistantType { get; set; }
    public bool IsLinked { get; set; }
    public DateTimeOffset? LastSyncedAt { get; set; }
    public DateTimeOffset? LinkedAt { get; set; }
}

public enum AssistantType { Alexa, GoogleHome }
```

---

## Service Interfaces

```csharp
// IShoppingListService.cs
public interface IShoppingListService
{
    Task<IReadOnlyList<ShoppingItem>> GetAllAsync();
    Task<ShoppingItem> AddAsync(ShoppingItem item);
    Task<ShoppingItem> UpdateAsync(ShoppingItem item);
    Task DeleteAsync(Guid id);
    Task ClearPurchasedAsync();
}

// ICategoryService.cs
public interface ICategoryService
{
    Task<IReadOnlyList<Category>> GetAllOrderedAsync();
    Task<Category> AddAsync(Category category);
    Task<Category> UpdateAsync(Category category);   // rename or reorder
    Task DeleteAsync(Guid id);                        // throws if IsSystemDefault
    Task ReorderAsync(IList<Guid> orderedIds);
}

// IAiCategorizationService.cs
public interface IAiCategorizationService
{
    Task<string> SuggestCategoryAsync(string itemName);
}
```
