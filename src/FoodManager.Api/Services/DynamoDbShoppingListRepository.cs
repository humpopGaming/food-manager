using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IShoppingListRepository"/> — PK
/// <c>HOUSEHOLD#{householdId}</c> / SK <c>ITEM#{itemId}</c> (data-model.md §ShoppingItem). One
/// instance per household, constructed by <see cref="HouseholdShoppingDataFactory"/> exactly like
/// the JSON implementation — DynamoDB's own conditional writes provide the concurrency safety the
/// JSON impl needed an in-process lock for, so no lock is needed here.</summary>
public class DynamoDbShoppingListRepository : IShoppingListRepository
{
    private readonly IAmazonDynamoDB _db;
    private readonly string _table;
    private readonly Guid _householdId;

    public DynamoDbShoppingListRepository(DynamoDbClientProvider provider, Guid householdId)
    {
        _db = provider.Client;
        _table = provider.TableName;
        _householdId = householdId;
    }

    private string Pk => $"HOUSEHOLD#{_householdId}";
    private static string Sk(Guid itemId) => $"ITEM#{itemId}";
    private const string SkPrefix = "ITEM#";

    public async Task<IReadOnlyList<ShoppingItem>> GetAllAsync()
    {
        var response = await _db.QueryAsync(new QueryRequest
        {
            TableName = _table,
            KeyConditionExpression = "PK = :pk AND begins_with(SK, :skPrefix)",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":pk"] = new AttributeValue(Pk),
                [":skPrefix"] = new AttributeValue(SkPrefix),
            }
        });
        return response.Items.Select(FromItem).ToList();
    }

    public async Task<ShoppingItem> AddAsync(ShoppingItem item)
    {
        var now = DateTimeOffset.UtcNow;
        var toAdd = item with { Id = Guid.NewGuid(), CreatedAt = now, UpdatedAt = now };
        await _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = ToItem(toAdd) });
        return toAdd;
    }

    public async Task<ShoppingItem> AddWithIdAsync(ShoppingItem item)
    {
        var now = DateTimeOffset.UtcNow;
        var toAdd = item with { CreatedAt = now, UpdatedAt = now };
        await _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = ToItem(toAdd) });
        return toAdd;
    }

    public async Task<ShoppingItem> UpdateAsync(ShoppingItem item)
    {
        var existing = await GetByIdAsync(item.Id) ?? throw new KeyNotFoundException($"Item {item.Id} not found.");
        var updated = item with { CreatedAt = existing.CreatedAt, UpdatedAt = DateTimeOffset.UtcNow };
        await _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = ToItem(updated) });
        return updated;
    }

    public async Task CategoriseVoiceItemAsync(Guid id, string name, Guid categoryId)
    {
        try
        {
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = new Dictionary<string, AttributeValue> { ["PK"] = new AttributeValue(Pk), ["SK"] = new AttributeValue(Sk(id)) },
                UpdateExpression = "SET CategoryId = :category, UpdatedAt = :now",
                // A missing Item fails the condition too, so this never creates one.
                ConditionExpression = "#source = :voice AND CategoryId = :uncategorised AND #name = :name",
                ExpressionAttributeNames = new Dictionary<string, string> { ["#source"] = "Source", ["#name"] = "Name" },
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":category"] = new AttributeValue(categoryId.ToString()),
                    [":now"] = new AttributeValue(DateTimeOffset.UtcNow.ToString("O")),
                    [":voice"] = new AttributeValue(ItemSource.Voice.ToString()),
                    [":uncategorised"] = new AttributeValue(IShoppingListRepository.UncategorizedId.ToString()),
                    [":name"] = new AttributeValue(name),
                },
            });
        }
        catch (ConditionalCheckFailedException)
        {
            // Deleted, categorised, renamed or typed over since the app saw it.
        }
    }

    public async Task DeleteAsync(Guid id)
    {
        var existing = await GetByIdAsync(id) ?? throw new KeyNotFoundException($"Item {id} not found.");
        await _db.DeleteItemAsync(new DeleteItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue> { ["PK"] = new AttributeValue(Pk), ["SK"] = new AttributeValue(Sk(id)) }
        });
    }

    public async Task ClearPurchasedAsync()
    {
        var all = await GetAllAsync();
        foreach (var item in all.Where(i => i.IsPurchased))
        {
            await _db.DeleteItemAsync(new DeleteItemRequest
            {
                TableName = _table,
                Key = new Dictionary<string, AttributeValue> { ["PK"] = new AttributeValue(Pk), ["SK"] = new AttributeValue(Sk(item.Id)) }
            });
        }
    }

    private async Task<ShoppingItem?> GetByIdAsync(Guid id)
    {
        var response = await _db.GetItemAsync(new GetItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue> { ["PK"] = new AttributeValue(Pk), ["SK"] = new AttributeValue(Sk(id)) }
        });
        return response.IsItemSet ? FromItem(response.Item) : null;
    }

    private Dictionary<string, AttributeValue> ToItem(ShoppingItem item)
    {
        var dict = new Dictionary<string, AttributeValue>
        {
            ["PK"] = new AttributeValue(Pk),
            ["SK"] = new AttributeValue(Sk(item.Id)),
            ["Id"] = new AttributeValue(item.Id.ToString()),
            ["Name"] = new AttributeValue(item.Name),
            ["CategoryId"] = new AttributeValue(item.CategoryId.ToString()),
            ["Source"] = new AttributeValue(item.Source.ToString()),
            ["IsPurchased"] = new AttributeValue { BOOL = item.IsPurchased },
            ["IsStruck"] = new AttributeValue { BOOL = item.IsStruck },
            ["CreatedAt"] = new AttributeValue(item.CreatedAt.ToString("O")),
            ["UpdatedAt"] = new AttributeValue(item.UpdatedAt.ToString("O")),
        };
        if (item.Quantity is decimal qty) dict["Quantity"] = new AttributeValue { N = qty.ToString(System.Globalization.CultureInfo.InvariantCulture) };
        if (item.Unit is not null) dict["Unit"] = new AttributeValue(item.Unit);
        if (item.Note is not null) dict["Note"] = new AttributeValue(item.Note);
        if (item.CheckedAt is DateTimeOffset checkedAt) dict["CheckedAt"] = new AttributeValue(checkedAt.ToString("O"));
        return dict;
    }

    private static ShoppingItem FromItem(Dictionary<string, AttributeValue> item) => new()
    {
        Id = Guid.Parse(item["Id"].S),
        Name = item["Name"].S,
        Quantity = item.TryGetValue("Quantity", out var qty) ? decimal.Parse(qty.N, System.Globalization.CultureInfo.InvariantCulture) : null,
        Unit = item.TryGetValue("Unit", out var unit) ? unit.S : null,
        CategoryId = Guid.Parse(item["CategoryId"].S),
        Source = Enum.Parse<ItemSource>(item["Source"].S),
        IsPurchased = item["IsPurchased"].BOOL ?? false,
        IsStruck = item.TryGetValue("IsStruck", out var isStruck) && (isStruck.BOOL ?? false),
        Note = item.TryGetValue("Note", out var note) ? note.S : null,
        CheckedAt = item.TryGetValue("CheckedAt", out var checkedAt) ? DateTimeOffset.Parse(checkedAt.S) : null,
        CreatedAt = DateTimeOffset.Parse(item["CreatedAt"].S),
        UpdatedAt = DateTimeOffset.Parse(item["UpdatedAt"].S),
    };
}
