using System.Security.Cryptography;
using System.Text;

namespace FoodManager.Api.Services;

public enum DeviceCheck { Ok, InvalidDevice, MissingSecret, WrongSecret }

/// <summary>Proves a shared-list request really comes from the app install that owns
/// <c>deviceId</c>. A <c>deviceId</c> alone is not a credential: other members can learn it. Each
/// install also holds a random secret, sent in the <see cref="SecretHeader"/> header. The first
/// call from a device registers the secret's hash (trust on first use, so lists shared before this
/// existed keep working without re-sharing); every later call must send the same secret.</summary>
public interface IDeviceAuthenticator
{
    /// <summary>Checks <paramref name="deviceId"/> against the secret in the current request's header.</summary>
    Task<DeviceCheck> VerifyAsync(string? deviceId);
}

public sealed class DeviceAuthenticator : IDeviceAuthenticator
{
    public const string SecretHeader = "X-Device-Secret";

    // The app sends 32 random bytes, base64url: 43 characters. Anything much shorter is not one.
    private const int MinSecretLength = 32;
    private const int MaxSecretLength = 256;
    private const int MaxDeviceIdLength = 100;

    private readonly IDeviceSecretRepository _secrets;
    private readonly IHttpContextAccessor _http;

    public DeviceAuthenticator(IDeviceSecretRepository secrets, IHttpContextAccessor http)
    {
        _secrets = secrets;
        _http = http;
    }

    public Task<DeviceCheck> VerifyAsync(string? deviceId) =>
        VerifyAsync(deviceId, _http.HttpContext?.Request.Headers[SecretHeader].ToString());

    public async Task<DeviceCheck> VerifyAsync(string? deviceId, string? secret)
    {
        // Alexa accounts are members under "google:…"/"account:…" keys (MembershipKeys); a phone's
        // id never contains ':', so no request can pose as one of those memberships.
        if (string.IsNullOrWhiteSpace(deviceId) || deviceId.Length > MaxDeviceIdLength || deviceId.Contains(':'))
            return DeviceCheck.InvalidDevice;
        if (string.IsNullOrEmpty(secret) || secret.Length < MinSecretLength || secret.Length > MaxSecretLength)
            return DeviceCheck.MissingSecret;

        var hash = Hash(secret);
        var stored = await _secrets.GetHashAsync(deviceId);
        if (stored is null)
        {
            if (await _secrets.TryRegisterAsync(deviceId, hash)) return DeviceCheck.Ok;
            stored = await _secrets.GetHashAsync(deviceId); // lost a registration race: compare with the winner
        }

        return stored is not null && FixedTimeEquals(stored, hash) ? DeviceCheck.Ok : DeviceCheck.WrongSecret;
    }

    private static string Hash(string secret) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(secret)));

    private static bool FixedTimeEquals(string a, string b) =>
        CryptographicOperations.FixedTimeEquals(Encoding.ASCII.GetBytes(a), Encoding.ASCII.GetBytes(b));
}
