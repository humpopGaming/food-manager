using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IWebAuthRepository"/>: <c>PK=WEBAUTH#{kind}#{sha256(value)}</c>,
/// <c>SK=META</c>, a JSON payload, a millisecond expiry checked on read, and a native TTL attribute
/// (<c>ExpiresAtEpoch</c>) so abandoned records disappear. Consume is a single
/// <c>DeleteItem</c> with <c>ReturnValues=ALL_OLD</c>, so the read and the removal are one atomic
/// operation (same technique as <see cref="DynamoDbPendingAuthorizationRepository"/>).</summary>
public class DynamoDbWebAuthRepository : IWebAuthRepository
{
    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbWebAuthRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static Dictionary<string, AttributeValue> Key(string kind, string value) => new()
    {
        ["PK"] = new AttributeValue($"WEBAUTH#{kind}#{WebAuthCodec.Hash(value)}"),
        ["SK"] = new AttributeValue("META"),
    };

    public async Task<string> SaveStateAsync(WebAuthState state, TimeSpan? ttl = null) =>
        await SaveAsync(WebAuthCodec.StateKind, state, ttl ?? WebAuthCodec.StateTtl);

    public Task<WebAuthState?> ConsumeStateAsync(string value) => ConsumeAsync<WebAuthState>(WebAuthCodec.StateKind, value);

    public async Task<string> SaveHandoffAsync(WebAuthHandoff handoff, TimeSpan? ttl = null) =>
        await SaveAsync(WebAuthCodec.HandoffKind, handoff, ttl ?? WebAuthCodec.HandoffTtl);

    public Task<WebAuthHandoff?> ConsumeHandoffAsync(string value) => ConsumeAsync<WebAuthHandoff>(WebAuthCodec.HandoffKind, value);

    public async Task<string> SaveMergeTicketAsync(MergeTicket ticket, TimeSpan? ttl = null) =>
        await SaveAsync(WebAuthCodec.TicketKind, ticket, ttl ?? WebAuthCodec.TicketTtl);

    public Task<MergeTicket?> ConsumeMergeTicketAsync(string value) => ConsumeAsync<MergeTicket>(WebAuthCodec.TicketKind, value);

    private async Task<string> SaveAsync<T>(string kind, T payload, TimeSpan ttl)
    {
        var value = WebAuthCodec.NewValue();
        var expiresAt = DateTimeOffset.UtcNow.Add(ttl);
        var item = Key(kind, value);
        item["Payload"] = new AttributeValue(WebAuthCodec.Serialize(payload));
        item["ExpiresAtMs"] = new AttributeValue { N = expiresAt.ToUnixTimeMilliseconds().ToString() };
        // Kept an hour past expiry (TTL deletion is lazy anyway); expiry is enforced on read.
        item["ExpiresAtEpoch"] = new AttributeValue { N = expiresAt.AddHours(1).ToUnixTimeSeconds().ToString() };
        await _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = item });
        return value;
    }

    private async Task<T?> ConsumeAsync<T>(string kind, string value) where T : class
    {
        if (string.IsNullOrEmpty(value)) return null;
        DeleteItemResponse response;
        try
        {
            response = await _db.DeleteItemAsync(new DeleteItemRequest
            {
                TableName = _table,
                Key = Key(kind, value),
                ConditionExpression = "attribute_exists(PK)",
                ReturnValues = ReturnValue.ALL_OLD,
            });
        }
        catch (ConditionalCheckFailedException)
        {
            return null;
        }

        var old = response.Attributes;
        if (old is null || old.Count == 0) return null;
        if (long.Parse(old["ExpiresAtMs"].N) < DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()) return null;
        return WebAuthCodec.Deserialize<T>(old["Payload"].S);
    }
}
