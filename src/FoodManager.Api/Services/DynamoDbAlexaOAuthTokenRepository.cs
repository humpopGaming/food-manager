using System.Security.Cryptography;
using System.Text;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>DynamoDB-backed <see cref="IAlexaOAuthTokenRepository"/> — PK
/// <c>USER#{userAccountId}</c> / SK <c>ALEXATOKEN#{id}</c> (one item per issuance, historical
/// revoked rows kept, matching <c>SqliteAlexaOAuthTokenRepository</c>'s behavior of never
/// deleting rows). Two GSIs support the two hash-based lookups the interface needs, since neither
/// <see cref="FindByAccessTokenAsync"/> nor <see cref="RotateAccessTokenAsync"/> is given a
/// userAccountId: <c>GSI_AccessTokenHash</c> and <c>GSI_RefreshTokenHash</c> (not in the original
/// design doc's §10 — discovered while implementing against the real interface, which looks up by
/// token hash, not by user).</summary>
public class DynamoDbAlexaOAuthTokenRepository : IAlexaOAuthTokenRepository
{
    private static readonly TimeSpan AccessTokenLifetime = TimeSpan.FromHours(1);
    private const string AccessHashIndex = "GSI_AccessTokenHash";
    private const string RefreshHashIndex = "GSI_RefreshTokenHash";

    private readonly IAmazonDynamoDB _db;
    private readonly string _table;

    public DynamoDbAlexaOAuthTokenRepository(DynamoDbClientProvider provider)
    {
        _db = provider.Client;
        _table = provider.TableName;
    }

    private static string Pk(Guid userAccountId) => $"USER#{userAccountId}";
    private static string Sk(Guid id) => $"ALEXATOKEN#{id}";

    // Which link an Alexa user currently holds: one pointer item per Alexa user (the id hashed, as
    // tokens are), so finding the link it supersedes needs no extra index.
    private static Dictionary<string, AttributeValue> AlexaUserKey(string alexaUserId) => new()
    {
        ["PK"] = new AttributeValue($"ALEXAUSER#{Hash(alexaUserId)}"),
        ["SK"] = new AttributeValue("LINK"),
    };

