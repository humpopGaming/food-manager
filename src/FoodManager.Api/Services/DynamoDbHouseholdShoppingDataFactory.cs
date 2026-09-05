using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IHouseholdShoppingDataFactory"/> — replaces
/// <see cref="HouseholdShoppingDataFactory"/>'s per-household JSON-file directories with
/// per-household DynamoDB item groups under the same single table (data-model.md). No
/// in-process cache/lock is needed for correctness (DynamoDB's own conditional writes handle
/// concurrency), unlike the JSON implementation's <c>ConcurrentDictionary</c>-per-household
/// pattern (contracts/repository-contracts.md).</summary>
public class DynamoDbHouseholdShoppingDataFactory : IHouseholdShoppingDataFactory
{
    private readonly DynamoDbClientProvider _provider;

    public DynamoDbHouseholdShoppingDataFactory(DynamoDbClientProvider provider)
    {
        _provider = provider;
    }

    public IShoppingListRepository CreateShoppingListRepository(Guid householdId) =>
        new DynamoDbShoppingListRepository(_provider, householdId);

    public ICategoryRepository CreateCategoryRepository(Guid householdId) =>
        new DynamoDbCategoryRepository(_provider, householdId);

    public async Task SeedAsync(Guid householdId, IReadOnlyList<ShoppingItemDto> items, IReadOnlyList<CategoryDto> categories)
    {
        var now = DateTimeOffset.UtcNow;
        var categoryRepository = (DynamoDbCategoryRepository)CreateCategoryRepository(householdId);
        foreach (var c in categories)
        {
            await categoryRepository.PutAsync(new Category
            {
                Id = c.Id,
                Name = c.Name,
                DisplayOrder = c.DisplayOrder,
                IsSystemDefault = c.IsSystemDefault,
                CreatedAt = now,
            });
        }

        var shoppingListRepository = CreateShoppingListRepository(householdId);
        foreach (var dto in items)
        {
            var source = Enum.TryParse<ItemSource>(dto.Source, ignoreCase: true, out var parsed) ? parsed : ItemSource.Manual;
            await shoppingListRepository.AddWithIdAsync(new ShoppingItem
            {
                Id = dto.Id,
                Name = dto.Name,
                Quantity = dto.Quantity,
                Unit = dto.Unit,
                CategoryId = dto.CategoryId,
                Source = source,
                IsPurchased = dto.IsPurchased,
                CreatedAt = dto.CreatedAt,
                UpdatedAt = dto.UpdatedAt,
            });
        }
    }

    public async Task DeleteDataAsync(Guid householdId)
    {
        var pk = $"HOUSEHOLD#{householdId}";
        var response = await _provider.Client.QueryAsync(new QueryRequest
        {
            TableName = _provider.TableName,
            KeyConditionExpression = "PK = :pk",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":pk"] = new AttributeValue(pk) },
        });

        // Deletes every item under this household's PK — Household/Membership/Invite/ShoppingItem/
        // Category rows all share the partition, matching the JSON factory's "delete the whole
        // household directory" semantics (spec 006 FR-022).
        foreach (var item in response.Items)
        {
            await _provider.Client.DeleteItemAsync(new DeleteItemRequest
            {
                TableName = _provider.TableName,
                Key = new Dictionary<string, AttributeValue> { ["PK"] = item["PK"], ["SK"] = item["SK"] },
            });
        }
    }
}
