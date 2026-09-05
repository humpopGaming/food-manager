using System.Security.Cryptography;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IAuthorizationCodeRepository"/> — PK
/// <c>AUTHCODE#{code}</c> / SK <c>META</c>, with a native DynamoDB TTL attribute
/// (<c>ExpiresAtEpoch</c>) so expired codes are cleaned up automatically without a cron job
/// (data-model.md §AuthorizationCode). The nonce/PKCE mechanism is dead code, deleted in this
/// migration alongside <c>ConnectAttempt</c> (design doc decision 3).</summary>
public class DynamoDbAuthorizationCodeRepository : IAuthorizationCodeRepository
{
    private static readonly TimeSpan DefaultValidFor = TimeSpan.FromMinutes(5);
    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbAuthorizationCodeRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static string Pk(string code) => $"AUTHCODE#{code}";
    private const string Sk = "META";

    public async Task<AuthorizationCode> GenerateAsync(Guid userAccountId, string redirectUri, TimeSpan? validFor = null)
    {
        var now = DateTimeOffset.UtcNow;
        var expiresAt = now + (validFor ?? DefaultValidFor);
        var code = new AuthorizationCode
        {
            Code = GenerateCode(),
            UserAccountId = userAccountId,
            RedirectUri = redirectUri,
            CreatedAt = now,
            ExpiresAt = expiresAt,
            RedeemedAt = null,
        };

        await _db.PutItemAsync(new PutItemRequest
        {
            TableName = _table,
            Item = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(code.Code)),
                ["SK"] = new AttributeValue(Sk),
                ["Code"] = new AttributeValue(code.Code),
                ["UserAccountId"] = new AttributeValue(userAccountId.ToString()),
                ["RedirectUri"] = new AttributeValue(redirectUri),
                ["CreatedAt"] = new AttributeValue(now.ToString("O")),
                ["ExpiresAt"] = new AttributeValue(expiresAt.ToString("O")),
                ["ExpiresAtEpoch"] = new AttributeValue { N = expiresAt.ToUnixTimeSeconds().ToString() },
            }
        });

        return code;
    }

    public async Task<AuthorizationCodeRedemptionResult> RedeemAsync(string code)
    {
        var response = await _db.GetItemAsync(new GetItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue> { ["PK"] = new AttributeValue(Pk(code)), ["SK"] = new AttributeValue(Sk) }
        });
        if (!response.IsItemSet) return new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.NotFound, null);

        var current = FromItem(response.Item);
        var now = DateTimeOffset.UtcNow;
        if (current.RedeemedAt is not null) return new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.AlreadyRedeemed, current);
        if (current.ExpiresAt <= now) return new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.Expired, current);

        try
        {
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = new Dictionary<string, AttributeValue> { ["PK"] = new AttributeValue(Pk(code)), ["SK"] = new AttributeValue(Sk) },
                ConditionExpression = "attribute_not_exists(RedeemedAt)",
                UpdateExpression = "SET RedeemedAt = :now",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":now"] = new AttributeValue(now.ToString("O")) },
            });
        }
        catch (ConditionalCheckFailedException)
        {
            return new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.AlreadyRedeemed, current);
        }

        current.RedeemedAt = now;
        return new AuthorizationCodeRedemptionResult(AuthorizationCodeRedemptionOutcome.Success, current);
    }

    private static string GenerateCode()
    {
        var bytes = RandomNumberGenerator.GetBytes(32);
        return Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
    }

    private static AuthorizationCode FromItem(Dictionary<string, AttributeValue> item) => new()
    {
        Code = item["Code"].S,
        UserAccountId = Guid.Parse(item["UserAccountId"].S),
        RedirectUri = item["RedirectUri"].S,
        CreatedAt = DateTimeOffset.Parse(item["CreatedAt"].S),
        ExpiresAt = DateTimeOffset.Parse(item["ExpiresAt"].S),
        RedeemedAt = item.TryGetValue("RedeemedAt", out var redeemedAt) ? DateTimeOffset.Parse(redeemedAt.S) : null,
    };
}
