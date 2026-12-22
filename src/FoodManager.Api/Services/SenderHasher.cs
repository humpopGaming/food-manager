using System.Security.Cryptography;
using System.Text;

namespace FoodManager.Api.Services;

/// <summary>Turns a client address into "one sender, today" (spec 033, D-5): HMAC-SHA256 with the
/// day's random salt, 16 hex characters. The salt expires, so it can't be reversed or linked across
/// days. The address is never stored or logged.</summary>
public sealed class SenderHasher(ICategorisationQualityRepository repository)
{
    public const string Unknown = "unknown";

    public async Task<string> HashAsync(string? address, DateOnly day)
    {
        var bucket = RequestClientIp.Bucket(address);
        if (bucket is null) return Unknown;

        var hash = HMACSHA256.HashData(await repository.GetOrCreateSaltAsync(day), Encoding.UTF8.GetBytes(bucket));
        return Convert.ToHexStringLower(hash.AsSpan(0, 8));
    }
}
