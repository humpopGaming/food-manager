using Microsoft.AspNetCore.SignalR;

namespace FoodManager.Api.Services;

/// <summary>A <see cref="IHubContext{THub}"/> that broadcasts to nobody — used where a controller
/// requires a hub context constructor dependency (e.g. <c>AlexaController</c>, reused as-is by
/// <c>FoodManager.AlexaLambda</c>) but no real SignalR host is running, because the direct-Lambda
/// Alexa entrypoint deliberately skips the ASP.NET Core host entirely to protect cold-start time
/// (design doc architecture issue 1). <c>ShoppingHub</c> itself is unused today (no client connects
/// to it — see CLAUDE.md), so a no-op here changes no observable behavior.</summary>
public sealed class NoOpHubContext<THub> : IHubContext<THub> where THub : Hub
{
    public IHubClients Clients { get; } = new NoOpHubClients();
    public IGroupManager Groups { get; } = new NoOpGroupManager();

    private sealed class NoOpHubClients : IHubClients
    {
        private static readonly IClientProxy Proxy = new NoOpClientProxy();
        public IClientProxy All => Proxy;
        public IClientProxy AllExcept(IReadOnlyList<string> excludedConnectionIds) => Proxy;
        public IClientProxy Client(string connectionId) => Proxy;
        public IClientProxy Clients(IReadOnlyList<string> connectionIds) => Proxy;
        public IClientProxy Group(string groupName) => Proxy;
        public IClientProxy GroupExcept(string groupName, IReadOnlyList<string> excludedConnectionIds) => Proxy;
        public IClientProxy Groups(IReadOnlyList<string> groupNames) => Proxy;
        public IClientProxy User(string userId) => Proxy;
        public IClientProxy Users(IReadOnlyList<string> userIds) => Proxy;
    }

    private sealed class NoOpClientProxy : IClientProxy
    {
        public Task SendCoreAsync(string method, object?[] args, CancellationToken cancellationToken = default)
            => Task.CompletedTask;
    }

    private sealed class NoOpGroupManager : IGroupManager
    {
        public Task AddToGroupAsync(string connectionId, string groupName, CancellationToken cancellationToken = default)
            => Task.CompletedTask;
        public Task RemoveFromGroupAsync(string connectionId, string groupName, CancellationToken cancellationToken = default)
            => Task.CompletedTask;
    }
}
