using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IPendingAuthorizationRepository"/> — PK
/// <c>PENDINGAUTH#{correlationId}</c> / SK <c>META</c>, with a native DynamoDB TTL attribute
/// (<c>ExpiresAtEpoch</c>) so abandoned linking sessions are cleaned up automatically without a
/// cron job (mirrors <see cref="DynamoDbAuthorizationCodeRepository"/>).
///
/// <see cref="ConsumeAsync"/> deletes with <c>ReturnValues=ALL_OLD</c>, so the fetch and the
/// removal are one atomic operation — two concurrent callbacks for the same correlation id can
/// never both succeed.</summary>
public class DynamoDbPendingAuthorizationRepository : IPendingAuthorizationRepository
{
    private static readonly TimeSpan DefaultTtl = TimeSpan.FromMinutes(10);
    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbPendingAuthorizationRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static string Pk(string correlationId) => $"PENDINGAUTH#{correlationId}";
    private const string Sk = "META";

    public async Task SaveAsync(string correlationId, string redirectUri, string? state, TimeSpan? ttl = null)
    {
        var expiresAt = DateTimeOffset.UtcNow + (ttl ?? DefaultTtl);

        var item = new Dictionary<string, AttributeValue>
        {
            ["PK"] = new AttributeValue(Pk(correlationId)),
            ["SK"] = new AttributeValue(Sk),
            ["CorrelationId"] = new AttributeValue(correlationId),
            ["RedirectUri"] = new AttributeValue(redirectUri),
            ["ExpiresAt"] = new AttributeValue(expiresAt.ToString("O")),
            ["ExpiresAtEpoch"] = new AttributeValue { N = expiresAt.ToUnixTimeSeconds().ToString() },
        };
        if (state is not null)
            item["State"] = new AttributeValue(state);

        await _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = item });
    }

    public async Task<PendingAuthorization?> PeekAsync(string correlationId)
    {
        var response = await _db.GetItemAsync(new GetItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(correlationId)),
                ["SK"] = new AttributeValue(Sk),
            },
            ConsistentRead = true,
        });
        if (!response.IsItemSet) return null;

        var item = response.Item;
        if (item.TryGetValue("ExpiresAt", out var expiresAt)
            && DateTimeOffset.TryParse(expiresAt.S, out var deadline)
            && deadline <= DateTimeOffset.UtcNow)
        {
            return null;
        }

        return new PendingAuthorization(
            CorrelationId: item.TryGetValue("CorrelationId", out var cid) ? cid.S : correlationId,
            RedirectUri: item["RedirectUri"].S,
            State: item.TryGetValue("State", out var state) ? state.S : null);
    }

    public async Task<PendingAuthorization?> ConsumeAsync(string correlationId)
    {
        DeleteItemResponse response;
        try
        {
            response = await _db.DeleteItemAsync(new DeleteItemRequest
            {
                TableName = _table,
                Key = new Dictionary<string, AttributeValue>
                {
                    ["PK"] = new AttributeValue(Pk(correlationId)),
                    ["SK"] = new AttributeValue(Sk),
                },
                // Conditional delete makes consume genuinely single-use: of two concurrent
                // callbacks for the same correlation id, exactly one delete succeeds and the
                // other gets ConditionalCheckFailedException (-> null below).
                ConditionExpression = "attribute_exists(PK)",
                ReturnValues = ReturnValue.ALL_OLD,
            });
        }
        catch (ConditionalCheckFailedException)
        {
            return null;
        }

        if (response.Attributes is null || response.Attributes.Count == 0)
            return null;

        var item = response.Attributes;

        // DynamoDB's TTL sweep can lag by up to ~48h, so enforce the deadline here too.
        if (item.TryGetValue("ExpiresAt", out var expiresAt)
            && DateTimeOffset.TryParse(expiresAt.S, out var deadline)
            && deadline <= DateTimeOffset.UtcNow)
        {
            return null;
        }

        return new PendingAuthorization(
            CorrelationId: item.TryGetValue("CorrelationId", out var cid) ? cid.S : correlationId,
            RedirectUri: item["RedirectUri"].S,
            State: item.TryGetValue("State", out var state) ? state.S : null);
    }
}
