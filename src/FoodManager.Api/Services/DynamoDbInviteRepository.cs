using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IInviteRepository"/> — PK <c>HOUSEHOLD#{householdId}</c> /
/// SK <c>INVITE#{code}</c>, plus GSI2 (<c>PK = INVITECODE#{code}</c>) for direct by-code lookup
/// since redemption only ever has the code, not the household id (data-model.md §Invite).
///
/// <see cref="RedeemAndCreateMembershipAsync"/> is the atomicity fix from the outside-voice
/// review (data-model.md "Transactional Operations"): a single <c>TransactWriteItems</c> call
/// consumes the invite and creates the membership together, so a crash between the two never
/// leaves a consumed invite with no membership (contracts/repository-contracts.md).</summary>
public class DynamoDbInviteRepository : IInviteRepository
{
    /// <summary>Where codes come from: <see cref="InviteCodes.Next"/>, or a fixed sequence in tests.</summary>
    private readonly Func<string> _nextCode;
    private static readonly TimeSpan DefaultValidFor = TimeSpan.FromHours(1);

    /// <summary>How long a redeemed invite row is kept before native TTL sweeps it — long enough
    /// that "already used" errors on a re-submitted code stay meaningful for a while, per spec
    /// 016 FR-010/US3.</summary>
    private static readonly TimeSpan RedeemedRetention = TimeSpan.FromDays(7);

