using FoodManager.Api.Controllers;
using FoodManager.Api.Hubs;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

public class HouseholdItemsControllerTests
{
    private readonly Mock<IMembershipRepository> _mockMemberships;
    private readonly Mock<IHouseholdRepository> _mockHouseholds;
    private readonly Mock<IHouseholdShoppingDataFactory> _mockDataFactory;
    private readonly Mock<IShoppingListRepository> _mockShoppingListRepo;
    private readonly Mock<ICategoryRepository> _mockCategoryRepo;
    private readonly Mock<IHubContext<ShoppingHub>> _mockHub;
    private readonly Mock<IClientProxy> _mockGroupProxy;
    private readonly HouseholdItemsController _controller;
    private readonly Guid _householdId = Guid.NewGuid();
    private const string DeviceId = "device-1";

    public HouseholdItemsControllerTests()
    {
        _mockMemberships = new Mock<IMembershipRepository>();
        _mockHouseholds = new Mock<IHouseholdRepository>();
        _mockDataFactory = new Mock<IHouseholdShoppingDataFactory>();
        _mockShoppingListRepo = new Mock<IShoppingListRepository>();
        _mockCategoryRepo = new Mock<ICategoryRepository>();
        _mockHub = new Mock<IHubContext<ShoppingHub>>();

        var mockClients = new Mock<IHubClients>();
        _mockGroupProxy = new Mock<IClientProxy>();
        _mockHub.Setup(h => h.Clients).Returns(mockClients.Object);
        mockClients.Setup(c => c.Group(It.IsAny<string>())).Returns(_mockGroupProxy.Object);
        _mockGroupProxy
            .Setup(p => p.SendCoreAsync(It.IsAny<string>(), It.IsAny<object?[]>(), It.IsAny<CancellationToken>()))
            .Returns(Task.CompletedTask);

        _mockDataFactory.Setup(d => d.CreateShoppingListRepository(_householdId)).Returns(_mockShoppingListRepo.Object);
        _mockDataFactory.Setup(d => d.CreateCategoryRepository(_householdId)).Returns(_mockCategoryRepo.Object);
        _mockHouseholds.Setup(h => h.GetByIdAsync(_householdId)).ReturnsAsync(new Household { Id = _householdId, CreatedAt = DateTimeOffset.UtcNow });
        _mockMemberships.Setup(m => m.ExistsAsync(_householdId, DeviceId)).ReturnsAsync(true);

        _controller = new HouseholdItemsController(_mockHouseholds.Object, _mockMemberships.Object, _mockDataFactory.Object, _mockHub.Object);
    }

    private static AddItemRequest AddRequest(Guid id) => new()
    {
        DeviceId = DeviceId,
        Id = id,
        Name = "Milk",
        CategoryId = Guid.NewGuid(),
        Source = "Manual"
    };

    private static UpdateItemRequest UpdateRequest() => new()
    {
        DeviceId = DeviceId,
        Name = "Milk",
        CategoryId = Guid.NewGuid(),
        IsPurchased = false,
        IsStruck = false
    };

    // ── GET /households/{householdId}/items ──────────────────────────────────

    [Fact]
    public async Task GetItems_Member_ReturnsCurrentItemsWithCategoryNames()
    {
        var categoryId = Guid.NewGuid();
        var item = new ShoppingItem
        {
            Id = Guid.NewGuid(),
            Name = "Bread",
            CategoryId = categoryId,
            Source = ItemSource.Voice,
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };
        _mockShoppingListRepo.Setup(r => r.GetAllAsync()).ReturnsAsync(new List<ShoppingItem> { item });
        _mockCategoryRepo.Setup(r => r.GetAllAsync())
            .ReturnsAsync(new List<Category> { new() { Id = categoryId, Name = "Bakery" } });

        var result = await _controller.GetItems(_householdId, DeviceId);

        var ok = Assert.IsType<OkObjectResult>(result);
        var dtos = Assert.IsAssignableFrom<List<FoodManager.Shared.Dtos.ShoppingItemDto>>(ok.Value);
        var dto = Assert.Single(dtos);
        Assert.Equal(item.Id, dto.Id);
        Assert.Equal("Bakery", dto.CategoryName);
    }

    [Fact]
    public async Task GetItems_NonMember_ReturnsForbidden()
    {
        _mockMemberships.Setup(m => m.ExistsAsync(_householdId, "stranger")).ReturnsAsync(false);

        var result = await _controller.GetItems(_householdId, "stranger");

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(403, problem.StatusCode);
    }

    [Fact]
    public async Task GetItems_UnknownHousehold_ReturnsNotFound()
    {
        var unknownHouseholdId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(unknownHouseholdId)).ReturnsAsync((Household?)null);

