using FoodManager.Api.Controllers;
using FoodManager.Api.Models;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.Extensions.Configuration;
using Moq;
using System.Text.Json;
using Xunit;

namespace FoodManager.Api.Tests;

public class GoogleControllerTests
{
    private readonly Mock<IShoppingListRepository> _mockRepo;
    private readonly GoogleController _controller;
    private static readonly Guid UncategorizedId = Guid.Parse("00000000-0009-0009-0009-000000000000");

    public GoogleControllerTests()
    {
        _mockRepo = new Mock<IShoppingListRepository>();

        _controller = new GoogleController(_mockRepo.Object);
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
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);

        await _controller.Post(BuildRequest("Add Item", new() { ["item"] = "milk" }));

        _mockRepo.Verify(r => r.AddAsync(It.Is<ShoppingItem>(i =>
            i.Name == "Milk" && i.CategoryId == UncategorizedId && i.Source == ItemSource.Voice)), Times.Once);
    }

    [Fact]
    public async Task Post_AddItemIntent_ValidRequest_ReturnsFulfillmentText()
    {
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);

        var result = await _controller.Post(BuildRequest("Add Item", new() { ["item"] = "milk" }));

        var ok = Assert.IsType<OkObjectResult>(result);
        var json = JsonSerializer.Serialize(ok.Value);
        Assert.Contains("fulfillmentText", json, StringComparison.OrdinalIgnoreCase);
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
    public async Task Post_DeleteItemIntent_ExistingItem_Deletes()
    {
        var itemId = Guid.NewGuid();
        var existing = new ShoppingItem { Id = itemId, Name = "milk", CategoryId = Guid.NewGuid() };
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([existing]);
        _mockRepo.Setup(r => r.DeleteAsync(itemId)).Returns(Task.CompletedTask);

        var result = await _controller.Post(BuildRequest("Delete Item", new() { ["item"] = "milk" }));

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.DeleteAsync(itemId), Times.Once);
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
    public async Task Post_EditItem_ExistingItem_Updates()
    {
        var itemId = Guid.NewGuid();
        var existing = new ShoppingItem { Id = itemId, Name = "milk", CategoryId = Guid.NewGuid() };
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([existing]);
        _mockRepo.Setup(r => r.UpdateAsync(It.IsAny<ShoppingItem>()))
                 .ReturnsAsync((ShoppingItem i) => i);

        var result = await _controller.Post(
            BuildRequest("Edit Item", new() { ["item"] = "milk", ["number"] = "2", ["unit"] = "litres" }));

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.UpdateAsync(It.Is<ShoppingItem>(i =>
            i.Id == itemId && i.Quantity == 2m && i.Unit == "litres")), Times.Once);
    }

    private async Task<ShoppingItem> EditAsync(ShoppingItem existing, Dictionary<string, string?> parameters)
    {
        ShoppingItem? saved = null;
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([existing]);
        _mockRepo.Setup(r => r.UpdateAsync(It.IsAny<ShoppingItem>()))
                 .Callback((ShoppingItem i) => saved = i)
                 .ReturnsAsync((ShoppingItem i) => i);

        await _controller.Post(BuildRequest("Edit Item", parameters));

        return saved!;
    }

    [Fact]
    public async Task Post_EditItem_QuantityOnly_KeepsTheUsersCategory()
    {
        var chosen = Guid.NewGuid();
        var existing = new ShoppingItem { Id = Guid.NewGuid(), Name = "eggs", CategoryId = chosen };

        var saved = await EditAsync(existing, new() { ["item"] = "eggs", ["number"] = "12" });

        Assert.Equal(chosen, saved.CategoryId);
        Assert.Equal(ItemSource.Manual, saved.Source);
    }

    [Fact]
    public async Task Post_EditItem_Rename_LeavesTheCategoryForTheAppToChoose()
    {
        var existing = new ShoppingItem { Id = Guid.NewGuid(), Name = "milk", CategoryId = Guid.NewGuid() };

        var saved = await EditAsync(existing, new() { ["item"] = "milk", ["newItem"] = "washing powder" });

        Assert.Equal(UncategorizedId, saved.CategoryId);
        Assert.Equal(ItemSource.Voice, saved.Source);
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
