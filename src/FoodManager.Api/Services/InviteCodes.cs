using System.Security.Cryptography;

namespace FoodManager.Api.Services;

/// <summary>Five-digit invite codes from a cryptographic generator, so a code can't be predicted
/// from earlier ones (System.Random can be). Guessing is held back by <see cref="SharingLimiter"/>.</summary>
public static class InviteCodes
{
    public static string Next() => RandomNumberGenerator.GetInt32(0, 100_000).ToString("D5");
}
