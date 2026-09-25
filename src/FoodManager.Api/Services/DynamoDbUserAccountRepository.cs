using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IUserAccountRepository"/> — PK <c>USER#{id}</c> / SK
/// <c>META</c>, plus GSI3 (<c>PK = GOOGLESUB#{googleSubject}</c>) for by-Google-identity lookup
/// (data-model.md §UserAccount).</summary>
public class DynamoDbUserAccountRepository : IUserAccountRepository
{
    private const string Gsi3Name = "GSI3";
    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbUserAccountRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static string Pk(Guid id) => $"USER#{id}";
    private const string Sk = "META";
    private static string Gsi3Pk(string googleSubject) => $"GOOGLESUB#{googleSubject}";

    public async Task<UserAccount> GetOrCreateByGoogleSubjectAsync(string googleSubject, string email, string name)
    {
        var existing = await FindByGoogleSubjectAsync(googleSubject);
        if (existing is not null)
        {
            if (existing.Email != email || existing.Name != name)
            {
                await _db.UpdateItemAsync(new UpdateItemRequest
                {
                    TableName = _table,
                    Key = new Dictionary<string, AttributeValue>
                    {
                        ["PK"] = new AttributeValue(Pk(existing.Id)),
                        ["SK"] = new AttributeValue(Sk),
                    },
                    UpdateExpression = "SET Email = :email, #name = :name",
                    ExpressionAttributeNames = new Dictionary<string, string> { ["#name"] = "Name" },
                    ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                    {
                        [":email"] = new AttributeValue(email),
                        [":name"] = new AttributeValue(name),
                    },
                });
                existing.Email = email;
                existing.Name = name;
            }
            return existing;
        }

        var account = new UserAccount
        {
            Id = Guid.NewGuid(),
            GoogleSubject = googleSubject,
            Email = email,
            Name = name,
            CreatedAt = DateTimeOffset.UtcNow,
        };

        await _db.PutItemAsync(new PutItemRequest
        {
            TableName = _table,
            Item = ToItem(account),
        });

        return account;
    }

    public async Task<UserAccount?> GetByIdAsync(Guid id)
    {
        var response = await _db.GetItemAsync(new GetItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(id)),
                ["SK"] = new AttributeValue(Sk),
            }
        });
        return response.IsItemSet ? FromItem(response.Item) : null;
    }

    public async Task SetDesignatedHouseholdAsync(Guid userAccountId, Guid householdId)
    {
        await _db.UpdateItemAsync(new UpdateItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(userAccountId)),
                ["SK"] = new AttributeValue(Sk),
            },
            UpdateExpression = "SET DesignatedHouseholdId = :householdId",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":householdId"] = new AttributeValue(householdId.ToString()),
            },
        });
    }

    public async Task ClearDesignatedHouseholdAsync(Guid userAccountId)
    {
        await _db.UpdateItemAsync(new UpdateItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(userAccountId)),
                ["SK"] = new AttributeValue(Sk),
            },
            UpdateExpression = "REMOVE DesignatedHouseholdId",
        });
    }

    public async Task DeleteAsync(Guid userAccountId)
    {
        // The META item carries the GSI3 (Google identity) key, so deleting it also removes the lookup.
        await _db.DeleteItemAsync(new DeleteItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(userAccountId)),
                ["SK"] = new AttributeValue(Sk),
            },
        });
    }

    private async Task<UserAccount?> FindByGoogleSubjectAsync(string googleSubject)
    {
        var response = await _db.QueryAsync(new QueryRequest
        {
            TableName = _table,
            IndexName = Gsi3Name,
            KeyConditionExpression = "GSI3PK = :gsi3pk",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":gsi3pk"] = new AttributeValue(Gsi3Pk(googleSubject)),
            },
            Limit = 1,
        });
        return response.Items.Count == 0 ? null : FromItem(response.Items[0]);
    }

    private static Dictionary<string, AttributeValue> ToItem(UserAccount account)
    {
        var item = new Dictionary<string, AttributeValue>
        {
            ["PK"] = new AttributeValue(Pk(account.Id)),
            ["SK"] = new AttributeValue(Sk),
            ["GSI3PK"] = new AttributeValue(Gsi3Pk(account.GoogleSubject)),
            ["Id"] = new AttributeValue(account.Id.ToString()),
            ["GoogleSubject"] = new AttributeValue(account.GoogleSubject),
            ["Email"] = new AttributeValue(account.Email),
            ["Name"] = new AttributeValue(account.Name),
            ["CreatedAt"] = new AttributeValue(account.CreatedAt.ToString("O")),
        };
        if (account.DesignatedHouseholdId is Guid householdId)
            item["DesignatedHouseholdId"] = new AttributeValue(householdId.ToString());
        return item;
    }

    private static UserAccount FromItem(Dictionary<string, AttributeValue> item) => new()
    {
        Id = Guid.Parse(item["Id"].S),
        GoogleSubject = item["GoogleSubject"].S,
        Email = item["Email"].S,
        Name = item["Name"].S,
        CreatedAt = DateTimeOffset.Parse(item["CreatedAt"].S),
        DesignatedHouseholdId = item.TryGetValue("DesignatedHouseholdId", out var hid) ? Guid.Parse(hid.S) : null,
    };
}
