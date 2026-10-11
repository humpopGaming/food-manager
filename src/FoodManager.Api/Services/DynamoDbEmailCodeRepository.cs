using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IEmailCodeRepository"/> (spec 030, data-model.md): one live
/// code per address at <c>PK=EMAILCODE#{emailHash}</c>/<c>SK=META</c>, and rate counters at
/// <c>PK=RATE#{key}#{bucket}</c>/<c>SK=META</c>, both with a TTL attribute
/// (<c>ExpiresAtEpoch</c>) so abandoned items disappear. Counters and attempts use atomic
/// <c>ADD</c>/conditional updates.</summary>
public class DynamoDbEmailCodeRepository : IEmailCodeRepository
{
    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbEmailCodeRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static Dictionary<string, AttributeValue> CodeKey(string emailHash) => new()
    {
        ["PK"] = new AttributeValue($"EMAILCODE#{emailHash}"),
        ["SK"] = new AttributeValue("META"),
    };

    public async Task<EmailCodeState?> GetAsync(string emailHash)
    {
        var response = await _db.GetItemAsync(new GetItemRequest { TableName = _table, Key = CodeKey(emailHash), ConsistentRead = true });
        if (!response.IsItemSet) return null;
        var item = response.Item;
        return new EmailCodeState
        {
            EmailHash = emailHash,
            CodeHmac = item["CodeHmac"].S,
            RequestId = item["RequestId"].S,
            ExpiresAt = DateTimeOffset.FromUnixTimeSeconds(long.Parse(item["ExpiresAtUnix"].N)),
            SentAt = DateTimeOffset.FromUnixTimeSeconds(long.Parse(item["SentAtUnix"].N)),
            IssuedAt = item.TryGetValue("IssuedAtUnix", out var issued) && issued.N is not null
                ? DateTimeOffset.FromUnixTimeSeconds(long.Parse(issued.N))
                : default,
            Attempts = int.Parse(item["Attempts"].N),
            Used = item["Used"].BOOL == true,
            Salt = item.TryGetValue("Salt", out var salt) ? salt.S : string.Empty,
        };
    }