    private const string Gsi2Name = "GSI2";

    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbInviteRepository(DynamoDbClientProvider provider, Func<string>? nextCode = null)
    {
        _nextCode = nextCode ?? InviteCodes.Next;
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static string Pk(Guid householdId) => $"HOUSEHOLD#{householdId}";
    private static string Sk(string code) => $"INVITE#{code}";
    private static string Gsi2Pk(string code) => $"INVITECODE#{code}";

    public async Task<Invite> GenerateAsync(Guid householdId, string label, TimeSpan? validFor = null)
    {
        var now = DateTimeOffset.UtcNow;
        var expiresAt = now + (validFor ?? DefaultValidFor);

        string code;
        while (true)
        {
            code = _nextCode();
            var existing = await FindByCodeAsync(code);
            var isActiveCollision = existing is not null && existing.RedeemedAt is null && existing.ExpiresAt > now;
            if (!isActiveCollision) break;
        }

        var invite = new Invite
        {
            Id = Guid.NewGuid(),
            HouseholdId = householdId,
            Code = code,
            CreatedAt = now,
            ExpiresAt = expiresAt,
            RedeemedAt = null,
            RedeemedByDeviceId = null,
            Label = label,
        };

        await _db.PutItemAsync(new PutItemRequest
        {
            TableName = _table,
            Item = ToItem(invite, householdId),
        });

        return invite;
    }

    public async Task<InviteRedemptionResult> RedeemAsync(string code, string deviceId)
    {
        var current = await FindByCodeAsync(code);
        if (current is null) return new InviteRedemptionResult(InviteRedemptionOutcome.NotFound, null);

        var now = DateTimeOffset.UtcNow;
        if (current.RedeemedAt is not null) return new InviteRedemptionResult(InviteRedemptionOutcome.AlreadyRedeemed, current);
        if (current.ExpiresAt <= now) return new InviteRedemptionResult(InviteRedemptionOutcome.Expired, current);

        try
        {
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = new Dictionary<string, AttributeValue>
                {
                    ["PK"] = new AttributeValue(Pk(current.HouseholdId)),
                    ["SK"] = new AttributeValue(Sk(code)),
                },
                ConditionExpression = "attribute_not_exists(RedeemedAt)",
                UpdateExpression = "SET RedeemedAt = :now, RedeemedByDeviceId = :deviceId",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":now"] = new AttributeValue(now.ToString("O")),
                    [":deviceId"] = new AttributeValue(deviceId),
                },
            });
        }
        catch (ConditionalCheckFailedException)
        {
            var refreshed = await FindByCodeAsync(code);
            return new InviteRedemptionResult(InviteRedemptionOutcome.AlreadyRedeemed, refreshed);
        }

        current.RedeemedAt = now;
        current.RedeemedByDeviceId = deviceId;
        return new InviteRedemptionResult(InviteRedemptionOutcome.Success, current);
    }

    public async Task<InviteRedemptionResult> RedeemAndCreateMembershipAsync(string code, string deviceId)
    {
        var current = await FindByCodeAsync(code);
        if (current is null) return new InviteRedemptionResult(InviteRedemptionOutcome.NotFound, null);

        var now = DateTimeOffset.UtcNow;
        if (current.RedeemedAt is not null) return new InviteRedemptionResult(InviteRedemptionOutcome.AlreadyRedeemed, current);
        if (current.ExpiresAt <= now) return new InviteRedemptionResult(InviteRedemptionOutcome.Expired, current);

        var householdId = current.HouseholdId;
        try
        {
            await _db.TransactWriteItemsAsync(new TransactWriteItemsRequest
            {
                TransactItems =
                [
                    new TransactWriteItem
                    {
                        Update = new Update
                        {
                            TableName = _table,
                            Key = new Dictionary<string, AttributeValue>
                            {
                                ["PK"] = new AttributeValue(Pk(householdId)),
                                ["SK"] = new AttributeValue(Sk(code)),
                            },
                            ConditionExpression = "attribute_not_exists(RedeemedAt)",
                            UpdateExpression = "SET RedeemedAt = :now, RedeemedByDeviceId = :deviceId, ExpiresAtEpoch = :expiresAtEpoch",
                            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                            {
                                [":now"] = new AttributeValue(now.ToString("O")),
                                [":deviceId"] = new AttributeValue(deviceId),
                                [":expiresAtEpoch"] = new AttributeValue { N = (now + RedeemedRetention).ToUnixTimeSeconds().ToString() },
                            },
                        }
                    },
                    new TransactWriteItem
                    {
                        Put = new Put
                        {
                            TableName = _table,
                            Item = new Dictionary<string, AttributeValue>
                            {
                                ["PK"] = new AttributeValue(Pk(householdId)),
                                ["SK"] = new AttributeValue($"MEMBER#{deviceId}"),
                                ["Id"] = new AttributeValue(Guid.NewGuid().ToString()),
                                ["HouseholdId"] = new AttributeValue(householdId.ToString()),
                                ["DeviceId"] = new AttributeValue(deviceId),
                                ["Label"] = new AttributeValue(current.Label),
                                ["JoinedAt"] = new AttributeValue(now.ToString("O")),
                            },
                            ConditionExpression = "attribute_not_exists(PK)",
                        }
                    },
                ]
            });
        }
        catch (TransactionCanceledException)
        {
            // Either the invite was already redeemed by a concurrent call, or (much less likely)
            // this exact device already has a membership row — either way, re-fetch and report
            // the invite's true current state rather than assuming which condition failed.
            var refreshed = await FindByCodeAsync(code);
            return new InviteRedemptionResult(InviteRedemptionOutcome.AlreadyRedeemed, refreshed);
        }

        current.RedeemedAt = now;
        current.RedeemedByDeviceId = deviceId;
        return new InviteRedemptionResult(InviteRedemptionOutcome.Success, current);
    }

    private async Task<Invite?> FindByCodeAsync(string code)
    {
        var response = await _db.QueryAsync(new QueryRequest
        {
            TableName = _table,
            IndexName = Gsi2Name,
            KeyConditionExpression = "GSI2PK = :gsi2pk",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":gsi2pk"] = new AttributeValue(Gsi2Pk(code)),
            },
            Limit = 1,
        });

        return response.Items.Count == 0 ? null : FromItem(response.Items[0]);
    }

    private static Dictionary<string, AttributeValue> ToItem(Invite invite, Guid householdId)
    {
        var item = new Dictionary<string, AttributeValue>
        {
            ["PK"] = new AttributeValue(Pk(householdId)),
            ["SK"] = new AttributeValue(Sk(invite.Code)),
            ["GSI2PK"] = new AttributeValue(Gsi2Pk(invite.Code)),
            ["Id"] = new AttributeValue(invite.Id.ToString()),
            ["HouseholdId"] = new AttributeValue(householdId.ToString()),
            ["Code"] = new AttributeValue(invite.Code),
            ["CreatedAt"] = new AttributeValue(invite.CreatedAt.ToString("O")),
            ["ExpiresAt"] = new AttributeValue(invite.ExpiresAt.ToString("O")),
            ["ExpiresAtEpoch"] = new AttributeValue { N = invite.ExpiresAt.ToUnixTimeSeconds().ToString() },
            ["Label"] = new AttributeValue(invite.Label),
        };
        return item;
    }

    private static Invite FromItem(Dictionary<string, AttributeValue> item) => new()
    {
        Id = Guid.Parse(item["Id"].S),
        HouseholdId = Guid.Parse(item["HouseholdId"].S),
        Code = item["Code"].S,
        CreatedAt = DateTimeOffset.Parse(item["CreatedAt"].S),
        ExpiresAt = DateTimeOffset.Parse(item["ExpiresAt"].S),
        RedeemedAt = item.TryGetValue("RedeemedAt", out var redeemedAt) ? DateTimeOffset.Parse(redeemedAt.S) : null,
        RedeemedByDeviceId = item.TryGetValue("RedeemedByDeviceId", out var deviceId) ? deviceId.S : null,
        Label = item.TryGetValue("Label", out var label) ? label.S : string.Empty,
    };
}
