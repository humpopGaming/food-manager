using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IMembershipRepository"/> — PK <c>HOUSEHOLD#{id}</c> / SK
/// <c>MEMBER#{deviceId}</c>. No GSI needed: every method in the interface is scoped by
/// householdId (there is no "find a device's households" access pattern in the real interface —
/// data-model.md's original GSI1 assumption was wrong, corrected here after reading the actual
/// interface, which keys membership by device, not by a UserAccountId that this model doesn't
/// have).</summary>
public class DynamoDbMembershipRepository : IMembershipRepository
{
    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbMembershipRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static string Pk(Guid householdId) => $"HOUSEHOLD#{householdId}";
    private static string Sk(string deviceId) => $"MEMBER#{deviceId}";
    private const string SkPrefix = "MEMBER#";

    public async Task<Membership> CreateAsync(Guid householdId, string deviceId, string label)
    {
        var membership = new Membership
        {
            Id = Guid.NewGuid(),
            HouseholdId = householdId,
            DeviceId = deviceId,
            Label = label,
            JoinedAt = DateTimeOffset.UtcNow,
        };

        await _db.PutItemAsync(new PutItemRequest
        {
            TableName = _table,
            Item = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(householdId)),
                ["SK"] = new AttributeValue(Sk(deviceId)),
                ["Id"] = new AttributeValue(membership.Id.ToString()),
                ["HouseholdId"] = new AttributeValue(householdId.ToString()),
                ["DeviceId"] = new AttributeValue(deviceId),
                ["Label"] = new AttributeValue(label),
                ["JoinedAt"] = new AttributeValue(membership.JoinedAt.ToString("O")),
            }
        });

        return membership;
    }

    public async Task<bool> ExistsAsync(Guid householdId, string deviceId)
    {
        var response = await _db.GetItemAsync(new GetItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(householdId)),
                ["SK"] = new AttributeValue(Sk(deviceId)),
            }
        });
        return response.IsItemSet;
    }

    public async Task<IReadOnlyList<Membership>> GetAllForHouseholdAsync(Guid householdId)
    {
        var response = await _db.QueryAsync(new QueryRequest
        {
            TableName = _table,
            KeyConditionExpression = "PK = :pk AND begins_with(SK, :skPrefix)",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":pk"] = new AttributeValue(Pk(householdId)),
                [":skPrefix"] = new AttributeValue(SkPrefix),
            }
        });

        return response.Items.Select(FromItem).ToList();
    }

    public async Task DeleteAsync(Guid householdId, string deviceId)
    {
        await _db.DeleteItemAsync(new DeleteItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(householdId)),
                ["SK"] = new AttributeValue(Sk(deviceId)),
            }
        });
    }

    public async Task RekeyAsync(Guid householdId, string oldKey, string newKey)
    {
        if (oldKey == newKey) return;
        var old = await _db.GetItemAsync(new GetItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue> { ["PK"] = new AttributeValue(Pk(householdId)), ["SK"] = new AttributeValue(Sk(oldKey)) },
            ConsistentRead = true,
        });
        if (!old.IsItemSet) return;

        var moved = new Dictionary<string, AttributeValue>(old.Item)
        {
            ["SK"] = new AttributeValue(Sk(newKey)),
            ["DeviceId"] = new AttributeValue(newKey),
        };
        try
        {
            await _db.TransactWriteItemsAsync(new TransactWriteItemsRequest
            {
                TransactItems =
                [
                    new TransactWriteItem { Put = new Put { TableName = _table, Item = moved, ConditionExpression = "attribute_not_exists(PK)" } },
                    new TransactWriteItem { Delete = new Delete { TableName = _table, Key = new Dictionary<string, AttributeValue> { ["PK"] = old.Item["PK"], ["SK"] = old.Item["SK"] } } },
                ],
            });
        }
        catch (TransactionCanceledException)
        {
            // The new key already exists: just drop the old row.
            await DeleteAsync(householdId, oldKey);
        }
    }

    private static Membership FromItem(Dictionary<string, AttributeValue> item) => new()
    {
        Id = Guid.Parse(item["Id"].S),
        HouseholdId = Guid.Parse(item["HouseholdId"].S),
        DeviceId = item["DeviceId"].S,
        Label = item["Label"].S,
        JoinedAt = DateTimeOffset.Parse(item["JoinedAt"].S),
    };
}
