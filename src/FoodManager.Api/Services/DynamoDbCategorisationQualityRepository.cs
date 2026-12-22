using System.Globalization;
using System.Security.Cryptography;
using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;

namespace FoodManager.Api.Services;

/// <summary>The dedicated categorisation quality table (infra/catquality-table.tf), one partition per
/// UTC day and kind so the report queries and never scans (spec 033 data-model.md):
/// <c>OUTCOME#day</c> / <c>NAME#day</c> with SK <c>receivedAt#id</c>, <c>SALT#day</c>/<c>SALT</c> and
/// <c>CAP#day</c>/<c>senderHash</c>. Rows expire by TTL on <c>ExpiresAtEpoch</c>.</summary>
public sealed class DynamoDbCategorisationQualityRepository(DynamoDbClientProvider provider)
    : ICategorisationQualityRepository
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    private readonly IAmazonDynamoDB _db = provider.Client;
    private readonly string _table = provider.TableName;

    public Task AddOutcomeAsync(StoredOutcome outcome) => PutAsync(
        $"OUTCOME#{outcome.Day:yyyy-MM-dd}", outcome.Id, outcome.ReceivedAt.UtcDateTime.ToString("O"),
        outcome.ExpiresAtEpoch, JsonSerializer.Serialize(outcome.Data, Json), senderHash: null);

    // The day only (StoredSharedName.On), in the sort key too: the id keeps it unique.
    public Task AddSharedNameAsync(StoredSharedName name) => PutAsync(
        $"NAME#{name.Day:yyyy-MM-dd}", name.Id, name.Day.ToString("yyyy-MM-dd"), name.ExpiresAtEpoch,
        JsonSerializer.Serialize(name.Data, Json), name.SenderHash);

    public async Task<IReadOnlyList<StoredOutcome>> ListOutcomesAsync(DateOnly day) =>
        (await QueryAsync($"OUTCOME#{day:yyyy-MM-dd}"))
        .Select(i => new StoredOutcome(i["Id"].S, DateTimeOffset.Parse(i["ReceivedAt"].S),
            long.Parse(i["ExpiresAtEpoch"].N), JsonSerializer.Deserialize<OutcomeData>(i["Data"].S, Json)!))
        .ToList();

    public async Task<IReadOnlyList<StoredSharedName>> ListSharedNamesAsync(DateOnly day) =>
        (await QueryAsync($"NAME#{day:yyyy-MM-dd}"))
        .Select(i => new StoredSharedName(i["Id"].S,
            DateTimeOffset.Parse(i["ReceivedAt"].S, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal),
            long.Parse(i["ExpiresAtEpoch"].N), i["SenderHash"].S,
            JsonSerializer.Deserialize<SharedNameData>(i["Data"].S, Json)!))
        .ToList();

    public async Task<byte[]> GetOrCreateSaltAsync(DateOnly day)
    {
        var key = Key($"SALT#{day:yyyy-MM-dd}", "SALT");
        var existing = await ReadSaltAsync(key);
        if (existing is not null) return existing;

        var item = new Dictionary<string, AttributeValue>(key)
        {
            ["Salt"] = new(Convert.ToBase64String(RandomNumberGenerator.GetBytes(32))),
            ["ExpiresAtEpoch"] = Number(ICategorisationQualityRepository.ShortLivedExpiry(day)),
        };
        try
        {
            await _db.PutItemAsync(new PutItemRequest
            {
                TableName = _table,
                Item = item,
                ConditionExpression = "attribute_not_exists(PK)",
            });
            return Convert.FromBase64String(item["Salt"].S);
        }
        catch (ConditionalCheckFailedException)
        {
            // Another instance created the day's salt first: use theirs.
            return await ReadSaltAsync(key) ?? throw new InvalidOperationException("The day's salt disappeared.");
        }
    }

    public async Task<bool> TryIncrementSenderAsync(DateOnly day, string senderHash, int cap)
    {
        try
        {
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = Key($"CAP#{day:yyyy-MM-dd}", senderHash),
                UpdateExpression = "ADD SendCount :one SET ExpiresAtEpoch = :ttl",
                ConditionExpression = "attribute_not_exists(SendCount) OR SendCount < :cap",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":one"] = Number(1),
                    [":cap"] = Number(cap),
                    [":ttl"] = Number(ICategorisationQualityRepository.ShortLivedExpiry(day)),
                },
            });
            return true;
        }
        catch (ConditionalCheckFailedException)
        {
            return false;
        }
    }

    /// <summary>Development against DynamoDB Local only: the deployed role may neither scan nor delete.</summary>
    public async Task ResetAsync()
    {
        Dictionary<string, AttributeValue>? start = null;
        do
        {
            var page = await _db.ScanAsync(new ScanRequest
            {
                TableName = _table,
                ProjectionExpression = "PK, SK",
                ExclusiveStartKey = start,
            });
            foreach (var item in page.Items ?? [])
                await _db.DeleteItemAsync(new DeleteItemRequest { TableName = _table, Key = item });
            start = page.LastEvaluatedKey;
        }
        while (start is { Count: > 0 });
    }

    private static Dictionary<string, AttributeValue> Key(string pk, string sk) =>
        new() { ["PK"] = new(pk), ["SK"] = new(sk) };

    private static AttributeValue Number(long value) => new() { N = value.ToString() };

    private async Task<byte[]?> ReadSaltAsync(Dictionary<string, AttributeValue> key)
    {
        var response = await _db.GetItemAsync(new GetItemRequest { TableName = _table, Key = key, ConsistentRead = true });
        return response.Item is { Count: > 0 } item ? Convert.FromBase64String(item["Salt"].S) : null;
    }

    private Task PutAsync(string pk, string id, string receivedAt, long expiresAt, string data, string? senderHash)
    {
        var item = Key(pk, $"{receivedAt}#{id}");
        item["Id"] = new(id);
        item["ReceivedAt"] = new(receivedAt);
        item["ExpiresAtEpoch"] = Number(expiresAt);
        item["Data"] = new(data);
        if (senderHash is not null) item["SenderHash"] = new(senderHash);
        return _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = item });
    }

    private async Task<List<Dictionary<string, AttributeValue>>> QueryAsync(string pk)
    {
        var items = new List<Dictionary<string, AttributeValue>>();
        Dictionary<string, AttributeValue>? start = null;
        do
        {
            var page = await _db.QueryAsync(new QueryRequest
            {
                TableName = _table,
                KeyConditionExpression = "PK = :pk",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":pk"] = new(pk) },
                ExclusiveStartKey = start,
            });
            items.AddRange(page.Items ?? []);
            start = page.LastEvaluatedKey;
        }
        while (start is { Count: > 0 });
        return items;
    }
}
