using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;

namespace FoodManager.Api.Services;

/// <summary>Re-parents the items of one kind under an account (for example its session tokens or
/// Alexa tokens) to another account, as part of an account merge (spec 030). Each item moves in its
/// own transaction (copy under the new partition, delete the old), so a retry after a partial failure
/// finds the remainder and completes it; the GSI attributes (token hashes) travel with the copy.</summary>
internal static class DynamoItemMover
{
    public static async Task MoveAsync(
        IAmazonDynamoDB db, string table, Guid fromAccountId, Guid toAccountId, string skPrefix)
    {
        var fromPk = $"USER#{fromAccountId}";
        var toPk = $"USER#{toAccountId}";
        Dictionary<string, AttributeValue>? startKey = null;
        do
        {
            var page = await db.QueryAsync(new QueryRequest
            {
                TableName = table,
                KeyConditionExpression = "PK = :pk AND begins_with(SK, :prefix)",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":pk"] = new AttributeValue(fromPk),
                    [":prefix"] = new AttributeValue(skPrefix),
                },
                ConsistentRead = true,
                ExclusiveStartKey = startKey,
            });

            foreach (var item in page.Items)
            {
                var moved = new Dictionary<string, AttributeValue>(item)
                {
                    ["PK"] = new AttributeValue(toPk),
                    ["UserAccountId"] = new AttributeValue(toAccountId.ToString()),
                };
                await db.TransactWriteItemsAsync(new TransactWriteItemsRequest
                {
                    TransactItems =
                    [
                        new TransactWriteItem { Put = new Put { TableName = table, Item = moved } },
                        new TransactWriteItem
                        {
                            Delete = new Delete
                            {
                                TableName = table,
                                Key = new Dictionary<string, AttributeValue> { ["PK"] = item["PK"], ["SK"] = item["SK"] },
                            },
                        },
                    ],
                });
            }

            startKey = page.LastEvaluatedKey is { Count: > 0 } ? page.LastEvaluatedKey : null;
        } while (startKey is not null);
    }
}
