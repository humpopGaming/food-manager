using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IDynamoDbErrorEventRepository"/> against the dedicated
/// errors table (contracts/error-table.md): single table, two item shapes sharing a partition —
/// PK <c>SIG#{signatureHash}</c>, SK <c>META</c> for the signature row, SK
/// <c>EVT#{occurredAt:O}#{id}</c> for each raw occurrence. No GSIs — every access pattern stays
/// within one partition by PK alone.</summary>
public class DynamoDbErrorEventRepository : IDynamoDbErrorEventRepository
{
    // Raw rows: 14 days — inside the privacy policy's disclosed ~30-day "error reports" cap.
    // Signature rows: 90 days, refreshed on every occurrence (they carry no personal data per
    // FR-010, so aren't covered by that disclosure — spec.md §Clarifications 2026-09-22).
    private static readonly TimeSpan RawTtl = TimeSpan.FromDays(14);
    private static readonly TimeSpan SignatureTtl = TimeSpan.FromDays(90);

    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbErrorEventRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static string Pk(string signatureHash) => $"SIG#{signatureHash}";
    private static string RawSk(DateTimeOffset occurredAt, Guid id) => $"EVT#{occurredAt:O}#{id}";
    private const string SignatureSk = "META";

    public async Task PutRawEventAsync(
        string signatureHash,
        Guid id,
        string source,
        string type,
        string message,
        IReadOnlyList<string> stackFrames,
        string? appVersion,
        string? platform,
        DateTimeOffset occurredAt)
    {
        var item = new Dictionary<string, AttributeValue>
        {
            ["PK"] = new AttributeValue(Pk(signatureHash)),
            ["SK"] = new AttributeValue(RawSk(occurredAt, id)),
            ["Id"] = new AttributeValue(id.ToString()),
            ["Source"] = new AttributeValue(source),
            ["Type"] = new AttributeValue(type),
            ["Message"] = new AttributeValue(string.IsNullOrEmpty(message) ? "-" : message),
            ["OccurredAt"] = new AttributeValue(occurredAt.ToString("O")),
            ["ExpiresAtEpoch"] = new AttributeValue { N = DateTimeOffset.UtcNow.Add(RawTtl).ToUnixTimeSeconds().ToString() },
        };
        if (stackFrames.Count > 0)
        {
            item["StackFrames"] = new AttributeValue { L = stackFrames.Select(f => new AttributeValue(f)).ToList() };
        }
        if (!string.IsNullOrEmpty(appVersion)) item["AppVersion"] = new AttributeValue(appVersion);
        if (!string.IsNullOrEmpty(platform)) item["Platform"] = new AttributeValue(platform);

        await _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = item });
    }

    public async Task IncrementSignatureAsync(string signatureHash, string type, string topFrames, DateTimeOffset occurredAt)
    {
        var ttlEpoch = DateTimeOffset.UtcNow.Add(SignatureTtl).ToUnixTimeSeconds().ToString();

        await _db.UpdateItemAsync(new UpdateItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(signatureHash)),
                ["SK"] = new AttributeValue(SignatureSk),
            },
            UpdateExpression =
                "ADD OccurrenceCount :one " +
                "SET LastSeenAt = :now, FirstSeenAt = if_not_exists(FirstSeenAt, :now), " +
                "#type = :type, TopFrames = :topFrames, ExpiresAtEpoch = :ttl",
            ExpressionAttributeNames = new Dictionary<string, string>
            {
                ["#type"] = "Type", // "Type" is a DynamoDB reserved keyword — can't appear unescaped in an expression.
            },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":one"] = new AttributeValue { N = "1" },
                [":now"] = new AttributeValue(occurredAt.ToString("O")),
                [":type"] = new AttributeValue(type),
                [":topFrames"] = new AttributeValue(string.IsNullOrEmpty(topFrames) ? "-" : topFrames),
                [":ttl"] = new AttributeValue { N = ttlEpoch },
            },
        });
    }
}
