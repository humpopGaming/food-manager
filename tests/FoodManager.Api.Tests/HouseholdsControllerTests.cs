using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

public class HouseholdsControllerTests
{
    private readonly Mock<IHouseholdRepository> _mockHouseholds;
    private readonly Mock<IMembershipRepository> _mockMemberships;
    private readonly Mock<IInviteRepository> _mockInvites;
    private readonly Mock<IHouseholdShoppingDataFactory> _mockDataFactory;
    private readonly HouseholdsController _controller;

    public HouseholdsControllerTests()
    {
        _mockHouseholds = new Mock<IHouseholdRepository>();
        _mockMemberships = new Mock<IMembershipRepository>();
        _mockInvites = new Mock<IInviteRepository>();
        _mockDataFactory = new Mock<IHouseholdShoppingDataFactory>();

        _controller = new HouseholdsController(
            _mockHouseholds.Object,
            _mockMemberships.Object,
            _mockInvites.Object,
            _mockDataFactory.Object);
    }

    // ── GenerateInvite ────────────────────────────────────────────────────────

    [Fact]
    public async Task GenerateInvite_NoHouseholdId_CreatesHouseholdAndMembershipAndSeeds()
    {
        var deviceId = Guid.NewGuid().ToString();
        var household = new Household { Id = Guid.NewGuid(), CreatedAt = DateTimeOffset.UtcNow };
        var invite = new Invite
        {
            Id = Guid.NewGuid(),
            HouseholdId = household.Id,
            Code = "04821",
            CreatedAt = DateTimeOffset.UtcNow,
            ExpiresAt = DateTimeOffset.UtcNow.AddHours(1)
        };
        _mockHouseholds.Setup(h => h.CreateAsync()).ReturnsAsync(household);
        _mockInvites.Setup(i => i.GenerateAsync(household.Id, null)).ReturnsAsync(invite);

        var items = new List<ShoppingItemDto>
        {
            new(Guid.NewGuid(), "Milk", 2m, "L", Guid.NewGuid(), "Dairy", "Manual", false, DateTimeOffset.UtcNow, DateTimeOffset.UtcNow)
        };
        var categories = new List<CategoryDto> { new(Guid.NewGuid(), "Dairy", 0, true) };

        var request = new GenerateInviteRequest
        {
            DeviceId = deviceId,
            HouseholdId = null,
            Items = items,
            Categories = categories
        };

        var result = await _controller.GenerateInvite(request);

        var created = Assert.IsType<CreatedResult>(result);
        var body = Assert.IsType<GenerateInviteResponse>(created.Value);
        Assert.Equal(household.Id, body.HouseholdId);
        Assert.Equal("04821", body.InviteCode);
        Assert.Matches("^[0-9]{5}$", body.InviteCode);

        _mockHouseholds.Verify(h => h.CreateAsync(), Times.Once);
        _mockMemberships.Verify(m => m.CreateAsync(household.Id, deviceId), Times.Once);
        _mockDataFactory.Verify(d => d.SeedAsync(household.Id, items, categories), Times.Once);
    }

    [Fact]
    public async Task GenerateInvite_HouseholdIdProvidedAndDeviceIsMember_ReusesHouseholdNoDuplicateCreated()
    {
        var deviceId = Guid.NewGuid().ToString();
        var householdId = Guid.NewGuid();
        var invite = new Invite
        {
            Id = Guid.NewGuid(),
            HouseholdId = householdId,
            Code = "12345",
            CreatedAt = DateTimeOffset.UtcNow,
            ExpiresAt = DateTimeOffset.UtcNow.AddHours(1)
        };
        _mockMemberships.Setup(m => m.ExistsAsync(householdId, deviceId)).ReturnsAsync(true);
        _mockInvites.Setup(i => i.GenerateAsync(householdId, null)).ReturnsAsync(invite);

        var request = new GenerateInviteRequest { DeviceId = deviceId, HouseholdId = householdId };

        var result = await _controller.GenerateInvite(request);

        var created = Assert.IsType<CreatedResult>(result);
        var body = Assert.IsType<GenerateInviteResponse>(created.Value);
        Assert.Equal(householdId, body.HouseholdId);
        Assert.Equal("12345", body.InviteCode);

        _mockHouseholds.Verify(h => h.CreateAsync(), Times.Never);
        _mockMemberships.Verify(m => m.CreateAsync(It.IsAny<Guid>(), It.IsAny<string>()), Times.Never);
        _mockDataFactory.Verify(
            d => d.SeedAsync(It.IsAny<Guid>(), It.IsAny<IReadOnlyList<ShoppingItemDto>>(), It.IsAny<IReadOnlyList<CategoryDto>>()),
            Times.Never);
    }

