using FoodManager.Api.Services;
using Moq;

namespace FoodManager.Api.Tests;

/// <summary>Test doubles for list-sharing security: a device authenticator that accepts any
/// well-formed device id (tests that are about something else), and a real limiter on a throwaway
/// SQLite counter store.</summary>
internal static class TestDevices
{
    public static Mock<IDeviceAuthenticator> AllowAll()
    {
        var mock = new Mock<IDeviceAuthenticator>();
        mock.Setup(d => d.VerifyAsync(It.IsAny<string?>()))
            .ReturnsAsync((string? id) => string.IsNullOrWhiteSpace(id) ? DeviceCheck.InvalidDevice : DeviceCheck.Ok);
        return mock;
    }

    public static SharingLimiter Limiter(SharingLimits? limits = null) => new(
        new SqliteEmailCodeRepository(Path.Combine(Path.GetTempPath(), $"sharing-counters-{Guid.NewGuid():N}.db")),
        limits ?? new SharingLimits(),
        TimeProvider.System);
}
