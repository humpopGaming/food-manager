using System.Security.Cryptography;
using System.Text;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IAppSessionTokenRepository"/> — PK
/// <c>USER#{userAccountId}</c> / SK <c>SESSIONTOKEN#{id}</c> (one item per issuance), plus
/// <c>GSI_TokenHash</c> for <see cref="ResolveAccountAsync"/>/<see cref="RevokeAsync"/>, which are
/// given only the raw token, not the user (not in the original design doc's §10 GSI4 — that GSI
/// assumed lookup by user, but the interface's actual hot path resolves by token hash on every
/// authenticated request).</summary>
public class DynamoDbAppSessionTokenRepository : IAppSessionTokenRepository
{
    private const string TokenHashIndex = "GSI_TokenHash";
    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbAppSessionTokenRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static string Pk(Guid userAccountId) => $"USER#{userAccountId}";
    private static string Sk(Guid id) => $"SESSIONTOKEN#{id}";

    public async Task<string> IssueAsync(Guid userAccountId, string? deviceId = null)
    {
        if (!string.IsNullOrEmpty(deviceId))
        {
            var existing = await _db.QueryAsync(new QueryRequest
            {
                TableName = _table,
                KeyConditionExpression = "PK = :pk AND begins_with(SK, :skPrefix)",
                FilterExpression = "DeviceId = :deviceId AND attribute_not_exists(RevokedAt)",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":pk"] = new AttributeValue(Pk(userAccountId)),
                    [":skPrefix"] = new AttributeValue("SESSIONTOKEN#"),
                    [":deviceId"] = new AttributeValue(deviceId),
                }
            });

            var now0 = DateTimeOffset.UtcNow;
            foreach (var item in existing.Items)
            {
                await _db.UpdateItemAsync(new UpdateItemRequest
                {
                    TableName = _table,
                    Key = new Dictionary<string, AttributeValue> { ["PK"] = item["PK"], ["SK"] = item["SK"] },
                    UpdateExpression = "SET RevokedAt = :now",
                    ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":now"] = new AttributeValue(now0.ToString("O")) },
                });
            }
        }

        var rawToken = GenerateToken();
        var now = DateTimeOffset.UtcNow;
        var id = Guid.NewGuid();
        var hash = Hash(rawToken);

        var item2 = new Dictionary<string, AttributeValue>
        {
            ["PK"] = new AttributeValue(Pk(userAccountId)),
            ["SK"] = new AttributeValue(Sk(id)),
            ["GSI_TokenHashPK"] = new AttributeValue(hash),
            ["Id"] = new AttributeValue(id.ToString()),
            ["UserAccountId"] = new AttributeValue(userAccountId.ToString()),
            ["TokenHash"] = new AttributeValue(hash),
            ["CreatedAt"] = new AttributeValue(now.ToString("O")),
            ["LastSeenAt"] = new AttributeValue(now.ToString("O")),
        };
        if (!string.IsNullOrEmpty(deviceId)) item2["DeviceId"] = new AttributeValue(deviceId);

        await _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = item2 });
        return rawToken;
    }

    public async Task<Guid?> ResolveAccountAsync(string rawToken)
    {
        var hash = Hash(rawToken);
        var response = await _db.QueryAsync(new QueryRequest
        {
            TableName = _table,
            IndexName = TokenHashIndex,
            KeyConditionExpression = "GSI_TokenHashPK = :hash",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":hash"] = new AttributeValue(hash) },
            Limit = 1,
        });
        if (response.Items.Count == 0) return null;

        var item = response.Items[0];
        if (item.ContainsKey("RevokedAt")) return null;

        await _db.UpdateItemAsync(new UpdateItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue> { ["PK"] = item["PK"], ["SK"] = item["SK"] },
            UpdateExpression = "SET LastSeenAt = :now",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":now"] = new AttributeValue(DateTimeOffset.UtcNow.ToString("O")) },
        });

        return Guid.Parse(item["UserAccountId"].S);
    }

    public async Task RevokeAsync(string rawToken)
    {
        var hash = Hash(rawToken);
        var response = await _db.QueryAsync(new QueryRequest
        {
            TableName = _table,
            IndexName = TokenHashIndex,
            KeyConditionExpression = "GSI_TokenHashPK = :hash",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":hash"] = new AttributeValue(hash) },
            Limit = 1,
        });
        if (response.Items.Count == 0) return;

        var item = response.Items[0];
        if (item.ContainsKey("RevokedAt")) return;

        await _db.UpdateItemAsync(new UpdateItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue> { ["PK"] = item["PK"], ["SK"] = item["SK"] },
            UpdateExpression = "SET RevokedAt = :now",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":now"] = new AttributeValue(DateTimeOffset.UtcNow.ToString("O")) },
        });
    }

    public async Task DeleteAllForAccountAsync(Guid userAccountId)
    {
        Dictionary<string, AttributeValue>? startKey = null;
        do
        {
            var page = await _db.QueryAsync(new QueryRequest
            {
                TableName = _table,
                KeyConditionExpression = "PK = :pk AND begins_with(SK, :skPrefix)",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":pk"] = new AttributeValue(Pk(userAccountId)),
                    [":skPrefix"] = new AttributeValue("SESSIONTOKEN#"),
                },
                ProjectionExpression = "PK, SK",
                ExclusiveStartKey = startKey,
            });

            foreach (var item in page.Items)
            {
                await _db.DeleteItemAsync(new DeleteItemRequest
                {
                    TableName = _table,
                    Key = new Dictionary<string, AttributeValue> { ["PK"] = item["PK"], ["SK"] = item["SK"] },
                });
            }

            startKey = page.LastEvaluatedKey is { Count: > 0 } ? page.LastEvaluatedKey : null;
        } while (startKey is not null);
    }

    public Task ReassignAccountAsync(Guid fromAccountId, Guid toAccountId) =>
        DynamoItemMover.MoveAsync(_db, _table, fromAccountId, toAccountId, "SESSIONTOKEN#");

    private static string GenerateToken()
    {
        var bytes = RandomNumberGenerator.GetBytes(32);
        return Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
    }

    private static string Hash(string rawToken)
    {
        var bytes = SHA256.HashData(Encoding.UTF8.GetBytes(rawToken));
        return Convert.ToHexString(bytes);
    }
}
