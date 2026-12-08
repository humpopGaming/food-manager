using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;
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

        _mockDataFactory.Setup(d => d.CreateShoppingListRepository(_householdId)).Returns(_mockShoppingListRepo.Object);
        _mockDataFactory.Setup(d => d.CreateCategoryRepository(_householdId)).Returns(_mockCategoryRepo.Object);
        _mockHouseholds.Setup(h => h.GetByIdAsync(_householdId)).ReturnsAsync(new Household { Id = _householdId, CreatedAt = DateTimeOffset.UtcNow });
        _mockMemberships.Setup(m => m.ExistsAsync(_householdId, DeviceId)).ReturnsAsync(true);

        _controller = new HouseholdItemsController(_mockHouseholds.Object, _mockMemberships.Object, _mockDataFactory.Object);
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

    // ── POST /households/{householdId}/items/{itemId}/category (#123) ─────────

    private static readonly Guid UncategorizedId = Guid.Parse("00000000-0009-0009-0009-000000000000");

    private static ShoppingItem VoiceEggs() => new()
    {
        Id = Guid.NewGuid(), Name = "Eggs", Quantity = 6m, Note = "free range", IsStruck = true,
        CategoryId = UncategorizedId, Source = ItemSource.Voice
    };

    private async Task<ShoppingItem?> CategoriseAsync(ShoppingItem stored, string name = "eggs", Guid? itemId = null)
    {
        ShoppingItem? saved = null;
        _mockShoppingListRepo.Setup(r => r.GetAllAsync()).ReturnsAsync(new List<ShoppingItem> { stored });
        _mockShoppingListRepo.Setup(r => r.UpdateAsync(It.IsAny<ShoppingItem>()))
            .Callback((ShoppingItem i) => saved = i)
            .ReturnsAsync((ShoppingItem i) => i);

        var result = await _controller.CategoriseItem(_householdId, itemId ?? stored.Id,
            new CategoriseItemRequest { DeviceId = DeviceId, Name = name, CategoryId = Dairy });

        Assert.IsType<NoContentResult>(result);
        return saved;
    }

    private static readonly Guid Dairy = Guid.Parse("00000000-0001-0001-0001-000000000000");

    [Fact]
    public async Task CategoriseItem_UncategorisedVoiceItem_ChangesOnlyTheCategory()
    {
        var stored = VoiceEggs();

        var saved = await CategoriseAsync(stored);

        Assert.Equal(stored with { CategoryId = Dairy }, saved);
    }

    [Fact]
    public async Task CategoriseItem_AlreadyCategorised_TypedRenamedOrGone_ChangesNothing()
    {
        Assert.Null(await CategoriseAsync(VoiceEggs() with { CategoryId = Guid.NewGuid() }));
        Assert.Null(await CategoriseAsync(VoiceEggs() with { Source = ItemSource.Manual }));
        Assert.Null(await CategoriseAsync(VoiceEggs() with { Name = "Oat milk" }));
        Assert.Null(await CategoriseAsync(VoiceEggs(), itemId: Guid.NewGuid()));
        _mockShoppingListRepo.Verify(r => r.AddWithIdAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }

    [Fact]
    public async Task CategoriseItem_DeletedWhileCategorising_IsNotAnError()
    {
        var stored = VoiceEggs();
        _mockShoppingListRepo.Setup(r => r.GetAllAsync()).ReturnsAsync(new List<ShoppingItem> { stored });
        _mockShoppingListRepo.Setup(r => r.UpdateAsync(It.IsAny<ShoppingItem>())).ThrowsAsync(new KeyNotFoundException());

        var result = await _controller.CategoriseItem(_householdId, stored.Id,
            new CategoriseItemRequest { DeviceId = DeviceId, Name = "eggs", CategoryId = Dairy });

        Assert.IsType<NoContentResult>(result);
    }

    [Fact]
    public async Task CategoriseItem_NonMember_ReturnsForbidden()
    {
        _mockMemberships.Setup(m => m.ExistsAsync(_householdId, "stranger")).ReturnsAsync(false);

        var result = await _controller.CategoriseItem(_householdId, Guid.NewGuid(),
            new CategoriseItemRequest { DeviceId = "stranger", Name = "eggs", CategoryId = Dairy });

        Assert.Equal(403, Assert.IsAssignableFrom<ObjectResult>(result).StatusCode);
    }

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
    public async Task AddItem_Member_PersistsUnderClientSuppliedId()
    {
        var itemId = Guid.NewGuid();
        _mockShoppingListRepo.Setup(r => r.AddWithIdAsync(It.IsAny<ShoppingItem>()))
            .ReturnsAsync((ShoppingItem i) => i);
        _mockCategoryRepo.Setup(r => r.GetByIdAsync(It.IsAny<Guid>())).ReturnsAsync((Category?)null);

        var result = await _controller.AddItem(_householdId, AddRequest(itemId));

        var created = Assert.IsType<CreatedResult>(result);
        _mockShoppingListRepo.Verify(r => r.AddWithIdAsync(It.Is<ShoppingItem>(i => i.Id == itemId)), Times.Once);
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
    public async Task UpdateItem_Member_Updates()
    {
        var itemId = Guid.NewGuid();
        var existing = new ShoppingItem { Id = itemId, Name = "Milk", CategoryId = Guid.NewGuid() };
        _mockShoppingListRepo.Setup(r => r.UpdateAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);
        _mockCategoryRepo.Setup(r => r.GetByIdAsync(It.IsAny<Guid>())).ReturnsAsync((Category?)null);

        var result = await _controller.UpdateItem(_householdId, itemId, UpdateRequest());

        Assert.IsType<OkObjectResult>(result);
        _mockShoppingListRepo.Verify(r => r.UpdateAsync(It.Is<ShoppingItem>(i => i.Id == itemId)), Times.Once);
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
    public async Task DeleteItem_Member_Deletes()
    {
        var itemId = Guid.NewGuid();
        _mockShoppingListRepo.Setup(r => r.DeleteAsync(itemId)).Returns(Task.CompletedTask);

        var result = await _controller.DeleteItem(_householdId, itemId, new DeleteItemRequest { DeviceId = DeviceId });

        Assert.IsType<NoContentResult>(result);
        _mockShoppingListRepo.Verify(r => r.DeleteAsync(itemId), Times.Once);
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
