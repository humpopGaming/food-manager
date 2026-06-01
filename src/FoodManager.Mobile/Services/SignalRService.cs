using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.SignalR.Client;

namespace FoodManager.Mobile.Services;

public class SignalRService : ISignalRService, IAsyncDisposable
{
    private HubConnection? _connection;

    public bool IsConnected =>
        _connection?.State == HubConnectionState.Connected;

    public event EventHandler<ShoppingItemDto>? ItemAdded;
    public event EventHandler<ShoppingItemDto>? ItemUpdated;
    public event EventHandler<Guid>? ItemDeleted;
    public event EventHandler? PurchasedCleared;
    public event EventHandler<CategoryDto>? CategoryChanged;
    public event EventHandler? Reconnecting;
    public event EventHandler? Reconnected;
    public event EventHandler? Closed;

    public async Task ConnectAsync(string hubUrl)
    {
        if (_connection is not null)
            await DisconnectAsync();

        _connection = new HubConnectionBuilder()
            .WithUrl(hubUrl)
            .WithAutomaticReconnect()
            .Build();

        _connection.On<ShoppingItemDto>("ItemAdded",    dto => Dispatch(() => ItemAdded?.Invoke(this, dto)));
        _connection.On<ShoppingItemDto>("ItemUpdated",  dto => Dispatch(() => ItemUpdated?.Invoke(this, dto)));
        _connection.On<Guid>("ItemDeleted",             id  => Dispatch(() => ItemDeleted?.Invoke(this, id)));
        _connection.On("PurchasedCleared",                   () => Dispatch(() => PurchasedCleared?.Invoke(this, EventArgs.Empty)));
        _connection.On<CategoryDto>("CategoryChanged",  dto => Dispatch(() => CategoryChanged?.Invoke(this, dto)));

        _connection.Reconnecting  += _ => { Dispatch(() => Reconnecting?.Invoke(this, EventArgs.Empty));  return Task.CompletedTask; };
        _connection.Reconnected   += _ => { Dispatch(() => Reconnected?.Invoke(this, EventArgs.Empty));   return Task.CompletedTask; };
        _connection.Closed        += _ => { Dispatch(() => Closed?.Invoke(this, EventArgs.Empty));        return Task.CompletedTask; };

        await _connection.StartAsync();
    }

    public async Task DisconnectAsync()
    {
        if (_connection is not null)
        {
            await _connection.StopAsync();
            await _connection.DisposeAsync();
            _connection = null;
        }
    }

    private static void Dispatch(Action action) =>
        MainThread.BeginInvokeOnMainThread(action);

    public async ValueTask DisposeAsync()
    {
        if (_connection is not null)
            await _connection.DisposeAsync();
    }
}