    public async Task<(string AccessToken, string RefreshToken, DateTimeOffset AccessTokenExpiresAt)> IssueAsync(Guid userAccountId)
    {
        await RevokeAllForAccountAsync(userAccountId);

        var accessToken = GenerateToken();
        var refreshToken = GenerateToken();
        var now = DateTimeOffset.UtcNow;
        var expiresAt = now + AccessTokenLifetime;
        var id = Guid.NewGuid();

        await _db.PutItemAsync(new PutItemRequest
        {
            TableName = _table,
            Item = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(userAccountId)),
                ["SK"] = new AttributeValue(Sk(id)),
                ["GSI_AccessTokenHashPK"] = new AttributeValue(Hash(accessToken)),
                ["GSI_RefreshTokenHashPK"] = new AttributeValue(Hash(refreshToken)),
                ["Id"] = new AttributeValue(id.ToString()),
                ["UserAccountId"] = new AttributeValue(userAccountId.ToString()),
                ["AccessTokenHash"] = new AttributeValue(Hash(accessToken)),
                ["RefreshTokenHash"] = new AttributeValue(Hash(refreshToken)),
                ["AccessTokenExpiresAt"] = new AttributeValue(expiresAt.ToString("O")),
                ["CreatedAt"] = new AttributeValue(now.ToString("O")),
            }
        });

        return (accessToken, refreshToken, expiresAt);
    }

    public async Task<AlexaOAuthToken?> FindByAccessTokenAsync(string rawAccessToken)
    {
        var hash = Hash(rawAccessToken);
        var response = await _db.QueryAsync(new QueryRequest
        {
            TableName = _table,
            IndexName = AccessHashIndex,
            KeyConditionExpression = "GSI_AccessTokenHashPK = :hash",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":hash"] = new AttributeValue(hash) },
            Limit = 1,
        });
        if (response.Items.Count == 0) return null;

        var token = FromItem(response.Items[0]);
        var now = DateTimeOffset.UtcNow;
        return token.RevokedAt is null && token.AccessTokenExpiresAt > now ? token : null;
    }

    public async Task<(string AccessToken, DateTimeOffset AccessTokenExpiresAt)?> RotateAccessTokenAsync(string rawRefreshToken)
    {
        var refreshHash = Hash(rawRefreshToken);
        var response = await _db.QueryAsync(new QueryRequest
        {
            TableName = _table,
            IndexName = RefreshHashIndex,
            KeyConditionExpression = "GSI_RefreshTokenHashPK = :hash",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":hash"] = new AttributeValue(refreshHash) },
            Limit = 1,
        });
        if (response.Items.Count == 0) return null;

        var existing = FromItem(response.Items[0]);
        if (existing.RevokedAt is not null) return null;

        var newAccessToken = GenerateToken();
        var expiresAt = DateTimeOffset.UtcNow + AccessTokenLifetime;

        await _db.UpdateItemAsync(new UpdateItemRequest
        {
            TableName = _table,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue(Pk(existing.UserAccountId)),
                ["SK"] = new AttributeValue(Sk(existing.Id)),
            },
            UpdateExpression = "SET AccessTokenHash = :hash, GSI_AccessTokenHashPK = :hash, AccessTokenExpiresAt = :expiresAt",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":hash"] = new AttributeValue(Hash(newAccessToken)),
                [":expiresAt"] = new AttributeValue(expiresAt.ToString("O")),
            },
        });

        return (newAccessToken, expiresAt);
    }

    public async Task RevokeAllForAccountAsync(Guid userAccountId)
    {
        var response = await _db.QueryAsync(new QueryRequest
        {
            TableName = _table,
            KeyConditionExpression = "PK = :pk AND begins_with(SK, :skPrefix)",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":pk"] = new AttributeValue(Pk(userAccountId)),
                [":skPrefix"] = new AttributeValue("ALEXATOKEN#"),
            }
        });

        var now = DateTimeOffset.UtcNow;
        foreach (var item in response.Items)
        {
            if (item.ContainsKey("RevokedAt")) continue; // already revoked, leave as-is
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = new Dictionary<string, AttributeValue> { ["PK"] = item["PK"], ["SK"] = item["SK"] },
                UpdateExpression = "SET RevokedAt = :now",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":now"] = new AttributeValue(now.ToString("O")) },
            });
        }
    }

    public async Task DeleteAllForAccountAsync(Guid userAccountId)
    {
        Dictionary<string, AttributeValue>? startKey = null;
        do
        {
            var page = await _db.QueryAsync(new QueryRequest
            {
                TableName = _table,
                KeyConditionExpression = "PK = :pk AND begins_with(SK, :skPrefix)",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":pk"] = new AttributeValue(Pk(userAccountId)),
                    [":skPrefix"] = new AttributeValue("ALEXATOKEN#"),
                },
                ProjectionExpression = "PK, SK",
                ExclusiveStartKey = startKey,
            });

            foreach (var item in page.Items)
            {
                await _db.DeleteItemAsync(new DeleteItemRequest
                {
                    TableName = _table,
                    Key = new Dictionary<string, AttributeValue> { ["PK"] = item["PK"], ["SK"] = item["SK"] },
                });
            }

            startKey = page.LastEvaluatedKey is { Count: > 0 } ? page.LastEvaluatedKey : null;
        } while (startKey is not null);
    }

    public async Task<bool> HasActiveTokenAsync(Guid userAccountId)
    {
        var response = await _db.QueryAsync(new QueryRequest
        {
            TableName = _table,
            KeyConditionExpression = "PK = :pk AND begins_with(SK, :skPrefix)",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":pk"] = new AttributeValue(Pk(userAccountId)),
                [":skPrefix"] = new AttributeValue("ALEXATOKEN#"),
            }
        });
        // "Linked" = an un-revoked row exists, regardless of access-token expiry — see
        // SqliteAlexaOAuthTokenRepository's identical comment on why expiry is not the gate here.
        return response.Items.Any(item => !item.ContainsKey("RevokedAt"));
    }

    public async Task BindAlexaUserAsync(Guid tokenId, Guid userAccountId, string alexaUserId)
    {
        var current = await _db.GetItemAsync(new GetItemRequest { TableName = _table, Key = AlexaUserKey(alexaUserId), ConsistentRead = true });
        if (current.Item is { Count: > 0 } item && item["TokenId"].S != tokenId.ToString())
            await RevokeRowAsync(Guid.Parse(item["UserAccountId"].S), Guid.Parse(item["TokenId"].S));

        var pointer = AlexaUserKey(alexaUserId);
        pointer["UserAccountId"] = new AttributeValue(userAccountId.ToString());
        pointer["TokenId"] = new AttributeValue(tokenId.ToString());
        await _db.PutItemAsync(new PutItemRequest { TableName = _table, Item = pointer });

        try
        {
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = new Dictionary<string, AttributeValue>
                {
                    ["PK"] = new AttributeValue(Pk(userAccountId)),
                    ["SK"] = new AttributeValue(Sk(tokenId)),
                },
                UpdateExpression = "SET AlexaUserId = :u",
                ConditionExpression = "attribute_exists(PK)",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue> { [":u"] = new AttributeValue(alexaUserId) },
            });
        }
        catch (ConditionalCheckFailedException)
        {
            // The row was deleted or moved (account deleted or merged) since it was read.
        }
    }

    public async Task RevokeForAlexaUserAsync(string alexaUserId)
    {
        var current = await _db.GetItemAsync(new GetItemRequest { TableName = _table, Key = AlexaUserKey(alexaUserId), ConsistentRead = true });
        if (current.Item is not { Count: > 0 } item) return;

        await RevokeRowAsync(Guid.Parse(item["UserAccountId"].S), Guid.Parse(item["TokenId"].S));
        await _db.DeleteItemAsync(new DeleteItemRequest { TableName = _table, Key = AlexaUserKey(alexaUserId) });
    }

    private async Task RevokeRowAsync(Guid userAccountId, Guid tokenId)
    {
        try
        {
            await _db.UpdateItemAsync(new UpdateItemRequest
            {
                TableName = _table,
                Key = new Dictionary<string, AttributeValue>
                {
                    ["PK"] = new AttributeValue(Pk(userAccountId)),
                    ["SK"] = new AttributeValue(Sk(tokenId)),
                },
                UpdateExpression = "SET RevokedAt = :now",
                ConditionExpression = "attribute_exists(PK) AND attribute_not_exists(RevokedAt)",
                ExpressionAttributeValues = new Dictionary<string, AttributeValue>
                {
                    [":now"] = new AttributeValue(DateTimeOffset.UtcNow.ToString("O")),
                },
            });
        }
        catch (ConditionalCheckFailedException)
        {
            // Already revoked, or the row is gone: nothing left to end.
        }
    }

    public async Task<bool> WasEverLinkedAsync(Guid userAccountId)
    {
        var response = await _db.QueryAsync(new QueryRequest
        {
            TableName = _table,
            KeyConditionExpression = "PK = :pk AND begins_with(SK, :skPrefix)",
            ExpressionAttributeValues = new Dictionary<string, AttributeValue>
            {
                [":pk"] = new AttributeValue(Pk(userAccountId)),
                [":skPrefix"] = new AttributeValue("ALEXATOKEN#"),
            },
            ProjectionExpression = "PK",
            Limit = 1,
        });
        return response.Items.Count > 0;
    }

    public Task ReassignAccountAsync(Guid fromAccountId, Guid toAccountId) =>
        DynamoItemMover.MoveAsync(_db, _table, fromAccountId, toAccountId, "ALEXATOKEN#");

    private static string GenerateToken()
    {
        var bytes = RandomNumberGenerator.GetBytes(32);
        return Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
    }

    private static string Hash(string rawToken)
    {
        var bytes = SHA256.HashData(Encoding.UTF8.GetBytes(rawToken));
        return Convert.ToHexString(bytes);
    }

    private static AlexaOAuthToken FromItem(Dictionary<string, AttributeValue> item) => new()
    {
        Id = Guid.Parse(item["Id"].S),
        UserAccountId = Guid.Parse(item["UserAccountId"].S),
        AccessTokenHash = item["AccessTokenHash"].S,
        RefreshTokenHash = item["RefreshTokenHash"].S,
        AccessTokenExpiresAt = DateTimeOffset.Parse(item["AccessTokenExpiresAt"].S),
        CreatedAt = DateTimeOffset.Parse(item["CreatedAt"].S),
        RevokedAt = item.TryGetValue("RevokedAt", out var revokedAt) ? DateTimeOffset.Parse(revokedAt.S) : null,
        AlexaUserId = item.TryGetValue("AlexaUserId", out var alexaUserId) ? alexaUserId.S : null,
    };
}
