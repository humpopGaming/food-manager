using FoodManager.Api.Controllers;
using FoodManager.Api.Hubs;
using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Exercises HouseholdItemsController against a *real* HouseholdShoppingDataFactory
/// (temp-dir backed) rather than a mocked IShoppingListRepository, because User Story 5's
/// guarantees (strictly-increasing server timestamps, upsert-on-PUT-after-delete, unconditional
/// delete idempotency) depend on genuine state carried across sequential calls — a stateless
/// mock can't meaningfully assert "the later request's values win."</summary>
public class HouseholdItemsControllerConflictTests : IDisposable
{
    private readonly string _tempDir;
    private readonly HouseholdShoppingDataFactory _dataFactory;
    private readonly HouseholdItemsController _controller;
    private readonly Guid _householdId = Guid.NewGuid();
    private const string DeviceId = "device-1";

    public HouseholdItemsControllerConflictTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}");
        _dataFactory = new HouseholdShoppingDataFactory(_tempDir);

        var mockHouseholds = new Mock<IHouseholdRepository>();
        mockHouseholds.Setup(h => h.GetByIdAsync(_householdId))
            .ReturnsAsync(new Household { Id = _householdId, CreatedAt = DateTimeOffset.UtcNow });
        var mockMemberships = new Mock<IMembershipRepository>();
        mockMemberships.Setup(m => m.ExistsAsync(_householdId, DeviceId)).ReturnsAsync(true);

        var mockHub = new Mock<IHubContext<ShoppingHub>>();
        var mockClients = new Mock<IHubClients>();
        var mockProxy = new Mock<IClientProxy>();
        mockHub.Setup(h => h.Clients).Returns(mockClients.Object);
        mockClients.Setup(c => c.Group(It.IsAny<string>())).Returns(mockProxy.Object);
        mockProxy
            .Setup(p => p.SendCoreAsync(It.IsAny<string>(), It.IsAny<object?[]>(), It.IsAny<CancellationToken>()))
            .Returns(Task.CompletedTask);

        _controller = new HouseholdItemsController(mockHouseholds.Object, mockMemberships.Object, _dataFactory, mockHub.Object);
    }

    public void Dispose()
    {
        if (Directory.Exists(_tempDir))
            Directory.Delete(_tempDir, recursive: true);
    }

    private static AddItemRequest AddRequest(Guid id) => new()
    {
        DeviceId = DeviceId,
        Id = id,
        Name = "Milk",
        CategoryId = Guid.NewGuid(),
        Source = "Manual"
    };

    private static UpdateItemRequest UpdateRequest(string name) => new()
    {
        DeviceId = DeviceId,
        Name = name,
        CategoryId = Guid.NewGuid(),
        IsPurchased = false,
        IsStruck = false
    };

    [Fact]
    public async Task UpdateItem_TwoSequentialPuts_StrictlyIncreasingUpdatedAt_LaterValuesWin()
    {
        var itemId = Guid.NewGuid();
        await _controller.AddItem(_householdId, AddRequest(itemId));

        var firstResult = await _controller.UpdateItem(_householdId, itemId, UpdateRequest("First Edit"));
        var firstDto = Assert.IsType<ShoppingItemDto>(((OkObjectResult)firstResult).Value);

        var secondResult = await _controller.UpdateItem(_householdId, itemId, UpdateRequest("Second Edit"));
        var secondDto = Assert.IsType<ShoppingItemDto>(((OkObjectResult)secondResult).Value);

        Assert.True(secondDto.UpdatedAt > firstDto.UpdatedAt);
        Assert.Equal("First Edit", firstDto.Name);
        Assert.Equal("Second Edit", secondDto.Name);

        var repo = _dataFactory.CreateShoppingListRepository(_householdId);
        var all = await repo.GetAllAsync();
        Assert.Equal("Second Edit", all.Single(i => i.Id == itemId).Name);
    }

    [Fact]
    public async Task UpdateItem_ItemAlreadyDeleted_UpsertsAndReturns200WithFreshUpdatedAt()
    {
        var itemId = Guid.NewGuid();
        await _controller.AddItem(_householdId, AddRequest(itemId));
        await _controller.DeleteItem(_householdId, itemId, new DeleteItemRequest { DeviceId = DeviceId });

        var result = await _controller.UpdateItem(_householdId, itemId, UpdateRequest("Recreated"));

        var ok = Assert.IsType<OkObjectResult>(result);
        var dto = Assert.IsType<ShoppingItemDto>(ok.Value);
        Assert.Equal("Recreated", dto.Name);
        Assert.True((DateTimeOffset.UtcNow - dto.UpdatedAt).Duration() < TimeSpan.FromSeconds(5));

        var repo = _dataFactory.CreateShoppingListRepository(_householdId);
        var all = await repo.GetAllAsync();
        Assert.Contains(all, i => i.Id == itemId && i.Name == "Recreated");
    }

    [Fact]
    public async Task DeleteItem_NeverExistedItemId_ReturnsNoContentIdenticallyToAnExistingOne()
    {
        var existedId = Guid.NewGuid();
        await _controller.AddItem(_householdId, AddRequest(existedId));

        var resultForExisting = await _controller.DeleteItem(_householdId, existedId, new DeleteItemRequest { DeviceId = DeviceId });
        var resultForNeverExisted = await _controller.DeleteItem(_householdId, Guid.NewGuid(), new DeleteItemRequest { DeviceId = DeviceId });

        Assert.IsType<NoContentResult>(resultForExisting);
        Assert.IsType<NoContentResult>(resultForNeverExisted);
    }

    [Fact]
    public async Task EditProcessedAfterDelete_ItemEndsUpPresentWithEditFields()
    {
        var itemId = Guid.NewGuid();
        await _controller.AddItem(_householdId, AddRequest(itemId));

        await _controller.DeleteItem(_householdId, itemId, new DeleteItemRequest { DeviceId = DeviceId });
        await _controller.UpdateItem(_householdId, itemId, UpdateRequest("Edited After Delete"));

        var repo = _dataFactory.CreateShoppingListRepository(_householdId);
        var all = await repo.GetAllAsync();
        Assert.Contains(all, i => i.Id == itemId && i.Name == "Edited After Delete");
    }

    [Fact]
    public async Task DeleteProcessedAfterEdit_ItemEndsUpDeleted()
    {
        var itemId = Guid.NewGuid();
        await _controller.AddItem(_householdId, AddRequest(itemId));

        await _controller.UpdateItem(_householdId, itemId, UpdateRequest("Edited Before Delete"));
        await _controller.DeleteItem(_householdId, itemId, new DeleteItemRequest { DeviceId = DeviceId });

        var repo = _dataFactory.CreateShoppingListRepository(_householdId);
        var all = await repo.GetAllAsync();
        Assert.DoesNotContain(all, i => i.Id == itemId);
    }
}