    public async Task SaveAsync(EmailCodeState state)
    {
        var item = CodeKey(state.EmailHash);
        item["CodeHmac"] = new AttributeValue(state.CodeHmac);
        item["RequestId"] = new AttributeValue(state.RequestId);
        item["Salt"] = new AttributeValue(string.IsNullOrEmpty(state.Salt) ? "-" : state.Salt);
        item["ExpiresAtUnix"] = new AttributeValue { N = state.ExpiresAt.ToUnixTimeSeconds().ToString() };
        item["SentAtUnix"] = new AttributeValue { N = state.SentAt.ToUnixTimeSeconds().ToString() };
        if (state.IssuedAt.Year >= 2000) item["IssuedAtUnix"] = new AttributeValue { N = state.IssuedAt.ToUnixTimeSeconds().ToString() };
        item["Attempts"] = new AttributeValue { N = "0" };
        item["Used"] = new AttributeValue { BOOL = false };
        // Kept an hour past expiry so a late guess still reads "expired" rather than "unknown".
        item["ExpiresAtEpoch"] = new AttributeValue { N = state.ExpiresAt.AddHours(1).ToUnixTimeSeconds().ToString() };
        await _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = item });
    }

    public async Task<int?> TryTakeAttemptAsync(string emailHash, int maxAttempts)
    {
        try
        {
            // One conditional update: the slot is taken only while Attempts is under the maximum,
            // so parallel guesses can never get past it.
            var response = await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = CodeKey(emailHash),
                UpdateExpression = "ADD Attempts :one",
                ConditionExpression = "attribute_exists(PK) AND Used = :f AND Attempts < :max",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":one"] = new AttributeValue { N = "1" },
                    [":f"] = new AttributeValue { BOOL = false },
                    [":max"] = new AttributeValue { N = maxAttempts.ToString() },
                },
                ReturnValues = ReturnValue.UPDATED_NEW,
            });
            return int.Parse(response.Attributes["Attempts"].N);
        }
        catch (ConditionalCheckFailedException)
        {
            return null;
        }
    }

    public async Task<bool> MarkResentAsync(string emailHash, string requestId, DateTimeOffset sentAt, DateTimeOffset expiresAt)
    {
        try
        {
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = CodeKey(emailHash),
                UpdateExpression = "SET RequestId = :r, SentAtUnix = :s, ExpiresAtUnix = :e, ExpiresAtEpoch = :ttl",
                ConditionExpression = "attribute_exists(PK) AND Used = :f",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":r"] = new AttributeValue(requestId),
                    [":s"] = new AttributeValue { N = sentAt.ToUnixTimeSeconds().ToString() },
                    [":e"] = new AttributeValue { N = expiresAt.ToUnixTimeSeconds().ToString() },
                    [":ttl"] = new AttributeValue { N = expiresAt.AddHours(1).ToUnixTimeSeconds().ToString() },
                    [":f"] = new AttributeValue { BOOL = false },
                },
            });
            return true;
        }
        catch (ConditionalCheckFailedException)
        {
            return false;
        }
    }

    public async Task<bool> MarkUsedAsync(string emailHash)
    {
        try
        {
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = CodeKey(emailHash),
                UpdateExpression = "SET Used = :t",
                ConditionExpression = "attribute_exists(PK) AND Used = :f",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":t"] = new AttributeValue { BOOL = true },
                    [":f"] = new AttributeValue { BOOL = false },
                },
            });
            return true;
        }
        catch (ConditionalCheckFailedException)
        {
            return false;
        }
    }

    public async Task DeleteAsync(string emailHash)
    {
        await _db.DeleteItemAsync(new DeleteItemRequest { TableName = _table, Key = CodeKey(emailHash) });
    }

    private static Dictionary<string, AttributeValue> RateKey(string key, DateTimeOffset now, TimeSpan window) => new()
    {
        ["PK"] = new AttributeValue($"RATE#{key}#{now.UtcTicks / window.Ticks}"),
        ["SK"] = new AttributeValue("META"),
    };

    public async Task<int?> TryIncrementRateAsync(string key, DateTimeOffset now, TimeSpan window, int limit)
    {
        var bucket = now.UtcTicks / window.Ticks;
        var expiresAt = new DateTimeOffset((bucket + 2) * window.Ticks, TimeSpan.Zero);
        try
        {
            var response = await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = RateKey(key, now, window),
                UpdateExpression = "ADD #c :one SET ExpiresAtEpoch = :ttl",
                // Refused requests never reach the ADD, so they use up no quota.
                ConditionExpression = "attribute_not_exists(#c) OR #c < :limit",
                ExpressionAttributeNames = new Dictionary<string, string> { ["#c"] = "Count" },
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":one"] = new AttributeValue { N = "1" },
                    [":ttl"] = new AttributeValue { N = expiresAt.ToUnixTimeSeconds().ToString() },
                    [":limit"] = new AttributeValue { N = limit.ToString() },
                },
                ReturnValues = ReturnValue.UPDATED_NEW,
            });
            return int.Parse(response.Attributes["Count"].N);
        }
        catch (ConditionalCheckFailedException)
        {
            return null;
        }
    }

    public async Task ReleaseRateAsync(string key, DateTimeOffset now, TimeSpan window)
    {
        try
        {
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = RateKey(key, now, window),
                UpdateExpression = "ADD #c :minus",
                ConditionExpression = "#c > :zero",
                ExpressionAttributeNames = new Dictionary<string, string> { ["#c"] = "Count" },
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":minus"] = new AttributeValue { N = "-1" },
                    [":zero"] = new AttributeValue { N = "0" },
                },
            });
        }
        catch (ConditionalCheckFailedException)
        {
            // already at zero (or the bucket is gone): nothing to give back
        }
    }
}
