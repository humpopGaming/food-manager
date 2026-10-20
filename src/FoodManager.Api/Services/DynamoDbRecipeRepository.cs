using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IRecipeRepository"/>. The curated index lives in one
/// partition (PK <c>RECIPEINDEX</c> / SK <c>RECIPE#{id}</c>); an account's own recipes and
/// favourites sit under its partition (PK <c>USER#{id}</c> / SK <c>RECIPEOWN#{recipeId}</c> and
/// <c>RECIPEFAV#{recipeId}</c>), so they travel with the account's other items. The recipe is one
/// JSON attribute. Index search reads the whole partition and filters in memory: fine for a small
/// curated set, not for a large one (RELEASE-CHECKLIST §7: the search index is a pre-release decision).</summary>
public class DynamoDbRecipeRepository : IRecipeRepository
{
    private const string IndexPk = "RECIPEINDEX";
    private const string IndexPrefix = "RECIPE#";
    private const string OwnPrefix = "RECIPEOWN#";
    private const string FavPrefix = "RECIPEFAV#";

    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbRecipeRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static string UserPk(Guid accountId) => $"USER#{accountId}";

    private static Dictionary<string, AttributeValue> Key(string pk, string sk) =>
        new() { ["PK"] = new AttributeValue(pk), ["SK"] = new AttributeValue(sk) };

    public async Task<RecipeSearchResult> SearchIndexAsync(RecipeSearch search)
    {
        var all = (await QueryAsync(IndexPk, IndexPrefix)).Select(ReadRecipe);
        return RecipeSearchRules.Page(all, search);
    }

    public async Task<Recipe?> GetIndexedAsync(string id)
    {
        var response = await _db.GetItemAsync(new GetItemRequest
        {
            TableName = _table,
            Key = Key(IndexPk, IndexPrefix + id),
        });
        return response.Item is { Count: > 0 } ? ReadRecipe(response.Item) : null;
    }

