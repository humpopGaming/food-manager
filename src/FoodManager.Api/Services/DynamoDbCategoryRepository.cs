using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="ICategoryRepository"/> — PK
/// <c>HOUSEHOLD#{householdId}</c> / SK <c>CATEGORY#{categoryId}</c> (data-model.md §Category).
/// Read-only, like <see cref="JsonCategoryRepository"/> — categories are seeded once at household
/// creation (<see cref="IHouseholdShoppingDataFactory.SeedAsync"/>) and never modified through
/// this interface.</summary>
public class DynamoDbCategoryRepository : ICategoryRepository
{
    private readonly IAmazonDynamoDB _db;
    private readonly string _table;
    private readonly Guid _householdId;

    public DynamoDbCategoryRepository(DynamoDbClientProvider provider, Guid householdId)
    {
        _db = provider.Client;
        _table = provider.TableName;
        _householdId = householdId;
    }

    private string Pk => $"HOUSEHOLD#{_householdId}";
    private static string Sk(Guid categoryId) => $"CATEGORY#{categoryId}";
    private const string SkPrefix = "CATEGORY#";

    public async Task<IReadOnlyList<Category>> GetAllAsync()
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

    public async Task<Category?> GetByNameAsync(string name)
    {
        var all = await GetAllAsync();
        return all.FirstOrDefault(c => c.Name.Equals(name, StringComparison.OrdinalIgnoreCase));
    }

    public async Task<Category?> GetByIdAsync(Guid id)
    {
        var response = await _db.GetItemAsync(new GetItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue> { ["PK"] = new AttributeValue(Pk), ["SK"] = new AttributeValue(Sk(id)) }
        });
        return response.IsItemSet ? FromItem(response.Item) : null;
    }

    /// <summary>Writes one category — not part of <see cref="ICategoryRepository"/> (which is
    /// read-only), but needed by <see cref="DynamoDbHouseholdShoppingDataFactory.SeedAsync"/> to
    /// actually create the rows this repository reads (and by contract tests, which seed data
    /// through this same write path — see CategoryRepositoryContractTests).</summary>
    public async Task PutAsync(Category category)
    {
        await _db.PutItemAsync(new PutItemRequest
        {
            TableName = _table,
            Item = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk),
                ["SK"] = new AttributeValue(Sk(category.Id)),
                ["Id"] = new AttributeValue(category.Id.ToString()),
                ["Name"] = new AttributeValue(category.Name),
                ["DisplayOrder"] = new AttributeValue { N = category.DisplayOrder.ToString() },
                ["IsSystemDefault"] = new AttributeValue { BOOL = category.IsSystemDefault },
                ["CreatedAt"] = new AttributeValue(category.CreatedAt.ToString("O")),
            }
        });
    }

    private static Category FromItem(Dictionary<string, AttributeValue> item) => new()
    {
        Id = Guid.Parse(item["Id"].S),
        Name = item["Name"].S,
        DisplayOrder = int.Parse(item["DisplayOrder"].N),
        IsSystemDefault = item["IsSystemDefault"].BOOL ?? false,
        CreatedAt = DateTimeOffset.Parse(item["CreatedAt"].S),
    };
}
