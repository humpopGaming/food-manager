using FoodManager.Api.Services;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace FoodManager.Api.Tests;

public class SharingLimiterTests : IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"sharing-limits-{Guid.NewGuid():N}.db");
    private readonly FakeClock _clock = new();
    private readonly SharingLimiter _limiter;

    public SharingLimiterTests()
    {
        _limiter = new SharingLimiter(new SqliteEmailCodeRepository(_dbPath), new SharingLimits(), _clock);
    }

    public void Dispose() { try { File.Delete(_dbPath); } catch (IOException) { } }

    [Fact]
    public async Task WrongInviteGuesses_AreCappedPerDevice()
    {
        for (var i = 0; i < 10; i++)
            Assert.NotNull(await _limiter.TryTakeRedeemAttemptAsync("phone-1", clientIp: null));

        Assert.Null(await _limiter.TryTakeRedeemAttemptAsync("phone-1", clientIp: null));
        Assert.NotNull(await _limiter.TryTakeRedeemAttemptAsync("phone-2", clientIp: null));
    }

    [Fact]
    public async Task WrongInviteGuesses_AreCappedPerIp_AcrossDevices()
    {
        for (var i = 0; i < 10; i++)
            Assert.NotNull(await _limiter.TryTakeRedeemAttemptAsync($"phone-{i}", "203.0.113.7"));

        Assert.Null(await _limiter.TryTakeRedeemAttemptAsync("phone-new", "203.0.113.7"));
        Assert.NotNull(await _limiter.TryTakeRedeemAttemptAsync("phone-new", "198.51.100.1"));
    }

    [Fact]
    public async Task Ipv6_IsCountedBySlash64()
    {
        for (var i = 0; i < 10; i++)
            Assert.NotNull(await _limiter.TryTakeRedeemAttemptAsync($"phone-{i}", $"2001:db8:1:2::{i + 1}"));

        Assert.Null(await _limiter.TryTakeRedeemAttemptAsync("phone-new", "2001:db8:1:2::ffff"));
    }

    [Fact]
    public async Task ASuccessfulRedeem_GivesItsAttemptBack()
    {
        for (var i = 0; i < 20; i++)
        {
            var slot = await _limiter.TryTakeRedeemAttemptAsync("phone-1", "203.0.113.7");
            Assert.NotNull(slot);
            await _limiter.ReleaseAsync(slot!);
        }
    }

    [Fact]
    public async Task ARefusedAttempt_TakesNoQuotaFromTheOtherCounter()
    {
        for (var i = 0; i < 10; i++)
            await _limiter.TryTakeRedeemAttemptAsync("phone-1", $"203.0.113.{i}");

        // Device is spent; the refusal must not count against this fresh IP.
        Assert.Null(await _limiter.TryTakeRedeemAttemptAsync("phone-1", "198.51.100.1"));
        for (var i = 0; i < 10; i++)
            Assert.NotNull(await _limiter.TryTakeRedeemAttemptAsync($"other-{i}", "198.51.100.1"));
    }

    [Fact]
    public async Task Limits_ResetAfterAnHour()
    {
        for (var i = 0; i < 10; i++) await _limiter.TryTakeRedeemAttemptAsync("phone-1", null);
        Assert.Null(await _limiter.TryTakeRedeemAttemptAsync("phone-1", null));

        _clock.Advance(TimeSpan.FromHours(1));

        Assert.NotNull(await _limiter.TryTakeRedeemAttemptAsync("phone-1", null));
    }

    [Fact]
    public async Task NewSharedLists_AreCappedPerDeviceAndPerIp()
    {
        for (var i = 0; i < 20; i++)
            Assert.True(await _limiter.TryTakeListCreationAsync("phone-1", "203.0.113.7"));

        Assert.False(await _limiter.TryTakeListCreationAsync("phone-1", "198.51.100.1"));
        Assert.False(await _limiter.TryTakeListCreationAsync("phone-2", "203.0.113.7"));
        Assert.True(await _limiter.TryTakeListCreationAsync("phone-2", "198.51.100.1"));
    }

    [Fact]
    public void Development_DefaultsTheLimitsHigh_AndConfigCanOverride()
    {
        var empty = new ConfigurationBuilder().Build();
        Assert.Equal(10, SharingLimits.FromConfiguration(empty, isDevelopment: false).RedeemAttemptsPerIpPerHour);
        Assert.Equal(100_000, SharingLimits.FromConfiguration(empty, isDevelopment: true).RedeemAttemptsPerIpPerHour);

        var configured = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["Sharing:ListsCreatedPerIpPerHour"] = "5",
            ["Sharing:RedeemAttemptsPerDevicePerHour"] = "0", // never allowed to switch a limit off
        }).Build();
        var limits = SharingLimits.FromConfiguration(configured, isDevelopment: false);
        Assert.Equal(5, limits.ListsCreatedPerIpPerHour);
        Assert.Equal(10, limits.RedeemAttemptsPerDevicePerHour);
    }
}
