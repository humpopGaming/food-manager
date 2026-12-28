using SQLite;

namespace FoodManager.Api.Services;

/// <summary>The hash of the secret each app install sends with every shared-list call
/// (<see cref="DeviceAuthenticator"/>). Only the hash is stored; the secret itself never is.</summary>
public interface IDeviceSecretRepository
{
    /// <summary>The stored hash for <paramref name="deviceId"/>, or null when none is registered.</summary>
    Task<string?> GetHashAsync(string deviceId);

    /// <summary>Stores <paramref name="secretHash"/> only if the device has none yet (atomic in the
    /// store). True for the one call that registered it; false if a hash was already there.</summary>
    Task<bool> TryRegisterAsync(string deviceId, string secretHash);
}

public class DeviceSecret
{
    [PrimaryKey]
    public string DeviceId { get; set; } = string.Empty;

    public string SecretHash { get; set; } = string.Empty;

    public DateTimeOffset RegisteredAt { get; set; }
}

public class SqliteDeviceSecretRepository : IDeviceSecretRepository
{
    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteDeviceSecretRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public async Task<string?> GetHashAsync(string deviceId)
    {
        await EnsureInitialisedAsync();
        var row = await _db.FindAsync<DeviceSecret>(deviceId);
        return row?.SecretHash;
    }

    public async Task<bool> TryRegisterAsync(string deviceId, string secretHash)
    {
        await EnsureInitialisedAsync();
        var registered = false;
        // Check and insert in one transaction: SQLiteAsyncConnection runs it on its single
        // connection, so two callers can never both see "no row" and both insert.
        await _db.RunInTransactionAsync(conn =>
        {
            if (conn.Find<DeviceSecret>(deviceId) is not null) return;
            conn.Insert(new DeviceSecret { DeviceId = deviceId, SecretHash = secretHash, RegisteredAt = DateTimeOffset.UtcNow });
            registered = true;
        });
        return registered;
    }

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<DeviceSecret>();
        _initialised = true;
    }
}
