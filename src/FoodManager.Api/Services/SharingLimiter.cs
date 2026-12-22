namespace FoodManager.Api.Services;

/// <summary>Limits on list sharing. Invite codes are five digits, so guessing has to be slow:
/// at 10 attempts an hour per device and per IP (IPv6 by /64), one attacker has roughly a
/// 1-in-10,000 chance per guess for each live invite, and an invite only lives an hour.
/// A successful redeem gives its attempt back, so only wrong guesses count.</summary>
public sealed class SharingLimits
{
    public int RedeemAttemptsPerDevicePerHour { get; set; } = 10;
    public int RedeemAttemptsPerIpPerHour { get; set; } = 10;
    public int ListsCreatedPerDevicePerHour { get; set; } = 20;
    public int ListsCreatedPerIpPerHour { get; set; } = 20;

    /// <summary>From <c>Sharing:*</c> configuration. Development defaults the limits high so repeated
    /// device-suite runs from the one emulator never hit them. A zero, negative or unparseable value
    /// is ignored, never allowed to switch a limit off.</summary>
    public static SharingLimits FromConfiguration(IConfiguration configuration, bool isDevelopment)
    {
        var limits = new SharingLimits();
        if (isDevelopment)
        {
            limits.RedeemAttemptsPerDevicePerHour = 100_000;
            limits.RedeemAttemptsPerIpPerHour = 100_000;
            limits.ListsCreatedPerDevicePerHour = 100_000;
            limits.ListsCreatedPerIpPerHour = 100_000;
        }

        limits.RedeemAttemptsPerDevicePerHour = Positive(configuration, nameof(RedeemAttemptsPerDevicePerHour)) ?? limits.RedeemAttemptsPerDevicePerHour;
        limits.RedeemAttemptsPerIpPerHour = Positive(configuration, nameof(RedeemAttemptsPerIpPerHour)) ?? limits.RedeemAttemptsPerIpPerHour;
        limits.ListsCreatedPerDevicePerHour = Positive(configuration, nameof(ListsCreatedPerDevicePerHour)) ?? limits.ListsCreatedPerDevicePerHour;
        limits.ListsCreatedPerIpPerHour = Positive(configuration, nameof(ListsCreatedPerIpPerHour)) ?? limits.ListsCreatedPerIpPerHour;
        return limits;
    }

    private static int? Positive(IConfiguration configuration, string name) =>
        int.TryParse(configuration[$"Sharing:{name}"], out var value) && value > 0 ? value : null;
}

/// <summary>Counts taken for one redeem attempt, so a successful redeem can give them back.</summary>
public sealed record RateSlot(IReadOnlyList<string> Keys, DateTimeOffset TakenAt);

/// <summary>Applies <see cref="SharingLimits"/> using the same atomic, self-expiring counters as
/// email sign-in (<see cref="IEmailCodeRepository.TryIncrementRateAsync"/>). A refused request
/// never uses up quota on any counter.</summary>
public sealed class SharingLimiter
{
    private static readonly TimeSpan Hour = TimeSpan.FromHours(1);

    private readonly IEmailCodeRepository _counters;
    private readonly SharingLimits _limits;
    private readonly TimeProvider _clock;

    public SharingLimiter(IEmailCodeRepository counters, SharingLimits limits, TimeProvider clock)
    {
        _counters = counters;
        _limits = limits;
        _clock = clock;
    }

    /// <summary>Takes one invite-redeem attempt, or null when this device or IP has used its hour's
    /// attempts. Release the slot when the redeem succeeds.</summary>
    public Task<RateSlot?> TryTakeRedeemAttemptAsync(string deviceId, string? clientIp) =>
        TryTakeAsync("share-redeem", deviceId, clientIp, _limits.RedeemAttemptsPerDevicePerHour, _limits.RedeemAttemptsPerIpPerHour);

    /// <summary>Takes one new-shared-list creation; false when the device or IP is over its limit.</summary>
    public async Task<bool> TryTakeListCreationAsync(string deviceId, string? clientIp) =>
        await TryTakeAsync("share-create", deviceId, clientIp, _limits.ListsCreatedPerDevicePerHour, _limits.ListsCreatedPerIpPerHour) is not null;

    public async Task ReleaseAsync(RateSlot slot)
    {
        foreach (var key in slot.Keys)
            await _counters.ReleaseRateAsync(key, slot.TakenAt, Hour);
    }

    private async Task<RateSlot?> TryTakeAsync(string scope, string deviceId, string? clientIp, int perDevice, int perIp)
    {
        var now = _clock.GetUtcNow();
        var deviceKey = $"{scope}-device:{deviceId}";
        if (await _counters.TryIncrementRateAsync(deviceKey, now, Hour, perDevice) is null) return null;

        var taken = new List<string> { deviceKey };
        // No resolvable IP: skip the per-IP limit rather than put every such caller in one bucket.
        var bucket = RequestClientIp.Bucket(clientIp);
        if (bucket is not null)
        {
            var ipKey = $"{scope}-ip:{bucket}";
            if (await _counters.TryIncrementRateAsync(ipKey, now, Hour, perIp) is null)
            {
                await _counters.ReleaseRateAsync(deviceKey, now, Hour);
                return null;
            }
            taken.Add(ipKey);
        }

        return new RateSlot(taken, now);
    }
}
