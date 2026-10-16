using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="ISignInMethodRepository"/> (spec 030, data-model.md): two
/// items per method, always written and deleted together in one transaction — a lookup item
/// (<c>PK=SIGNIN#{provider}#{subject}</c>, <c>SK=META</c>) that enforces uniqueness, and a listing
/// item under the owning account (<c>PK=USER#{id}</c>, <c>SK=SIGNIN#{provider}#{subject}</c>). For the
/// <c>email</c> provider the subject is already a hash, so no address appears in a key.</summary>
public class DynamoDbSignInMethodRepository : ISignInMethodRepository
{
    private const string ListingPrefix = "SIGNIN#";
    private const int MaxRemoveAttempts = 5;
    private static readonly TimeSpan BackoffStep = TimeSpan.FromMilliseconds(50);

    private readonly IAmazonDynamoDB _db;
    private readonly string _table;
    private readonly Func<TimeSpan, Task> _delay;

    public DynamoDbSignInMethodRepository(DynamoDbClientProvider provider)
        : this(provider.Client, provider.TableName)
    {
    }

    /// <summary>For tests and the provider constructor: the client, the table, and (so tests do not
    /// really wait) how a backoff delay is awaited.</summary>
    public DynamoDbSignInMethodRepository(IAmazonDynamoDB db, string table, Func<TimeSpan, Task>? delay = null)
    {
        _db = db;
        _table = table;
        _delay = delay ?? (d => Task.Delay(d));
    }

    private static string LookupPk(string provider, string subject) => $"SIGNIN#{provider}#{subject}";
    private static string ListingSk(string provider, string subject) => $"SIGNIN#{provider}#{subject}";
    private static string UserPk(Guid accountId) => $"USER#{accountId}";

    private static Dictionary<string, AttributeValue> Key(string pk, string sk) => new()
    {
        ["PK"] = new AttributeValue(pk),
        ["SK"] = new AttributeValue(sk),
    };

    public async Task<SignInMethod?> FindAsync(string provider, string subject)
    {
        var response = await _db.GetItemAsync(new GetItemRequest
        {
            TableName = _table,
            Key = Key(LookupPk(provider, subject), "META"),
            ConsistentRead = true,
        });
        return response.IsItemSet ? FromItem(response.Item) : null;
    }

    public async Task<IReadOnlyList<SignInMethod>> ListForAccountAsync(Guid userAccountId)
    {
        var methods = new List<SignInMethod>();
        foreach (var item in await QueryListingItemsAsync(userAccountId))
            methods.Add(FromItem(item));
        return methods.OrderBy(m => m.AddedAt).ToList();
    }

    /// <summary>The two conditional puts that create a method; also used inside the account-creation
    /// transaction so account and method commit together.</summary>
    internal List<TransactWriteItem> BuildCreateItems(SignInMethod method) =>
    [
        new TransactWriteItem { Put = new Put { TableName = _table, Item = ToItem(method, LookupPk(method.Provider, method.Subject), "META"), ConditionExpression = "attribute_not_exists(PK)" } },
        new TransactWriteItem { Put = new Put { TableName = _table, Item = ToItem(method, UserPk(method.UserAccountId), ListingSk(method.Provider, method.Subject)), ConditionExpression = "attribute_not_exists(PK)" } },
    ];

    public async Task<AddSignInMethodResult> TryAddAsync(SignInMethod method)
    {
        try
        {
            await _db.TransactWriteItemsAsync(new TransactWriteItemsRequest { TransactItems = BuildCreateItems(method) });
            return new AddSignInMethodResult(AddSignInMethodOutcome.Added);
        }
        catch (TransactionCanceledException)
        {
            var existing = await FindAsync(method.Provider, method.Subject);
            if (existing is null) throw;
            return existing.UserAccountId == method.UserAccountId
                ? new AddSignInMethodResult(AddSignInMethodOutcome.AlreadyOnThisAccount)
                : new AddSignInMethodResult(AddSignInMethodOutcome.BelongsToOther, existing.UserAccountId);
        }
    }

    public async Task<bool> DeleteAsync(Guid userAccountId, Guid methodId)
    {
        var target = (await QueryListingItemsAsync(userAccountId))
            .Select(FromItem)
            .FirstOrDefault(m => m.Id == methodId);
        if (target is null) return false;

        await DeletePairAsync(target);
        return true;
    }

