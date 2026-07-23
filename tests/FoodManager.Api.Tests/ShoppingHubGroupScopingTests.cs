using FoodManager.Api.Hubs;
using FoodManager.Shared.Dtos;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Http.Connections.Features;
using Microsoft.AspNetCore.Http.Features;
using Microsoft.AspNetCore.SignalR;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

public class ShoppingHubGroupScopingTests
{
    // Context.GetHttpContext() (used by ShoppingHub.OnConnectedAsync) reads this SignalR-specific
    // feature — Microsoft.AspNetCore.Http.Connections.Features.IHttpContextFeature, not the
    // general ASP.NET Core hosting one — off HubCallerContext.Features. No public concrete type
    // implements it, so tests need their own tiny stand-in.
    private sealed class TestHttpContextFeature : IHttpContextFeature
    {
        public HttpContext? HttpContext { get; set; }
    }

    private static IFeatureCollection FeaturesFor(HttpContext httpContext)
    {
        var features = new FeatureCollection();
        features.Set<IHttpContextFeature>(new TestHttpContextFeature { HttpContext = httpContext });
        return features;
    }

    private readonly Mock<IHubContext<ShoppingHub>> _mockHub;
    private readonly Mock<IHubClients> _mockClients;
    private readonly Mock<IClientProxy> _mockGroupProxy;

    public ShoppingHubGroupScopingTests()
    {
        _mockHub = new Mock<IHubContext<ShoppingHub>>();
        _mockClients = new Mock<IHubClients>();
        _mockGroupProxy = new Mock<IClientProxy>();
        _mockHub.Setup(h => h.Clients).Returns(_mockClients.Object);
        _mockClients.Setup(c => c.Group(It.IsAny<string>())).Returns(_mockGroupProxy.Object);
        _mockGroupProxy
            .Setup(p => p.SendCoreAsync(It.IsAny<string>(), It.IsAny<object?[]>(), It.IsAny<CancellationToken>()))
            .Returns(Task.CompletedTask);
    }

    private static ShoppingItemDto SampleDto() =>
        new(Guid.NewGuid(), "Milk", 2m, "L", Guid.NewGuid(), "Dairy", "Manual", false, DateTimeOffset.UtcNow, DateTimeOffset.UtcNow);

    [Fact]
    public async Task NotifyItemAdded_HouseholdScoped_CallsGroupWithHouseholdId_NeverLegacyGroup()
    {
        var householdId = Guid.NewGuid().ToString();

        await ShoppingHub.NotifyItemAdded(_mockHub.Object, householdId, SampleDto());

        _mockClients.Verify(c => c.Group(householdId), Times.Once);
        _mockClients.Verify(c => c.Group("ShoppingList"), Times.Never);
        _mockGroupProxy.Verify(p => p.SendCoreAsync("ItemAdded", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task NotifyItemUpdated_HouseholdScoped_CallsGroupWithHouseholdId_NeverLegacyGroup()
    {
        var householdId = Guid.NewGuid().ToString();

        await ShoppingHub.NotifyItemUpdated(_mockHub.Object, householdId, SampleDto());

        _mockClients.Verify(c => c.Group(householdId), Times.Once);
        _mockClients.Verify(c => c.Group("ShoppingList"), Times.Never);
        _mockGroupProxy.Verify(p => p.SendCoreAsync("ItemUpdated", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task NotifyItemDeleted_HouseholdScoped_CallsGroupWithHouseholdId_NeverLegacyGroup()
    {
        var householdId = Guid.NewGuid().ToString();
        var itemId = Guid.NewGuid();

        await ShoppingHub.NotifyItemDeleted(_mockHub.Object, householdId, itemId);

        _mockClients.Verify(c => c.Group(householdId), Times.Once);
        _mockClients.Verify(c => c.Group("ShoppingList"), Times.Never);
        _mockGroupProxy.Verify(p => p.SendCoreAsync("ItemDeleted", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task NotifyListRenamed_HouseholdScoped_CallsGroupWithHouseholdId()
    {
        var householdId = Guid.NewGuid().ToString();

        await ShoppingHub.NotifyListRenamed(_mockHub.Object, householdId, "New Name");

        _mockClients.Verify(c => c.Group(householdId), Times.Once);
        _mockGroupProxy.Verify(
            p => p.SendCoreAsync("ListRenamed", It.Is<object?[]>(a => a.Length == 1 && (string?)a[0] == "New Name"), It.IsAny<CancellationToken>()),
            Times.Once);
    }

    [Fact]
    public async Task NotifyListDeleted_HouseholdScoped_CallsGroupWithHouseholdId()
    {
        var householdId = Guid.NewGuid().ToString();

        await ShoppingHub.NotifyListDeleted(_mockHub.Object, householdId);

        _mockClients.Verify(c => c.Group(householdId), Times.Once);
        _mockGroupProxy.Verify(p => p.SendCoreAsync("ListDeleted", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task NotifyMemberRemoved_HouseholdScoped_CallsGroupWithHouseholdIdAndDeviceId()
    {
        var householdId = Guid.NewGuid().ToString();

        await ShoppingHub.NotifyMemberRemoved(_mockHub.Object, householdId, "device-9");

        _mockClients.Verify(c => c.Group(householdId), Times.Once);
        _mockGroupProxy.Verify(
            p => p.SendCoreAsync("MemberRemoved", It.Is<object?[]>(a => a.Length == 1 && (string?)a[0] == "device-9"), It.IsAny<CancellationToken>()),
            Times.Once);
    }

    [Fact]
    public async Task OnConnectedAsync_HouseholdIdQueryParamPresent_JoinsThatGroup()
    {
        var householdId = Guid.NewGuid().ToString();
        var httpContext = new DefaultHttpContext();
        httpContext.Request.QueryString = new QueryString($"?householdId={householdId}");

        var mockContext = new Mock<HubCallerContext>();
        mockContext.Setup(c => c.ConnectionId).Returns("conn-1");
        mockContext.Setup(c => c.Features).Returns(FeaturesFor(httpContext));

        var mockGroups = new Mock<IGroupManager>();
        mockGroups.Setup(g => g.AddToGroupAsync("conn-1", householdId, default)).Returns(Task.CompletedTask);

        var hub = new ShoppingHub { Context = mockContext.Object, Groups = mockGroups.Object };

        await hub.OnConnectedAsync();

        mockGroups.Verify(g => g.AddToGroupAsync("conn-1", householdId, default), Times.Once);
    }

    [Fact]
    public async Task OnConnectedAsync_NoHouseholdIdQueryParam_DoesNotJoinLegacyGroup()
    {
        var httpContext = new DefaultHttpContext();

        var mockContext = new Mock<HubCallerContext>();
        mockContext.Setup(c => c.ConnectionId).Returns("conn-2");
        mockContext.Setup(c => c.Features).Returns(FeaturesFor(httpContext));

        var mockGroups = new Mock<IGroupManager>();

        var hub = new ShoppingHub { Context = mockContext.Object, Groups = mockGroups.Object };

        await hub.OnConnectedAsync();

        mockGroups.Verify(g => g.AddToGroupAsync(It.IsAny<string>(), "ShoppingList", default), Times.Never);
    }
}
