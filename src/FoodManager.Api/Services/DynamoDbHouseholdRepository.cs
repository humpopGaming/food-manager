using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IHouseholdRepository"/> — single table, PK
/// <c>HOUSEHOLD#{id}</c> / SK <c>META</c> (data-model.md §Household). Satisfies the same
/// contract as <see cref="SqliteHouseholdRepository"/>, verified by
/// <c>HouseholdRepositoryContractTests</c>.</summary>
public class DynamoDbHouseholdRepository : IHouseholdRepository
{
    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbHouseholdRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static string Pk(Guid id) => $"HOUSEHOLD#{id}";
    private const string Sk = "META";

    public async Task<Household> CreateAsync(string name, string ownerDeviceId)
    {
        var household = new Household
        {
            Id = Guid.NewGuid(),
            CreatedAt = DateTimeOffset.UtcNow,
            Name = name,
            OwnerDeviceId = ownerDeviceId
        };

        await _db.PutItemAsync(new PutItemRequest
        {
            TableName = _table,
            Item = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(household.Id)),
                ["SK"] = new AttributeValue(Sk),
                ["Id"] = new AttributeValue(household.Id.ToString()),
                ["Name"] = new AttributeValue(household.Name),
                ["OwnerDeviceId"] = new AttributeValue(household.OwnerDeviceId),
                ["CreatedAt"] = new AttributeValue(household.CreatedAt.ToString("O")),
            }
        });

        return household;
    }

    public async Task<Household?> GetByIdAsync(Guid id)
    {
        var response = await _db.GetItemAsync(new GetItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(id)),
                ["SK"] = new AttributeValue(Sk),
            }
        });

        if (!response.IsItemSet) return null;
        return FromItem(response.Item);
    }

    public async Task UpdateNameAsync(Guid id, string name)
    {
        await _db.UpdateItemAsync(new UpdateItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(id)),
                ["SK"] = new AttributeValue(Sk),
            },
            UpdateExpression = "SET #name = :name",
            ExpressionAttributeNames = new Dictionary<string, string> { ["#name"] = "Name" },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":name"] = new AttributeValue(name) },
        });
    }

    public async Task UpdateBadgeAsync(Guid id, string color, string? textColor, string? outlineColor)
    {
        var set = new List<string> { "BadgeColor = :c" };
        var remove = new List<string>();
        var values = new Dictionary<string, AttributeValue> { [":c"] = new AttributeValue(color) };
        if (textColor is null) remove.Add("BadgeTextColor");
        else { set.Add("BadgeTextColor = :t"); values[":t"] = new AttributeValue(textColor); }
        if (outlineColor is null) remove.Add("BadgeOutlineColor");
        else { set.Add("BadgeOutlineColor = :o"); values[":o"] = new AttributeValue(outlineColor); }

        await _db.UpdateItemAsync(new UpdateItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(id)),
                ["SK"] = new AttributeValue(Sk),
            },
            UpdateExpression = "SET " + string.Join(", ", set)
                + (remove.Count > 0 ? " REMOVE " + string.Join(", ", remove) : string.Empty),
            ExpressionAttributeValues = values,
        });
    }

    public async Task DeleteAsync(Guid id)
    {
        // Idempotent by construction — DeleteItem on a non-existent key is a no-op success in DynamoDB.
        await _db.DeleteItemAsync(new DeleteItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(id)),
                ["SK"] = new AttributeValue(Sk),
            }
        });
    }

    private static Household FromItem(Dictionary<string, AttributeValue> item) => new()
    {
        Id = Guid.Parse(item["Id"].S),
        Name = item["Name"].S,
        OwnerDeviceId = item["OwnerDeviceId"].S,
        CreatedAt = DateTimeOffset.Parse(item["CreatedAt"].S),
        BadgeColor = item.TryGetValue("BadgeColor", out var color) ? color.S : null,
        BadgeTextColor = item.TryGetValue("BadgeTextColor", out var text) ? text.S : null,
        BadgeOutlineColor = item.TryGetValue("BadgeOutlineColor", out var outline) ? outline.S : null,
    };
}
