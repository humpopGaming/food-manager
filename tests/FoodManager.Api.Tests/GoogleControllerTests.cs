using FoodManager.Api.Controllers;
using FoodManager.Api.Hubs;
using FoodManager.Api.Models;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.AspNetCore.SignalR;
using Microsoft.Extensions.Configuration;
using Moq;
using System.Text.Json;
using Xunit;

namespace FoodManager.Api.Tests;

public class GoogleControllerTests
{
    private readonly Mock<IShoppingListRepository> _mockRepo;
    private readonly Mock<IAiCategorizationService> _mockCategorization;
    private readonly Mock<ICategoryRepository> _mockCategoryRepo;
    private readonly Mock<IHubContext<ShoppingHub>> _mockHub;
    private readonly Mock<IClientProxy> _mockClientProxy;
    private readonly GoogleController _controller;

    public GoogleControllerTests()
    {
        _mockRepo = new Mock<IShoppingListRepository>();
        _mockCategorization = new Mock<IAiCategorizationService>();
        _mockCategoryRepo = new Mock<ICategoryRepository>();
        _mockHub = new Mock<IHubContext<ShoppingHub>>();

        var mockClients = new Mock<IHubClients>();
        _mockClientProxy = new Mock<IClientProxy>();
        _mockHub.Setup(h => h.Clients).Returns(mockClients.Object);
        mockClients.Setup(c => c.Group(It.IsAny<string>())).Returns(_mockClientProxy.Object);
        _mockClientProxy
            .Setup(p => p.SendCoreAsync(It.IsAny<string>(), It.IsAny<object?[]>(), It.IsAny<CancellationToken>()))
            .Returns(Task.CompletedTask);

        _controller = new GoogleController(
            _mockRepo.Object,
            _mockCategorization.Object,
            _mockCategoryRepo.Object,
            _mockHub.Object);
    }

    private static GoogleWebhookRequest BuildRequest(string intent, Dictionary<string, string?> parameters) =>
        new()
        {
            QueryResult = new QueryResult
            {
                Intent = new IntentInfo { DisplayName = intent },
                Parameters = parameters
            }
        };

    // ── Add Item ──────────────────────────────────────────────────────────────

    [Fact]
    public async Task Post_AddItemIntent_ValidRequest_AddsItemToRepository()
    {
        var category = new Category { Id = Guid.NewGuid(), Name = "Dairy" };
        _mockCategorization.Setup(s => s.SuggestCategoryAsync("milk")).ReturnsAsync("Dairy");
        _mockCategoryRepo.Setup(r => r.GetByNameAsync("Dairy")).ReturnsAsync(category);
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);

        await _controller.Post(BuildRequest("Add Item", new() { ["item"] = "milk" }));