        var result = await _controller.GetItems(unknownHouseholdId, DeviceId);

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(404, problem.StatusCode);
    }

    // ── POST /households/{householdId}/items ────────────────────────────────

    [Fact]
    public async Task AddItem_Member_PersistsUnderClientSuppliedIdAndBroadcasts()
    {
        var itemId = Guid.NewGuid();
        _mockShoppingListRepo.Setup(r => r.AddWithIdAsync(It.IsAny<ShoppingItem>()))
            .ReturnsAsync((ShoppingItem i) => i);
        _mockCategoryRepo.Setup(r => r.GetByIdAsync(It.IsAny<Guid>())).ReturnsAsync((Category?)null);

        var result = await _controller.AddItem(_householdId, AddRequest(itemId));

        var created = Assert.IsType<CreatedResult>(result);
        _mockShoppingListRepo.Verify(r => r.AddWithIdAsync(It.Is<ShoppingItem>(i => i.Id == itemId)), Times.Once);
        _mockGroupProxy.Verify(p => p.SendCoreAsync("ItemAdded", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task AddItem_NonMember_ReturnsForbidden()
    {
        _mockMemberships.Setup(m => m.ExistsAsync(_householdId, "stranger")).ReturnsAsync(false);
        var request = AddRequest(Guid.NewGuid());
        request.DeviceId = "stranger";

        var result = await _controller.AddItem(_householdId, request);

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(403, problem.StatusCode);
        _mockShoppingListRepo.Verify(r => r.AddWithIdAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }

    [Fact]
    public async Task AddItem_UnknownHousehold_ReturnsNotFound()
    {
        var unknownHouseholdId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(unknownHouseholdId)).ReturnsAsync((Household?)null);

        var result = await _controller.AddItem(unknownHouseholdId, AddRequest(Guid.NewGuid()));

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(404, problem.StatusCode);
    }

    // ── PUT /households/{householdId}/items/{itemId} ────────────────────────

    [Fact]
    public async Task UpdateItem_Member_UpdatesAndBroadcasts()
    {
        var itemId = Guid.NewGuid();
        var existing = new ShoppingItem { Id = itemId, Name = "Milk", CategoryId = Guid.NewGuid() };
        _mockShoppingListRepo.Setup(r => r.UpdateAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);
        _mockCategoryRepo.Setup(r => r.GetByIdAsync(It.IsAny<Guid>())).ReturnsAsync((Category?)null);

        var result = await _controller.UpdateItem(_householdId, itemId, UpdateRequest());

        Assert.IsType<OkObjectResult>(result);
        _mockShoppingListRepo.Verify(r => r.UpdateAsync(It.Is<ShoppingItem>(i => i.Id == itemId)), Times.Once);
        _mockGroupProxy.Verify(p => p.SendCoreAsync("ItemUpdated", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task UpdateItem_NonMember_ReturnsForbidden()
    {
        _mockMemberships.Setup(m => m.ExistsAsync(_householdId, "stranger")).ReturnsAsync(false);
        var request = UpdateRequest();
        request.DeviceId = "stranger";

        var result = await _controller.UpdateItem(_householdId, Guid.NewGuid(), request);

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(403, problem.StatusCode);
    }

    [Fact]
    public async Task UpdateItem_UnknownHousehold_ReturnsNotFound()
    {
        var unknownHouseholdId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(unknownHouseholdId)).ReturnsAsync((Household?)null);

        var result = await _controller.UpdateItem(unknownHouseholdId, Guid.NewGuid(), UpdateRequest());

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(404, problem.StatusCode);
    }

    // ── DELETE /households/{householdId}/items/{itemId} ─────────────────────

    [Fact]
    public async Task DeleteItem_Member_DeletesAndBroadcasts()
    {
        var itemId = Guid.NewGuid();
        _mockShoppingListRepo.Setup(r => r.DeleteAsync(itemId)).Returns(Task.CompletedTask);

        var result = await _controller.DeleteItem(_householdId, itemId, new DeleteItemRequest { DeviceId = DeviceId });

        Assert.IsType<NoContentResult>(result);
        _mockGroupProxy.Verify(p => p.SendCoreAsync("ItemDeleted", It.IsAny<object?[]>(), It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task DeleteItem_NonMember_ReturnsForbidden()
    {
        _mockMemberships.Setup(m => m.ExistsAsync(_householdId, "stranger")).ReturnsAsync(false);

        var result = await _controller.DeleteItem(_householdId, Guid.NewGuid(), new DeleteItemRequest { DeviceId = "stranger" });

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(403, problem.StatusCode);
    }

    [Fact]
    public async Task DeleteItem_UnknownHousehold_ReturnsNotFound()
    {
        var unknownHouseholdId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(unknownHouseholdId)).ReturnsAsync((Household?)null);

        var result = await _controller.DeleteItem(unknownHouseholdId, Guid.NewGuid(), new DeleteItemRequest { DeviceId = DeviceId });

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(404, problem.StatusCode);
    }

    [Fact]
    public async Task DeleteItem_RepeatedDeleteOfAlreadyDeletedItem_StillReturnsNoContent()
    {
        var itemId = Guid.NewGuid();
        _mockShoppingListRepo.SetupSequence(r => r.DeleteAsync(itemId))
            .Returns(Task.CompletedTask)
            .ThrowsAsync(new KeyNotFoundException($"Item {itemId} not found."));

        var first = await _controller.DeleteItem(_householdId, itemId, new DeleteItemRequest { DeviceId = DeviceId });
        var second = await _controller.DeleteItem(_householdId, itemId, new DeleteItemRequest { DeviceId = DeviceId });

        Assert.IsType<NoContentResult>(first);
        Assert.IsType<NoContentResult>(second);
    }
}
