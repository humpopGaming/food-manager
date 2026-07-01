# Data Model: Smart Shopping List v1

**Date**: 2026-06-30 | **Feature**: 002-v1-local-shopping-list

## Entities

### Category *(existing — no field changes)*

```csharp
// src/FoodManager.Shared/Models/Category.cs (UNCHANGED)
public record Category
{
    public Guid Id { get; init; }
    public string Name { get; init; } = string.Empty;
    public int DisplayOrder { get; init; }
    public bool IsSystemDefault { get; init; }   // true → cannot be deleted
    public DateTimeOffset CreatedAt { get; init; }
}
```

**Seeded Uncategorized category** (added to `categories.json`):
```json
{
  "id": "00000000-0000-0000-0000-000000000001",
  "name": "Uncategorized",
  "displayOrder": 9999,
  "isSystemDefault": true,
  "createdAt": "2026-01-01T00:00:00Z"
}
```

**Constraint**: `JsonCategoryService.DeleteAsync` must throw `InvalidOperationException("Cannot delete a system category.")` when `IsSystemDefault == true`.

---

### ShoppingItem *(existing — no field changes)*

```csharp
// src/FoodManager.Shared/Models/ShoppingItem.cs (UNCHANGED)
public record ShoppingItem
{
    public Guid Id { get; init; }
    public string Name { get; init; } = string.Empty;
    public Guid CategoryId { get; init; }
    public bool IsPurchased { get; init; }       // maps to strike-through state
    public ItemSource Source { get; init; }
    public decimal? Quantity { get; init; }
    public string? Unit { get; init; }
    public DateTimeOffset CreatedAt { get; init; }
    public DateTimeOffset UpdatedAt { get; init; }
}
```

**State transitions**:
- Add: `IsPurchased = false`, `CategoryId` = result of `OnnxCategorizationService`
- Tap (toggle strike-through): flip `IsPurchased`, call `UpdateAsync`
- Drag to category: update `CategoryId`, call `UpdateAsync`, record `CategoryCorrection`
- Swipe: optimistic remove from UI → undo or `DeleteAsync`

---

### CategoryCorrection *(NEW)*

```csharp
// src/FoodManager.Shared/Models/CategoryCorrection.cs
public class CategoryCorrection
{
    [PrimaryKey, AutoIncrement]
    public int Id { get; set; }

    public string ItemName { get; set; } = string.Empty;
    public Guid OriginalCategoryId { get; set; }
    public Guid CorrectedCategoryId { get; set; }
    public DateTimeOffset Timestamp { get; set; }
}
```

**Storage**: SQLite table via `sqlite-net-pcl`. Append-only in v1 — no reads except for future export. Database file at `Path.Combine(FileSystem.AppDataDirectory, "corrections.db")`.

---

## Service Interfaces

### IAiCategorizationService *(updated signature)*

```csharp
// src/FoodManager.Mobile/Services/IAiCategorizationService.cs
public interface IAiCategorizationService
{
    // Returns the CategoryId of the best-matching category.
    // Falls back to the Uncategorized category Id if confidence < threshold.
    Task<Guid> SuggestCategoryAsync(string itemName, IReadOnlyList<Category> categories);
}
```

**Breaking change from existing**: Return type changes from `string` (category name) to `Guid` (category ID). `ShoppingListViewModel` and `MockAiCategorizationService` must both be updated.

---

### ICorrectionService *(NEW)*

```csharp
// src/FoodManager.Mobile/Services/ICorrectionService.cs
public interface ICorrectionService
{
    Task RecordAsync(string itemName, Guid originalCategoryId, Guid correctedCategoryId);
}
```

---

## Embedding Cache (OnnxCategorizationService internal state)

Not a persisted entity — held in memory only:

```
Dictionary<Guid, float[]>  _categoryEmbeddings
    Key:   Category.Id
    Value: 384-dimension unit-normalised embedding vector
```

Rebuilt on startup and whenever `ICategoryService` signals a change (via a simple invalidation call on `OnnxCategorizationService`).

---

## Relationships

```
Category (1) ←── (many) ShoppingItem.CategoryId
Category (1) ←── (many) CategoryCorrection.OriginalCategoryId
Category (1) ←── (many) CategoryCorrection.CorrectedCategoryId
```

All relationships are by `Guid` reference — no foreign key enforcement at storage layer (JSON / SQLite both enforce by convention only in v1).
