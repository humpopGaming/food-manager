using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IDeviceSecretRepository"/> — PK <c>DEVICE#{deviceId}</c> /
/// SK <c>SECRET</c>. Registration is a conditional put, so only the first hash ever lands.</summary>
public class DynamoDbDeviceSecretRepository : IDeviceSecretRepository
{
    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbDeviceSecretRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static Dictionary<string, AttributeValue> Key(string deviceId) => new()
    {
        ["PK"] = new AttributeValue($"DEVICE#{deviceId}"),
        ["SK"] = new AttributeValue("SECRET"),
    };

    public async Task<string?> GetHashAsync(string deviceId)
    {
        var response = await _db.GetItemAsync(new GetItemRequest
        {
            TableName = _table,
            Key = Key(deviceId),
            ConsistentRead = true,
        });
        return response.IsItemSet && response.Item.TryGetValue("SecretHash", out var hash) ? hash.S : null;
    }

    public async Task<bool> TryRegisterAsync(string deviceId, string secretHash)
    {
        var item = Key(deviceId);
        item["SecretHash"] = new AttributeValue(secretHash);
        item["RegisteredAt"] = new AttributeValue(DateTimeOffset.UtcNow.ToString("O"));
        try
        {
            await _db.PutItemAsync(new PutItemRequest
            {
                TableName = _table,
                Item = item,
                ConditionExpression = "attribute_not_exists(PK)",
            });
            return true;
        }
        catch (ConditionalCheckFailedException)
        {
            return false;
        }
    }
}
