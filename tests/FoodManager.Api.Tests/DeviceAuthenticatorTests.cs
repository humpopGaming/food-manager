using FoodManager.Api.Services;
using Microsoft.AspNetCore.Http;
using Xunit;

namespace FoodManager.Api.Tests;

public class DeviceAuthenticatorTests : IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"device-auth-{Guid.NewGuid():N}.db");
    private readonly SqliteDeviceSecretRepository _repo;
    private readonly DeviceAuthenticator _auth;

    private static readonly string Secret = new('a', 43);
    private static readonly string OtherSecret = new('b', 43);

    public DeviceAuthenticatorTests()
    {
        _repo = new SqliteDeviceSecretRepository(_dbPath);
        _auth = new DeviceAuthenticator(_repo, new HttpContextAccessor());
    }

    public void Dispose() { try { File.Delete(_dbPath); } catch (IOException) { } }

    [Fact]
    public async Task FirstCallFromADevice_RegistersItsSecret()
    {
        var deviceId = Guid.NewGuid().ToString();

        Assert.Equal(DeviceCheck.Ok, await _auth.VerifyAsync(deviceId, Secret));
        Assert.NotNull(await _repo.GetHashAsync(deviceId));
        Assert.Equal(DeviceCheck.Ok, await _auth.VerifyAsync(deviceId, Secret));
    }

    [Fact]
    public async Task AnotherSecretForARegisteredDevice_IsRefused()
    {
        var deviceId = Guid.NewGuid().ToString();
        await _auth.VerifyAsync(deviceId, Secret);

        Assert.Equal(DeviceCheck.WrongSecret, await _auth.VerifyAsync(deviceId, OtherSecret));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("too-short")]
    public async Task MissingOrWeakSecret_IsRefused_AndRegistersNothing(string? secret)
    {
        var deviceId = Guid.NewGuid().ToString();

        Assert.Equal(DeviceCheck.MissingSecret, await _auth.VerifyAsync(deviceId, secret));
        Assert.Null(await _repo.GetHashAsync(deviceId));
    }

    [Theory]
    [InlineData(null)]
    [InlineData(" ")]
    [InlineData("google:1234567890")] // an Alexa account's membership key, never a phone
    [InlineData("account:6f1c9e1a-0000-0000-0000-000000000000")]
    public async Task InvalidDeviceId_IsRefused(string? deviceId)
    {
        Assert.Equal(DeviceCheck.InvalidDevice, await _auth.VerifyAsync(deviceId, Secret));
    }

    [Fact]
    public async Task OverlongDeviceId_IsRefused()
    {
        Assert.Equal(DeviceCheck.InvalidDevice, await _auth.VerifyAsync(new string('d', 101), Secret));
    }

    [Fact]
    public async Task ReadsTheSecretFromTheRequestHeader()
    {
        var deviceId = Guid.NewGuid().ToString();
        var http = new DefaultHttpContext();
        http.Request.Headers[DeviceAuthenticator.SecretHeader] = Secret;
        var auth = new DeviceAuthenticator(_repo, new HttpContextAccessor { HttpContext = http });

        Assert.Equal(DeviceCheck.Ok, await auth.VerifyAsync(deviceId));
        Assert.Equal(DeviceCheck.Ok, await _auth.VerifyAsync(deviceId, Secret));
    }

    [Fact]
    public async Task NoRequestHeader_IsMissingSecret()
    {
        var auth = new DeviceAuthenticator(_repo, new HttpContextAccessor { HttpContext = new DefaultHttpContext() });

        Assert.Equal(DeviceCheck.MissingSecret, await auth.VerifyAsync(Guid.NewGuid().ToString()));
    }
}