    [Fact]
    public async Task GenerateInvite_HouseholdIdProvidedButDeviceNotMember_ReturnsBadRequest()
    {
        var deviceId = Guid.NewGuid().ToString();
        var householdId = Guid.NewGuid();
        _mockMemberships.Setup(m => m.ExistsAsync(householdId, deviceId)).ReturnsAsync(false);

        var request = new GenerateInviteRequest { DeviceId = deviceId, HouseholdId = householdId };

        var result = await _controller.GenerateInvite(request);

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(400, problem.StatusCode);
        _mockInvites.Verify(i => i.GenerateAsync(It.IsAny<Guid>(), null), Times.Never);
    }

    [Fact]
    public async Task GenerateInvite_MissingDeviceId_ReturnsBadRequest()
    {
        var request = new GenerateInviteRequest { DeviceId = null };

        var result = await _controller.GenerateInvite(request);

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(400, problem.StatusCode);
    }

    // ── RedeemInvite ──────────────────────────────────────────────────────────

    [Fact]
    public async Task RedeemInvite_ValidCode_CreatesMembershipAndReturnsSnapshot()
    {
        var householdId = Guid.NewGuid();
        var deviceId = Guid.NewGuid().ToString();
        var invite = new Invite
        {
            Id = Guid.NewGuid(),
            HouseholdId = householdId,
            Code = "12345",
            CreatedAt = DateTimeOffset.UtcNow,
            ExpiresAt = DateTimeOffset.UtcNow.AddHours(1),
            RedeemedAt = DateTimeOffset.UtcNow,
            RedeemedByDeviceId = deviceId
        };
        _mockInvites.Setup(i => i.RedeemAsync("12345", deviceId))
            .ReturnsAsync(new InviteRedemptionResult(InviteRedemptionOutcome.Success, invite));

        var mockShoppingListRepo = new Mock<IShoppingListRepository>();
        var categoryId = Guid.NewGuid();
        var item = new ShoppingItem { Id = Guid.NewGuid(), Name = "Milk", CategoryId = categoryId };
        mockShoppingListRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([item]);
        var mockCategoryRepo = new Mock<ICategoryRepository>();
        var category = new Category { Id = categoryId, Name = "Dairy" };
        mockCategoryRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([category]);
        _mockDataFactory.Setup(d => d.CreateShoppingListRepository(householdId)).Returns(mockShoppingListRepo.Object);
        _mockDataFactory.Setup(d => d.CreateCategoryRepository(householdId)).Returns(mockCategoryRepo.Object);

        var result = await _controller.RedeemInvite("12345", new RedeemInviteRequest { DeviceId = deviceId });

        var ok = Assert.IsType<OkObjectResult>(result);
        var body = Assert.IsType<RedeemInviteResponse>(ok.Value);
        Assert.Equal(householdId, body.HouseholdId);
        Assert.Single(body.Items);
        Assert.Equal("Milk", body.Items[0].Name);
        Assert.Single(body.Categories);

        _mockMemberships.Verify(m => m.CreateAsync(householdId, deviceId), Times.Once);
    }

    [Fact]
    public async Task RedeemInvite_AlreadyRedeemedCode_ReturnsConflictWithReason()
    {
        _mockInvites.Setup(i => i.RedeemAsync("11111", It.IsAny<string>()))
            .ReturnsAsync(new InviteRedemptionResult(InviteRedemptionOutcome.AlreadyRedeemed, null));

        var result = await _controller.RedeemInvite("11111", new RedeemInviteRequest { DeviceId = "device-x" });

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(409, problem.StatusCode);
        var details = Assert.IsAssignableFrom<Microsoft.AspNetCore.Mvc.ProblemDetails>(problem.Value);
        Assert.Equal("already-redeemed", details.Extensions["reason"]);
    }

    [Fact]
    public async Task RedeemInvite_ExpiredCode_ReturnsConflictWithReason()
    {
        _mockInvites.Setup(i => i.RedeemAsync("22222", It.IsAny<string>()))
            .ReturnsAsync(new InviteRedemptionResult(InviteRedemptionOutcome.Expired, null));

        var result = await _controller.RedeemInvite("22222", new RedeemInviteRequest { DeviceId = "device-x" });

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(409, problem.StatusCode);
        var details = Assert.IsAssignableFrom<Microsoft.AspNetCore.Mvc.ProblemDetails>(problem.Value);
        Assert.Equal("expired", details.Extensions["reason"]);
    }

    [Fact]
    public async Task RedeemInvite_UnknownCode_ReturnsNotFound()
    {
        _mockInvites.Setup(i => i.RedeemAsync("33333", It.IsAny<string>()))
            .ReturnsAsync(new InviteRedemptionResult(InviteRedemptionOutcome.NotFound, null));

        var result = await _controller.RedeemInvite("33333", new RedeemInviteRequest { DeviceId = "device-x" });

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(404, problem.StatusCode);
    }
}
