using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IUserAccountRepository"/> — PK <c>USER#{id}</c> / SK
/// <c>META</c>, plus GSI3 (<c>PK = GOOGLESUB#{googleSubject}</c>) for the legacy by-Google-identity
/// lookup (data-model.md §UserAccount). Since spec 030 identity resolves through
/// <see cref="DynamoDbSignInMethodRepository"/>; GSI3 is only the read-through fallback for accounts
/// created before it, and non-Google accounts carry no <c>GoogleSubject</c> and no GSI3 entry.</summary>
public class DynamoDbUserAccountRepository : IUserAccountRepository
{
    private const string Gsi3Name = "GSI3";
    private readonly IAmazonDynamoDB _db;
    private readonly string _table;
    private readonly DynamoDbSignInMethodRepository _methods;

    /// <param name="signInMethods">The one registered sign-in method store (also what the API hands out
    /// as <see cref="ISignInMethodRepository"/>), so account creation and every other caller share it.</param>
    public DynamoDbUserAccountRepository(DynamoDbClientProvider provider, DynamoDbSignInMethodRepository signInMethods)
    {
        _db = provider.Client;
        _table = provider.TableName;
        _methods = signInMethods;
    }

    private static string Pk(Guid id) => $"USER#{id}";
    private const string Sk = "META";
    private static string Gsi3Pk(string googleSubject) => $"GOOGLESUB#{googleSubject}";

    public Task<UserAccount> GetOrCreateByGoogleSubjectAsync(string googleSubject, string email, string name) =>
        GetOrCreateBySignInAsync(SignInProviders.Google, googleSubject, email, name);

    public async Task<UserAccount> GetOrCreateBySignInAsync(string provider, string subject, string? email, string? name)
    {
        var method = await _methods.FindAsync(provider, subject);
        if (method is not null)
        {
            var owner = await GetByIdAsync(method.UserAccountId);
            if (owner is not null) return await RefreshProfileAsync(owner, email, name);
            // Orphaned method (its account is gone): drop it and start fresh below.
            await _methods.DeleteAsync(method.UserAccountId, method.Id);
        }

        if (provider == SignInProviders.Google)
        {
            var legacy = await FindByLegacyGoogleSubjectAsync(subject);
            if (legacy is not null)
            {
                await _methods.TryAddAsync(NewMethod(legacy.Id, provider, subject, email ?? legacy.Email));
                return await RefreshProfileAsync(legacy, email, name);
            }
        }

        var account = new UserAccount
        {
            Id = Guid.NewGuid(),
            GoogleSubject = provider == SignInProviders.Google ? subject : null,
            Email = email ?? string.Empty,
            Name = name ?? string.Empty,
            CreatedAt = DateTimeOffset.UtcNow,
        };
        var newMethod = NewMethod(account.Id, provider, subject, email);

        try
        {
            // Account and both method items commit together or not at all; the method's lookup
            // item carries the uniqueness condition, so a concurrent first call loses cleanly.
            var items = _methods.BuildCreateItems(newMethod);
            items.Insert(0, new TransactWriteItem
            {
                Put = new Put { TableName = _table, Item = ToItem(account), ConditionExpression = "attribute_not_exists(PK)" },
            });
            await _db.TransactWriteItemsAsync(new TransactWriteItemsRequest { TransactItems = items });
            return account;
        }
        catch (TransactionCanceledException)
        {
            var winnerMethod = await _methods.FindAsync(provider, subject);
            var winner = winnerMethod is null ? null : await GetByIdAsync(winnerMethod.UserAccountId);
            if (winner is null) throw;
            return await RefreshProfileAsync(winner, email, name);
        }
    }

    private static SignInMethod NewMethod(Guid accountId, string provider, string subject, string? email) => new()
    {
        Id = Guid.NewGuid(),
        Provider = provider,
        Subject = subject,
        UserAccountId = accountId,
        Email = string.IsNullOrEmpty(email) ? null : email,
        AddedAt = DateTimeOffset.UtcNow,
    };

    private async Task<UserAccount> RefreshProfileAsync(UserAccount account, string? email, string? name)
    {
        var newEmail = string.IsNullOrEmpty(email) ? account.Email : email;
        var newName = string.IsNullOrEmpty(name) ? account.Name : name;
        if (newEmail == account.Email && newName == account.Name) return account;

        await _db.UpdateItemAsync(new UpdateItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(account.Id)),
                ["SK"] = new AttributeValue(Sk),
            },
            UpdateExpression = "SET Email = :email, #name = :name",
            ExpressionAttributeNames = new Dictionary<string, string> { ["#name"] = "Name" },
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":email"] = new AttributeValue(newEmail),
                [":name"] = new AttributeValue(newName),
            },
        });
        account.Email = newEmail;
        account.Name = newName;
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
            },
            ConsistentRead = true,
        });
        return response.IsItemSet ? FromItem(response.Item) : null;
    }

    public async Task SetEmailAsync(Guid userAccountId, string email)
    {
        try
        {
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = new Dictionary<string, AttributeValue>
                {
                    ["PK"] = new AttributeValue(Pk(userAccountId)),
                    ["SK"] = new AttributeValue(Sk),
                },
                UpdateExpression = "SET Email = :email",
                ConditionExpression = "attribute_exists(PK)",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":email"] = new AttributeValue(email) },
            });
        }
        catch (ConditionalCheckFailedException)
        {
            // Unknown account: nothing to update.
        }
    }

    public async Task ClearGoogleSubjectAsync(Guid userAccountId)
    {
        try
        {
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = new Dictionary<string, AttributeValue>
                {
                    ["PK"] = new AttributeValue(Pk(userAccountId)),
                    ["SK"] = new AttributeValue(Sk),
                },
                // Removing GSI3PK as well drops the account from the legacy by-Google-identity index.
                UpdateExpression = "REMOVE GoogleSubject, GSI3PK",
                ConditionExpression = "attribute_exists(PK)",
            });
        }
        catch (ConditionalCheckFailedException)
        {
            // Unknown account: nothing to clear.
        }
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

    public async Task<UserAccount?> FindByLegacyGoogleSubjectAsync(string googleSubject)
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
            ["Id"] = new AttributeValue(account.Id.ToString()),
            ["Email"] = new AttributeValue(account.Email),
            ["Name"] = new AttributeValue(account.Name),
            ["CreatedAt"] = new AttributeValue(account.CreatedAt.ToString("O")),
        };
        if (!string.IsNullOrEmpty(account.GoogleSubject))
        {
            // Only Google-created accounts carry the legacy subject (and so a GSI3 entry).
            item["GoogleSubject"] = new AttributeValue(account.GoogleSubject);
            item["GSI3PK"] = new AttributeValue(Gsi3Pk(account.GoogleSubject));
        }
        if (account.DesignatedHouseholdId is Guid householdId)
            item["DesignatedHouseholdId"] = new AttributeValue(householdId.ToString());
        return item;
    }

    private static UserAccount FromItem(Dictionary<string, AttributeValue> item) => new()
    {
        Id = Guid.Parse(item["Id"].S),
        GoogleSubject = item.TryGetValue("GoogleSubject", out var gs) ? gs.S : null,
        Email = item["Email"].S,
        Name = item["Name"].S,
        CreatedAt = DateTimeOffset.Parse(item["CreatedAt"].S),
        DesignatedHouseholdId = item.TryGetValue("DesignatedHouseholdId", out var hid) ? Guid.Parse(hid.S) : null,
    };
}