    public async Task<RemoveSignInMethodOutcome> TryRemoveKeepingOneAsync(Guid userAccountId, Guid methodId)
    {
        // The delete and a condition check that ANOTHER method of the account still exists commit in
        // one transaction. Two concurrent removals on a two-method account each check the other's
        // method: transactions are serialisable, so the second sees the first's delete, is cancelled,
        // re-reads, and finds it is now removing the last one.
        //
        // A cancellation has two very different causes. A failed condition means the account changed:
        // read it again and decide on the new state at once. A transaction conflict or throttling is
        // transient: back off (growing, with a little jitter) and try again. Running out of attempts
        // for either reason is TryAgain, a retryable answer, never an unhandled exception.
        for (var attempt = 0; attempt < MaxRemoveAttempts; attempt++)
        {
            var methods = (await QueryListingItemsAsync(userAccountId)).Select(FromItem).ToList();
            var target = methods.FirstOrDefault(m => m.Id == methodId);
            if (target is null) return RemoveSignInMethodOutcome.NotFound;
            var survivor = methods.FirstOrDefault(m => m.Id != methodId);
            if (survivor is null) return RemoveSignInMethodOutcome.LastMethod;

            var transient = false;
            try
            {
                await _db.TransactWriteItemsAsync(new TransactWriteItemsRequest
                {
                    TransactItems =
                    [
                        new TransactWriteItem { Delete = new Delete { TableName = _table, Key = Key(LookupPk(target.Provider, target.Subject), "META") } },
                        new TransactWriteItem { Delete = new Delete { TableName = _table, Key = Key(UserPk(userAccountId), ListingSk(target.Provider, target.Subject)) } },
                        new TransactWriteItem
                        {
                            ConditionCheck = new ConditionCheck
                            {
                                TableName = _table,
                                Key = Key(UserPk(userAccountId), ListingSk(survivor.Provider, survivor.Subject)),
                                ConditionExpression = "attribute_exists(PK)",
                            },
                        },
                    ],
                });
                return RemoveSignInMethodOutcome.Removed;
            }
            catch (TransactionCanceledException ex)
            {
                transient = IsTransient(ex);
            }
            catch (Exception ex) when (ex is TransactionInProgressException
                                           or ProvisionedThroughputExceededException
                                           or RequestLimitExceededException)
            {
                transient = true;
            }

            if (transient && attempt < MaxRemoveAttempts - 1)
                await _delay(BackoffStep * Math.Pow(2, attempt) + TimeSpan.FromMilliseconds(Random.Shared.Next(0, 25)));
        }
        return RemoveSignInMethodOutcome.TryAgain;
    }

    /// <summary>True when a cancelled transaction was refused for contention or throttling rather than
    /// because a condition failed. A cancellation that says nothing is treated as "the account changed".</summary>
    private static bool IsTransient(TransactionCanceledException ex) =>
        ex.CancellationReasons?.Any(r => r.Code is "TransactionConflict" or "ThrottlingError"
            or "ProvisionedThroughputExceeded" or "RequestLimitExceeded") == true;

    public async Task DeleteAllForAccountAsync(Guid userAccountId)
    {
        foreach (var item in await QueryListingItemsAsync(userAccountId))
            await DeletePairAsync(FromItem(item));
    }

    public async Task ReassignAsync(Guid fromAccountId, Guid toAccountId)
    {
        foreach (var item in await QueryListingItemsAsync(fromAccountId))
        {
            var method = FromItem(item);
            var moved = new SignInMethod
            {
                Id = method.Id,
                Provider = method.Provider,
                Subject = method.Subject,
                UserAccountId = toAccountId,
                Email = method.Email,
                AddedAt = method.AddedAt,
            };
            await _db.TransactWriteItemsAsync(new TransactWriteItemsRequest
            {
                TransactItems =
                [
                    new TransactWriteItem { Delete = new Delete { TableName = _table, Key = Key(UserPk(fromAccountId), ListingSk(method.Provider, method.Subject)) } },
                    new TransactWriteItem { Put = new Put { TableName = _table, Item = ToItem(moved, UserPk(toAccountId), ListingSk(method.Provider, method.Subject)) } },
                    new TransactWriteItem { Put = new Put { TableName = _table, Item = ToItem(moved, LookupPk(method.Provider, method.Subject), "META") } },
                ],
            });
        }
    }

    private async Task DeletePairAsync(SignInMethod method)
    {
        await _db.TransactWriteItemsAsync(new TransactWriteItemsRequest
        {
            TransactItems =
            [
                new TransactWriteItem { Delete = new Delete { TableName = _table, Key = Key(LookupPk(method.Provider, method.Subject), "META") } },
                new TransactWriteItem { Delete = new Delete { TableName = _table, Key = Key(UserPk(method.UserAccountId), ListingSk(method.Provider, method.Subject)) } },
            ],
        });
    }

    private async Task<List<Dictionary<string, AttributeValue>>> QueryListingItemsAsync(Guid accountId)
    {
        var items = new List<Dictionary<string, AttributeValue>>();
        Dictionary<string, AttributeValue>? startKey = null;
        do
        {
            var page = await _db.QueryAsync(new QueryRequest
            {
                TableName = _table,
                KeyConditionExpression = "PK = :pk AND begins_with(SK, :prefix)",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":pk"] = new AttributeValue(UserPk(accountId)),
                    [":prefix"] = new AttributeValue(ListingPrefix),
                },
                ConsistentRead = true,
                ExclusiveStartKey = startKey,
            });
            items.AddRange(page.Items);
            startKey = page.LastEvaluatedKey is { Count: > 0 } ? page.LastEvaluatedKey : null;
        } while (startKey is not null);
        return items;
    }

    private static Dictionary<string, AttributeValue> ToItem(SignInMethod m, string pk, string sk)
    {
        var item = new Dictionary<string, AttributeValue>
        {
            ["PK"] = new AttributeValue(pk),
            ["SK"] = new AttributeValue(sk),
            ["Id"] = new AttributeValue(m.Id.ToString()),
            ["Provider"] = new AttributeValue(m.Provider),
            ["Subject"] = new AttributeValue(m.Subject),
            ["UserAccountId"] = new AttributeValue(m.UserAccountId.ToString()),
            ["AddedAt"] = new AttributeValue(m.AddedAt.ToString("O")),
        };
        if (!string.IsNullOrEmpty(m.Email)) item["Email"] = new AttributeValue(m.Email);
        return item;
    }

    private static SignInMethod FromItem(Dictionary<string, AttributeValue> item) => new()
    {
        Id = Guid.Parse(item["Id"].S),
        Provider = item["Provider"].S,
        Subject = item["Subject"].S,
        UserAccountId = Guid.Parse(item["UserAccountId"].S),
        Email = item.TryGetValue("Email", out var email) ? email.S : null,
        AddedAt = DateTimeOffset.Parse(item["AddedAt"].S),
    };
}
