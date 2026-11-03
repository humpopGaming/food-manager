using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IPlannerRepository"/>: one item per account, PK <c>USER#{id}</c> / SK
/// <c>PLANNER</c>, with the document as a text attribute and a revision for optimistic concurrency.</summary>
public class DynamoDbPlannerRepository : IPlannerRepository
{
    private const string Sk = "PLANNER";

    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbPlannerRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static string Pk(Guid accountId) => $"USER#{accountId}";

    private static Dictionary<string, AttributeValue> Key(Guid accountId) =>
        new() { ["PK"] = new AttributeValue(Pk(accountId)), ["SK"] = new AttributeValue(Sk) };

    public async Task<PlannerDocumentRecord?> GetAsync(Guid accountId)
    {
        var response = await _db.GetItemAsync(new GetItemRequest { TableName = _table, Key = Key(accountId), ConsistentRead = true });
        return response.Item is { Count: > 0 } item ? Read(item) : null;
    }

    public async Task<PlannerDocumentRecord> SaveAsync(Guid accountId, string json, long expectedRevision)
    {
        var now = DateTimeOffset.UtcNow;
        var item = Key(accountId);
        item["UserAccountId"] = new AttributeValue(accountId.ToString());
        item["Json"] = new AttributeValue(json);
        item["Revision"] = new AttributeValue { N = (expectedRevision + 1).ToString() };
        item["UpdatedAt"] = new AttributeValue(now.ToString("O"));
        var request = new PutItemRequest { TableName = _table, Item = item };
        if (expectedRevision == 0)
        {
            request.ConditionExpression = "attribute_not_exists(PK)";
        }
        else
        {
            request.ConditionExpression = "#r = :expected";
            request.ExpressionAttributeNames = new Dictionary<string, string> { ["#r"] = "Revision" };
            request.ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":expected"] = new AttributeValue { N = expectedRevision.ToString() },
            };
        }

        try
        {
            await _db.PutItemAsync(request);
        }
        catch (ConditionalCheckFailedException)
        {
            var current = await GetAsync(accountId);
            throw new PlannerConflictException(current?.Revision ?? 0);
        }
        return new PlannerDocumentRecord(json, expectedRevision + 1, now);
    }

    public Task DeleteForAccountAsync(Guid accountId) =>
        _db.DeleteItemAsync(new DeleteItemRequest { TableName = _table, Key = Key(accountId) });

    public async Task ReassignAccountAsync(Guid fromAccountId, Guid toAccountId)
    {
        if (fromAccountId == toAccountId) return;
        var source = await _db.GetItemAsync(new GetItemRequest { TableName = _table, Key = Key(fromAccountId), ConsistentRead = true });
        if (source.Item is not { Count: > 0 } item) return;

        var moved = new Dictionary<string, AttributeValue>(item)
        {
            ["PK"] = new AttributeValue(Pk(toAccountId)),
            ["UserAccountId"] = new AttributeValue(toAccountId.ToString()),
        };
        try
        {
            await _db.TransactWriteItemsAsync(new TransactWriteItemsRequest
            {
                TransactItems =
                [
                    // The target's own planner wins: this put only happens when it has none.
                    new TransactWriteItem { Put = new Put { TableName = _table, Item = moved, ConditionExpression = "attribute_not_exists(PK)" } },
                    new TransactWriteItem { Delete = new Delete { TableName = _table, Key = Key(fromAccountId) } },
                ],
            });
        }
        catch (TransactionCanceledException)
        {
            // The target already has one: just drop the source's.
            await _db.DeleteItemAsync(new DeleteItemRequest { TableName = _table, Key = Key(fromAccountId) });
        }
    }

    private static PlannerDocumentRecord Read(Dictionary<string, AttributeValue> item) => new(
        item["Json"].S,
        long.Parse(item["Revision"].N),
        DateTimeOffset.Parse(item["UpdatedAt"].S));
}