    public async Task UpsertIndexedAsync(Recipe recipe)
    {
        var item = Key(IndexPk, IndexPrefix + recipe.Id);
        item["Json"] = new AttributeValue(Serialize(recipe));
        await _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = item });
    }

    public async Task<IReadOnlyList<Recipe>> ListOwnAsync(Guid accountId)
    {
        var items = await QueryAsync(UserPk(accountId), OwnPrefix);
        return items.OrderByDescending(i => i["SavedAt"].S, StringComparer.Ordinal)
            .ThenBy(i => i["SK"].S, StringComparer.Ordinal)
            .Select(ReadRecipe).ToList();
    }

    public async Task SaveOwnAsync(Guid accountId, Recipe recipe)
    {
        var pk = UserPk(accountId);
        var existing = await _db.GetItemAsync(new GetItemRequest
        {
            TableName = _table,
            Key = Key(pk, OwnPrefix + recipe.Id),
            ConsistentRead = true,
        });
        var savedAt = existing.Item is { Count: > 0 } && existing.Item.TryGetValue("SavedAt", out var kept)
            ? kept.S
            : DateTime.UtcNow.ToString("O");

        var json = Serialize(recipe);
        var item = Key(pk, OwnPrefix + recipe.Id);
        item["UserAccountId"] = new AttributeValue(accountId.ToString());
        item["SavedAt"] = new AttributeValue(savedAt);
        item["Json"] = new AttributeValue(json);
        await _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = item });

        // A favourite keeps a copy of the facts, so an edit has to reach it too (only if it exists).
        try
        {
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = Key(pk, FavPrefix + recipe.Id),
                UpdateExpression = "SET #j = :json",
                ConditionExpression = "attribute_exists(PK)",
                ExpressionAttributeNames = new Dictionary<string, string> { ["#j"] = "Json" },
                ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":json"] = new AttributeValue(json) },
            });
        }
        catch (ConditionalCheckFailedException)
        {
            // Not a favourite: nothing to refresh.
        }
    }

    public async Task<bool> DeleteOwnAsync(Guid accountId, string recipeId)
    {
        var pk = UserPk(accountId);
        var response = await _db.DeleteItemAsync(new DeleteItemRequest
        {
            TableName = _table,
            Key = Key(pk, OwnPrefix + recipeId),
            ReturnValues = ReturnValue.ALL_OLD,
        });
        var existed = response.Attributes is { Count: > 0 };
        if (existed)
            await _db.DeleteItemAsync(new DeleteItemRequest { TableName = _table, Key = Key(pk, FavPrefix + recipeId) });
        return existed;
    }

    public async Task<IReadOnlyList<Recipe>> ListFavouritesAsync(Guid accountId)
    {
        var items = await QueryAsync(UserPk(accountId), FavPrefix);
        return items.OrderByDescending(i => i["FavouritedAt"].S, StringComparer.Ordinal)
            .ThenBy(i => i["SK"].S, StringComparer.Ordinal)
            .Select(ReadRecipe).ToList();
    }

    public async Task SetFavouriteAsync(Guid accountId, Recipe recipe, bool favourite)
    {
        var key = Key(UserPk(accountId), FavPrefix + recipe.Id);
        if (!favourite)
        {
            await _db.DeleteItemAsync(new DeleteItemRequest { TableName = _table, Key = key });
            return;
        }

        var item = new Dictionary<string, AttributeValue>(key)
        {
            ["UserAccountId"] = new AttributeValue(accountId.ToString()),
            ["FavouritedAt"] = new AttributeValue(DateTime.UtcNow.ToString("O")),
            ["Json"] = new AttributeValue(Serialize(recipe)),
        };
        await _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = item });
    }

    public async Task DeleteAllForAccountAsync(Guid accountId)
    {
        var pk = UserPk(accountId);
        foreach (var prefix in new[] { OwnPrefix, FavPrefix })
            foreach (var item in await QueryAsync(pk, prefix))
                await _db.DeleteItemAsync(new DeleteItemRequest { TableName = _table, Key = Key(pk, item["SK"].S) });
    }

    public async Task ReassignAccountAsync(Guid fromAccountId, Guid toAccountId)
    {
        if (fromAccountId == toAccountId) return;
        var fromPk = UserPk(fromAccountId);
        var toPk = UserPk(toAccountId);
        foreach (var prefix in new[] { OwnPrefix, FavPrefix })
        {
            foreach (var item in await QueryAsync(fromPk, prefix))
            {
                var sk = item["SK"].S;
                var target = await _db.GetItemAsync(new GetItemRequest
                {
                    TableName = _table, Key = Key(toPk, sk), ConsistentRead = true,
                });
                if (target.Item is { Count: > 0 })
                {
                    // The target's copy wins; the source's duplicate is just dropped.
                    await _db.DeleteItemAsync(new DeleteItemRequest { TableName = _table, Key = Key(fromPk, sk) });
                    continue;
                }

                var moved = new Dictionary<string, AttributeValue>(item)
                {
                    ["PK"] = new AttributeValue(toPk),
                    ["UserAccountId"] = new AttributeValue(toAccountId.ToString()),
                };
                await _db.TransactWriteItemsAsync(new TransactWriteItemsRequest
                {
                    TransactItems =
                    [
                        new TransactWriteItem { Put = new Put { TableName = _table, Item = moved } },
                        new TransactWriteItem { Delete = new Delete { TableName = _table, Key = Key(fromPk, sk) } },
                    ],
                });
            }
        }
    }

    private async Task<List<Dictionary<string, AttributeValue>>> QueryAsync(string pk, string skPrefix)
    {
        var all = new List<Dictionary<string, AttributeValue>>();
        Dictionary<string, AttributeValue>? startKey = null;
        do
        {
            var page = await _db.QueryAsync(new QueryRequest
            {
                TableName = _table,
                KeyConditionExpression = "PK = :pk AND begins_with(SK, :prefix)",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":pk"] = new AttributeValue(pk),
                    [":prefix"] = new AttributeValue(skPrefix),
                },
                ConsistentRead = true,
                ExclusiveStartKey = startKey,
            });
            all.AddRange(page.Items);
            startKey = page.LastEvaluatedKey is { Count: > 0 } ? page.LastEvaluatedKey : null;
        } while (startKey is not null);
        return all;
    }

    private static string Serialize(Recipe recipe) => JsonSerializer.Serialize(recipe, Json);

    private static Recipe ReadRecipe(Dictionary<string, AttributeValue> item) =>
        JsonSerializer.Deserialize<Recipe>(item["Json"].S, Json) ?? new Recipe();
}