        _mockRepo.Verify(r => r.AddAsync(It.Is<ShoppingItem>(i =>
            i.Name == "milk" && i.CategoryId == category.Id && i.Source == ItemSource.Voice)), Times.Once);
    }

    [Fact]
    public async Task Post_AddItemIntent_ValidRequest_ReturnsFulfillmentText()
    {
        var category = new Category { Id = Guid.NewGuid(), Name = "Dairy" };
        _mockCategorization.Setup(s => s.SuggestCategoryAsync("milk")).ReturnsAsync("Dairy");
        _mockCategoryRepo.Setup(r => r.GetByNameAsync("Dairy")).ReturnsAsync(category);
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);

        var result = await _controller.Post(BuildRequest("Add Item", new() { ["item"] = "milk" }));

        var ok = Assert.IsType<OkObjectResult>(result);
        var json = JsonSerializer.Serialize(ok.Value);
        Assert.Contains("fulfillmentText", json, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public async Task Post_AddItemIntent_ValidRequest_BroadcastsItemAddedViaSignalR()
    {
        var category = new Category { Id = Guid.NewGuid(), Name = "Dairy" };
        _mockCategorization.Setup(s => s.SuggestCategoryAsync("milk")).ReturnsAsync("Dairy");
        _mockCategoryRepo.Setup(r => r.GetByNameAsync("Dairy")).ReturnsAsync(category);
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);

        await _controller.Post(BuildRequest("Add Item", new() { ["item"] = "milk" }));

        _mockClientProxy.Verify(p =>
            p.SendCoreAsync("ItemAdded", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task Post_AddItemIntent_MissingItem_ReturnsFulfillmentTextWithoutAdding()
    {
        var result = await _controller.Post(BuildRequest("Add Item", new()));

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.AddAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }

    // ── Delete Item ───────────────────────────────────────────────────────────

    [Fact]
    public async Task Post_DeleteItemIntent_ExistingItem_DeletesAndBroadcasts()
    {
        var itemId = Guid.NewGuid();
        var existing = new ShoppingItem { Id = itemId, Name = "milk", CategoryId = Guid.NewGuid() };
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([existing]);
        _mockRepo.Setup(r => r.DeleteAsync(itemId)).Returns(Task.CompletedTask);

        var result = await _controller.Post(BuildRequest("Delete Item", new() { ["item"] = "milk" }));

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.DeleteAsync(itemId), Times.Once);
        _mockClientProxy.Verify(p =>
            p.SendCoreAsync("ItemDeleted", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task Post_DeleteItemIntent_NonExistentItem_ReturnsNotFoundFulfillment()
    {
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([]);

        var result = await _controller.Post(BuildRequest("Delete Item", new() { ["item"] = "milk" }));

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.DeleteAsync(It.IsAny<Guid>()), Times.Never);
    }

    // ── Unknown Intent ────────────────────────────────────────────────────────

    [Fact]
    public async Task Post_UnknownIntent_ReturnsFallbackWithoutAdding()
    {
        var result = await _controller.Post(BuildRequest("Unknown Intent", new()));

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.AddAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }

    // ── Edit Item (T062) ──────────────────────────────────────────────────────

    [Fact]
    public async Task Post_EditItem_ExistingItem_UpdatesAndBroadcasts()
    {
        var itemId = Guid.NewGuid();
        var existing = new ShoppingItem { Id = itemId, Name = "milk", CategoryId = Guid.NewGuid() };
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([existing]);
        _mockRepo.Setup(r => r.UpdateAsync(It.IsAny<ShoppingItem>()))
                 .ReturnsAsync((ShoppingItem i) => i);

        var result = await _controller.Post(
            BuildRequest("Edit Item", new() { ["item"] = "milk", ["quantity"] = "2", ["unit"] = "litres" }));

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.UpdateAsync(It.Is<ShoppingItem>(i =>
            i.Id == itemId && i.Quantity == 2m && i.Unit == "litres")), Times.Once);
        _mockClientProxy.Verify(p =>
            p.SendCoreAsync("ItemUpdated", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task Post_EditItem_NonExistentItem_ReturnsFulfillmentError()
    {
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([]);

        var result = await _controller.Post(
            BuildRequest("Edit Item", new() { ["item"] = "eggs" }));

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.UpdateAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }
}

// ── GoogleWebhookAuthFilter Tests (T066) ─────────────────────────────────────

public class GoogleWebhookAuthFilterTests
{
    private const string SharedSecret = "test-secret-value";

    private static ActionExecutingContext BuildActionContext(string? headerValue = SharedSecret)
    {
        var ctx = new DefaultHttpContext();
        if (headerValue is not null)
            ctx.Request.Headers["X-Google-Shared-Secret"] = headerValue;

        var config = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["GoogleWebhook:SharedSecret"] = SharedSecret })
            .Build();

        var actionContext = new ActionContext(ctx, new Microsoft.AspNetCore.Routing.RouteData(),
            new Microsoft.AspNetCore.Mvc.Abstractions.ActionDescriptor());
        return new ActionExecutingContext(actionContext, [], new Dictionary<string, object?>(), controller: null!);
    }

    [Fact]
    public void OnActionExecuting_ValidSecret_DoesNotSetResult()
    {
        var config = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["GoogleWebhook:SharedSecret"] = SharedSecret })
            .Build();
        var filter = new GoogleWebhookAuthFilter(config);
        var context = BuildActionContext(SharedSecret);

        filter.OnActionExecuting(context);

        Assert.Null(context.Result);
    }

    [Fact]
    public void OnActionExecuting_WrongSecret_SetsUnauthorizedResult()
    {
        var config = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["GoogleWebhook:SharedSecret"] = SharedSecret })
            .Build();
        var filter = new GoogleWebhookAuthFilter(config);
        var context = BuildActionContext("wrong-secret");

        filter.OnActionExecuting(context);

        Assert.IsType<UnauthorizedResult>(context.Result);
    }

    [Fact]
    public void OnActionExecuting_MissingHeader_SetsUnauthorizedResult()
    {
        var config = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["GoogleWebhook:SharedSecret"] = SharedSecret })
            .Build();
        var filter = new GoogleWebhookAuthFilter(config);
        var context = BuildActionContext(null);

        filter.OnActionExecuting(context);

        Assert.IsType<UnauthorizedResult>(context.Result);
    }
}
