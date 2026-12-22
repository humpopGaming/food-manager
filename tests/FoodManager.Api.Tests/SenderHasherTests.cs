using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Spec 033, D-5: a sender is a salted hash of their address that only lasts a day.</summary>
public sealed class SenderHasherTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), $"foodmgr-sender-{Guid.NewGuid():N}");
    private readonly SenderHasher _hasher;
    private static readonly DateOnly Today = DateOnly.FromDateTime(DateTime.UtcNow);

    public SenderHasherTests() => _hasher = new SenderHasher(new JsonCategorisationQualityRepository(_dir));

    public void Dispose()
    {
        if (Directory.Exists(_dir)) Directory.Delete(_dir, recursive: true);
    }

    [Fact]
    public async Task SameAddressSameDay_SameHash_Of16HexWithNoAddressInIt()
    {
        var hash = await _hasher.HashAsync("203.0.113.7", Today);

        Assert.Equal(hash, await _hasher.HashAsync("203.0.113.7", Today));
        Assert.Matches("^[0-9a-f]{16}$", hash);
    }

    [Fact]
    public async Task ADifferentAddressOrDay_DifferentHash()
    {
        var hash = await _hasher.HashAsync("203.0.113.7", Today);

        Assert.NotEqual(hash, await _hasher.HashAsync("203.0.113.8", Today));
        Assert.NotEqual(hash, await _hasher.HashAsync("203.0.113.7", Today.AddDays(1)));
    }

    [Fact]
    public async Task Ipv6InTheSameSlash64_IsOneSender()
    {
        Assert.Equal(await _hasher.HashAsync("2001:db8:1:2::1", Today), await _hasher.HashAsync("2001:db8:1:2:ffff::9", Today));
        Assert.NotEqual(await _hasher.HashAsync("2001:db8:1:2::1", Today), await _hasher.HashAsync("2001:db8:1:3::1", Today));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("not-an-address")]
    public async Task NoAddress_IsUnknown(string? address) =>
        Assert.Equal("unknown", await _hasher.HashAsync(address, Today));
}
