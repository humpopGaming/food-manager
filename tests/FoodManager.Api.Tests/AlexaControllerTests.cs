using Alexa.NET.Request;
using Alexa.NET.Request.Type;
using FoodManager.Api.Controllers;
using FoodManager.Api.Hubs;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

public class AlexaControllerTests
{
    private readonly Mock<IShoppingListRepository> _mockRepo;
    private readonly Mock<IAiCategorizationService> _mockCategorization;
    private readonly Mock<ICategoryRepository> _mockCategoryRepo;
    private readonly Mock<IHubContext<ShoppingHub>> _mockHub;
    private readonly Mock<IClientProxy> _mockClientProxy;
    private readonly AlexaController _controller;

    public AlexaControllerTests()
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

        _controller = new AlexaController(
            _mockRepo.Object,
            _mockCategorization.Object,
            _mockCategoryRepo.Object,
            _mockHub.Object);
    }

    private static SkillRequest BuildAddItemRequest(string itemName, DateTime? timestamp = null) =>
        new()
        {
            Request = new IntentRequest
            {
                Intent = new Intent
                {
                    Name = "AddItemIntent",
                    Slots = new Dictionary<string, Slot>
                    {
                        ["item"] = new() { Name = "item", Value = itemName }
                    }
                },
                Timestamp = timestamp ?? DateTime.UtcNow
            }
        };

    private static SkillRequest BuildRequestWithNoSlots(string intentName) =>
        new()
        {
            Request = new IntentRequest
            {
                Intent = new Intent
                {
                    Name = intentName,
                    Slots = new Dictionary<string, Slot>()
                },
                Timestamp = DateTime.UtcNow
            }
        };

    // ── Add Item ──────────────────────────────────────────────────────────────

    [Fact]
    public async Task Post_AddItemIntent_ValidRequest_AddsItemToRepository()
    {
        var category = new Category { Id = Guid.NewGuid(), Name = "Dairy" };
        _mockCategorization.Setup(s => s.SuggestCategoryAsync("milk")).ReturnsAsync("Dairy");
        _mockCategoryRepo.Setup(r => r.GetByNameAsync("Dairy")).ReturnsAsync(category);
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>()))
                 .ReturnsAsync((ShoppingItem i) => i);

        await _controller.Post(BuildAddItemRequest("milk"));

        _mockRepo.Verify(r => r.AddAsync(It.Is<ShoppingItem>(i =>
            i.Name == "milk" &&
            i.CategoryId == category.Id &&
            i.Source == ItemSource.Voice)), Times.Once);
    }

    [Fact]
    public async Task Post_AddItemIntent_ValidRequest_ReturnsOkWithSkillResponse()
    {
        var category = new Category { Id = Guid.NewGuid(), Name = "Dairy" };
        _mockCategorization.Setup(s => s.SuggestCategoryAsync("milk")).ReturnsAsync("Dairy");
        _mockCategoryRepo.Setup(r => r.GetByNameAsync("Dairy")).ReturnsAsync(category);
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>()))
                 .ReturnsAsync((ShoppingItem i) => i);

        var result = await _controller.Post(BuildAddItemRequest("milk"));

        var ok = Assert.IsType<OkObjectResult>(result);
        Assert.NotNull(ok.Value);
    }

    [Fact]
    public async Task Post_AddItemIntent_ValidRequest_BroadcastsItemAddedViaSignalR()
    {
        var category = new Category { Id = Guid.NewGuid(), Name = "Dairy" };
        _mockCategorization.Setup(s => s.SuggestCategoryAsync("milk")).ReturnsAsync("Dairy");
        _mockCategoryRepo.Setup(r => r.GetByNameAsync("Dairy")).ReturnsAsync(category);
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>()))
                 .ReturnsAsync((ShoppingItem i) => i);

        await _controller.Post(BuildAddItemRequest("milk"));

        _mockClientProxy.Verify(p =>
            p.SendCoreAsync("ItemAdded", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task Post_AddItemIntent_NoItemSlot_ReturnsErrorSpeechWithoutAdding()
    {
        var result = await _controller.Post(BuildRequestWithNoSlots("AddItemIntent"));

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.AddAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }

    [Fact]
    public async Task Post_AddItemIntent_ExpiredTimestamp_ReturnsExpiredSpeechWithoutAdding()
    {
        var oldTimestamp = DateTime.UtcNow.AddSeconds(-200);
        var result = await _controller.Post(BuildAddItemRequest("milk", oldTimestamp));

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.AddAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }

    [Fact]
    public async Task Post_UnknownIntent_ReturnsFallbackSpeechWithoutAdding()
    {
        var result = await _controller.Post(BuildRequestWithNoSlots("SomeUnknownIntent"));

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

        var request = new SkillRequest
        {
            Request = new IntentRequest
            {
                Intent = new Intent
                {
                    Name = "DeleteItemIntent",
                    Slots = new Dictionary<string, Slot> { ["item"] = new() { Name = "item", Value = "milk" } }
                },
                Timestamp = DateTime.UtcNow
            }
        };

        var result = await _controller.Post(request);

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.DeleteAsync(itemId), Times.Once);
        _mockClientProxy.Verify(p =>
            p.SendCoreAsync("ItemDeleted", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task Post_DeleteItemIntent_NonExistentItem_ReturnsNotFoundSpeech()
    {
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([]);

        var request = new SkillRequest
        {
            Request = new IntentRequest
            {
                Intent = new Intent
                {
                    Name = "DeleteItemIntent",
                    Slots = new Dictionary<string, Slot> { ["item"] = new() { Name = "item", Value = "milk" } }
                },
                Timestamp = DateTime.UtcNow
            }
        };

        var result = await _controller.Post(request);

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.DeleteAsync(It.IsAny<Guid>()), Times.Never);
    }

    // ── Edit Item (T060) ──────────────────────────────────────────────────────

    [Fact]
    public async Task Post_EditItemIntent_ExistingItem_UpdatesAndBroadcasts()
    {
        var itemId = Guid.NewGuid();
        var existing = new ShoppingItem { Id = itemId, Name = "milk", CategoryId = Guid.NewGuid() };
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([existing]);
        _mockRepo.Setup(r => r.UpdateAsync(It.IsAny<ShoppingItem>()))
                 .ReturnsAsync((ShoppingItem i) => i);

        var request = new SkillRequest
        {
            Request = new IntentRequest
            {
                Intent = new Intent
                {
                    Name = "EditItemIntent",
                    Slots = new Dictionary<string, Slot>
                    {
                        ["item"] = new() { Name = "item", Value = "milk" },
                        ["quantity"] = new() { Name = "quantity", Value = "2" },
                        ["unit"] = new() { Name = "unit", Value = "litres" }
                    }
                },
                Timestamp = DateTime.UtcNow
            }
        };

        var result = await _controller.Post(request);

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.UpdateAsync(It.Is<ShoppingItem>(i =>
            i.Id == itemId && i.Quantity == 2m && i.Unit == "litres")), Times.Once);
        _mockClientProxy.Verify(p =>
            p.SendCoreAsync("ItemUpdated", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task Post_EditItemIntent_NonExistentItem_ReturnsNotFoundSpeech()
    {
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([]);

        var request = new SkillRequest
        {
            Request = new IntentRequest
            {
                Intent = new Intent
                {
                    Name = "EditItemIntent",
                    Slots = new Dictionary<string, Slot>
                    {
                        ["item"] = new() { Name = "item", Value = "eggs" }
                    }
                },
                Timestamp = DateTime.UtcNow
            }
        };

        var result = await _controller.Post(request);

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.UpdateAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }
}
