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
    private readonly Mock<IDeviceAuthenticator> _devices = TestDevices.AllowAll();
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
            _mockDataFactory.Object,
            _devices.Object,
            TestDevices.Limiter());
    }

    // ── GenerateInvite ────────────────────────────────────────────────────────

    [Theory]
    [InlineData("plum", 1)]
    [InlineData(null, 0)] // an older app sends no colours: keep what is stored
    [InlineData("this-is-far-too-long-to-be-a-swatch-id", 0)]
    public async Task GenerateInvite_StoresTheOwnersBadgeColours(string? color, int writes)
    {
        var deviceId = Guid.NewGuid().ToString();
        var householdId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId))
            .ReturnsAsync(new Household { Id = householdId, Name = "Groceries", OwnerDeviceId = deviceId });
        _mockMemberships.Setup(m => m.ExistsAsync(householdId, deviceId)).ReturnsAsync(true);
        _mockInvites.Setup(i => i.GenerateAsync(householdId, "Sam", null))
            .ReturnsAsync(new Invite { HouseholdId = householdId, Code = "12345" });

        await _controller.GenerateInvite(new GenerateInviteRequest
        {
            DeviceId = deviceId, HouseholdId = householdId, InviteeLabel = "Sam",
            BadgeColor = color, BadgeTextColor = "yellow",
        });

        _mockHouseholds.Verify(h => h.UpdateBadgeAsync(householdId, It.IsAny<string>(), "yellow", null), Times.Exactly(writes));
    }

    [Fact]
    public async Task GenerateInvite_NoHouseholdId_CreatesHouseholdAndMembershipAndSeeds()
    {
        var deviceId = Guid.NewGuid().ToString();
        var household = new Household { Id = Guid.NewGuid(), CreatedAt = DateTimeOffset.UtcNow, Name = "My List", OwnerDeviceId = deviceId };
        var invite = new Invite
        {
            Id = Guid.NewGuid(),
            HouseholdId = household.Id,
            Code = "04821",
            CreatedAt = DateTimeOffset.UtcNow,
            ExpiresAt = DateTimeOffset.UtcNow.AddHours(1)
        };
        _mockHouseholds.Setup(h => h.CreateAsync("My List", deviceId)).ReturnsAsync(household);
        _mockInvites.Setup(i => i.GenerateAsync(household.Id, "Alex's phone", null)).ReturnsAsync(invite);

        var items = new List<ShoppingItemDto>
        {
            new(Guid.NewGuid(), "Milk", 2m, "L", Guid.NewGuid(), "Dairy", "Manual", false, DateTimeOffset.UtcNow, DateTimeOffset.UtcNow)
        };
        var categories = new List<CategoryDto> { new(Guid.NewGuid(), "Dairy", 0, true) };

        var request = new GenerateInviteRequest
        {
            DeviceId = deviceId,
            HouseholdId = null,
            Name = "My List",
            InviteeLabel = "Alex's phone",
            Items = items,
            Categories = categories
        };

        var result = await _controller.GenerateInvite(request);

        var created = Assert.IsType<CreatedResult>(result);
        var body = Assert.IsType<GenerateInviteResponse>(created.Value);
        Assert.Equal(household.Id, body.HouseholdId);
        Assert.Equal("04821", body.InviteCode);
        Assert.Matches("^[0-9]{5}$", body.InviteCode);

        _mockHouseholds.Verify(h => h.CreateAsync("My List", deviceId), Times.Once);
        _mockMemberships.Verify(m => m.CreateAsync(household.Id, deviceId, It.IsAny<string>()), Times.Once);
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
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId))
            .ReturnsAsync(new Household { Id = householdId, Name = "Groceries", OwnerDeviceId = deviceId });
        _mockMemberships.Setup(m => m.ExistsAsync(householdId, deviceId)).ReturnsAsync(true);
        _mockInvites.Setup(i => i.GenerateAsync(householdId, "Sam's tablet", null)).ReturnsAsync(invite);

        var request = new GenerateInviteRequest { DeviceId = deviceId, HouseholdId = householdId, InviteeLabel = "Sam's tablet" };

        var result = await _controller.GenerateInvite(request);

        var created = Assert.IsType<CreatedResult>(result);
        var body = Assert.IsType<GenerateInviteResponse>(created.Value);
        Assert.Equal(householdId, body.HouseholdId);
        Assert.Equal("12345", body.InviteCode);

        _mockHouseholds.Verify(h => h.CreateAsync(It.IsAny<string>(), It.IsAny<string>()), Times.Never);
        _mockMemberships.Verify(m => m.CreateAsync(It.IsAny<Guid>(), It.IsAny<string>(), It.IsAny<string>()), Times.Never);
        _mockDataFactory.Verify(
            d => d.SeedAsync(It.IsAny<Guid>(), It.IsAny<IReadOnlyList<ShoppingItemDto>>(), It.IsAny<IReadOnlyList<CategoryDto>>()),
            Times.Never);
    }

    [Fact]
    public async Task GenerateInvite_HouseholdIdProvidedButDeviceNotMember_ReturnsBadRequest()
    {
        var deviceId = Guid.NewGuid().ToString();
        var householdId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId))
            .ReturnsAsync(new Household { Id = householdId, Name = "Groceries", OwnerDeviceId = deviceId });
        _mockMemberships.Setup(m => m.ExistsAsync(householdId, deviceId)).ReturnsAsync(false);

        var request = new GenerateInviteRequest { DeviceId = deviceId, HouseholdId = householdId, InviteeLabel = "label" };

        var result = await _controller.GenerateInvite(request);

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(400, problem.StatusCode);
        _mockInvites.Verify(i => i.GenerateAsync(It.IsAny<Guid>(), It.IsAny<string>(), null), Times.Never);
    }

    [Fact]
    public async Task GenerateInvite_HouseholdIdUnknownToServer_ReturnsNotFoundSoTheAppCanShareAfresh()
    {
        // A list can carry the id of a household the server no longer has
        // (deleted, or created against another environment). The app needs a
        // distinct answer for that so it can share the list as a new household.
        var deviceId = Guid.NewGuid().ToString();
        var householdId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId)).ReturnsAsync((Household?)null);

        var request = new GenerateInviteRequest { DeviceId = deviceId, HouseholdId = householdId, InviteeLabel = "label" };

        var result = await _controller.GenerateInvite(request);

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(404, problem.StatusCode);
        _mockInvites.Verify(i => i.GenerateAsync(It.IsAny<Guid>(), It.IsAny<string>(), null), Times.Never);
        _mockHouseholds.Verify(h => h.CreateAsync(It.IsAny<string>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task GenerateInvite_MissingDeviceId_ReturnsBadRequest()
    {
        var request = new GenerateInviteRequest { DeviceId = null };

        var result = await _controller.GenerateInvite(request);

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(400, problem.StatusCode);
    }

    [Fact]
    public async Task GenerateInvite_MissingInviteeLabel_ReturnsBadRequest()
    {
        var request = new GenerateInviteRequest { DeviceId = "device-1", Name = "My List", InviteeLabel = "   " };

        var result = await _controller.GenerateInvite(request);

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(400, problem.StatusCode);
    }

    [Fact]
    public async Task GenerateInvite_NewHouseholdMissingName_ReturnsBadRequest()
    {
        var request = new GenerateInviteRequest { DeviceId = "device-1", InviteeLabel = "Alex's phone" };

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
            RedeemedByDeviceId = deviceId,
            Label = "Alex's phone"
        };
        _mockInvites.Setup(i => i.RedeemAndCreateMembershipAsync("12345", deviceId))
            .ReturnsAsync(new InviteRedemptionResult(InviteRedemptionOutcome.Success, invite));
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId))
            .ReturnsAsync(new Household { Id = householdId, Name = "Hardware Store", OwnerDeviceId = "owner-device" });
        var ownerMembership = new Membership { Id = Guid.NewGuid(), HouseholdId = householdId, DeviceId = "owner-device" };
        _mockMemberships.Setup(m => m.GetAllForHouseholdAsync(householdId)).ReturnsAsync(
            [ownerMembership, new Membership { Id = Guid.NewGuid(), HouseholdId = householdId, DeviceId = deviceId }]);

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
        Assert.Equal("Hardware Store", body.Name);
        Assert.Equal(ownerMembership.Id.ToString(), body.OwnerMemberId);
        Assert.DoesNotContain("owner-device", System.Text.Json.JsonSerializer.Serialize(body));
        Assert.Single(body.Items);
        Assert.Equal("Milk", body.Items[0].Name);
        Assert.Single(body.Categories);

        // Membership creation is now internal to RedeemAndCreateMembershipAsync's atomic
        // transaction (spec 013 data-model.md), not a separate controller-issued call — nothing
        // to verify on _mockMemberships here.
    }

    [Fact]
    public async Task RedeemInvite_AlreadyRedeemedCode_ReturnsConflictWithReason()
    {
        _mockInvites.Setup(i => i.RedeemAndCreateMembershipAsync("11111", It.IsAny<string>()))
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
        _mockInvites.Setup(i => i.RedeemAndCreateMembershipAsync("22222", It.IsAny<string>()))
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
        _mockInvites.Setup(i => i.RedeemAndCreateMembershipAsync("33333", It.IsAny<string>()))
            .ReturnsAsync(new InviteRedemptionResult(InviteRedemptionOutcome.NotFound, null));

        var result = await _controller.RedeemInvite("33333", new RedeemInviteRequest { DeviceId = "device-x" });

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(404, problem.StatusCode);
    }

    // ── RenameHousehold ──────────────────────────────────────────────────────

    [Fact]
    public async Task RenameHousehold_AnyMember_Succeeds()
    {
        var householdId = Guid.NewGuid();
        var deviceId = "device-1";
        _mockMemberships.Setup(m => m.ExistsAsync(householdId, deviceId)).ReturnsAsync(true);

        var result = await _controller.RenameHousehold(householdId, new RenameHouseholdRequest { DeviceId = deviceId, Name = "  New Name  " });

        var ok = Assert.IsType<OkObjectResult>(result);
        var body = Assert.IsType<RenameHouseholdResponse>(ok.Value);
        Assert.Equal("New Name", body.Name);
        _mockHouseholds.Verify(h => h.UpdateNameAsync(householdId, "New Name"), Times.Once);
    }

    [Fact]
    public async Task RenameHousehold_NonMember_ReturnsForbidden()
    {
        var householdId = Guid.NewGuid();
        _mockMemberships.Setup(m => m.ExistsAsync(householdId, "device-1")).ReturnsAsync(false);

        var result = await _controller.RenameHousehold(householdId, new RenameHouseholdRequest { DeviceId = "device-1", Name = "New Name" });

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(403, problem.StatusCode);
    }

    [Fact]
    public async Task RenameHousehold_MissingNameOrDeviceId_ReturnsBadRequest()
    {
        var householdId = Guid.NewGuid();

        var result = await _controller.RenameHousehold(householdId, new RenameHouseholdRequest { DeviceId = "device-1", Name = "" });

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(400, problem.StatusCode);
    }

    // ── DeleteHousehold ──────────────────────────────────────────────────────

    [Fact]
    public async Task DeleteHousehold_Owner_DeletesEverythingAndReturnsNoContent()
    {
        var householdId = Guid.NewGuid();
        var ownerDeviceId = "owner-device";
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId))
            .ReturnsAsync(new Household { Id = householdId, OwnerDeviceId = ownerDeviceId, Name = "List" });
        _mockMemberships.Setup(m => m.GetAllForHouseholdAsync(householdId))
            .ReturnsAsync([new Membership { DeviceId = ownerDeviceId }, new Membership { DeviceId = "device-2" }]);

        var result = await _controller.DeleteHousehold(householdId, ownerDeviceId);

        Assert.IsType<NoContentResult>(result);
        _mockDataFactory.Verify(d => d.DeleteDataAsync(householdId), Times.Once);
        _mockMemberships.Verify(m => m.DeleteAsync(householdId, ownerDeviceId), Times.Once);
        _mockMemberships.Verify(m => m.DeleteAsync(householdId, "device-2"), Times.Once);
        _mockHouseholds.Verify(h => h.DeleteAsync(householdId), Times.Once);
    }

    [Fact]
    public async Task DeleteHousehold_NonOwner_ReturnsForbidden()
    {
        var householdId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId))
            .ReturnsAsync(new Household { Id = householdId, OwnerDeviceId = "owner-device", Name = "List" });

        var result = await _controller.DeleteHousehold(householdId, "not-the-owner");

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(403, problem.StatusCode);
        _mockDataFactory.Verify(d => d.DeleteDataAsync(It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task DeleteHousehold_AlreadyGone_IsIdempotent()
    {
        var householdId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId)).ReturnsAsync((Household?)null);

        var result = await _controller.DeleteHousehold(householdId, "device-1");

        Assert.IsType<NoContentResult>(result);
    }

    [Fact]
    public async Task DeleteHousehold_MissingDeviceId_ReturnsBadRequest()
    {
        var result = await _controller.DeleteHousehold(Guid.NewGuid(), null);

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(400, problem.StatusCode);
    }

    // ── GetMembers (spec 016, FR-002) ────────────────────────────────────────

    [Fact]
    public async Task GetMembers_Member_ReturnsMembersOrderedByJoinedAt()
    {
        var householdId = Guid.NewGuid();
        var ownerDeviceId = "owner-device";
        var callerDeviceId = "device-2";
        var ownerMemberId = Guid.NewGuid();
        var callerMemberId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId))
            .ReturnsAsync(new Household { Id = householdId, OwnerDeviceId = ownerDeviceId, Name = "List" });
        _mockMemberships.Setup(m => m.ExistsAsync(householdId, callerDeviceId)).ReturnsAsync(true);
        var joinedFirst = DateTimeOffset.UtcNow.AddDays(-2);
        var joinedSecond = DateTimeOffset.UtcNow.AddDays(-1);
        _mockMemberships.Setup(m => m.GetAllForHouseholdAsync(householdId)).ReturnsAsync(
        [
            new Membership { Id = callerMemberId, DeviceId = callerDeviceId, Label = "Sam's phone", JoinedAt = joinedSecond },
            new Membership { Id = ownerMemberId, DeviceId = ownerDeviceId, Label = "Mum", JoinedAt = joinedFirst },
            new Membership { Id = Guid.NewGuid(), DeviceId = "google:1234567890", Label = "Alexa", JoinedAt = joinedSecond.AddHours(1) },
        ]);

        var result = await _controller.GetMembers(householdId, callerDeviceId);

        var ok = Assert.IsType<OkObjectResult>(result);
        var body = Assert.IsAssignableFrom<IReadOnlyList<MemberDto>>(ok.Value);
        Assert.Equal(3, body.Count);
        Assert.Equal(ownerMemberId.ToString(), body[0].MemberId);
        Assert.True(body[0].IsOwner);
        Assert.False(body[0].IsYou);
        Assert.Equal(callerMemberId.ToString(), body[1].MemberId);
        Assert.False(body[1].IsOwner);
        Assert.True(body[1].IsYou);
        // No member's device id (or an Alexa account's Google subject) is ever handed out.
        var json = System.Text.Json.JsonSerializer.Serialize(body);
        Assert.DoesNotContain(ownerDeviceId, json);
        Assert.DoesNotContain(callerDeviceId, json);
        Assert.DoesNotContain("1234567890", json);
    }

    [Fact]
    public async Task GetMembers_NonMember_ReturnsForbidden()
    {
        var householdId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId))
            .ReturnsAsync(new Household { Id = householdId, OwnerDeviceId = "owner-device", Name = "List" });
        _mockMemberships.Setup(m => m.ExistsAsync(householdId, "not-a-member")).ReturnsAsync(false);

        var result = await _controller.GetMembers(householdId, "not-a-member");

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(403, problem.StatusCode);
    }

    [Fact]
    public async Task GetMembers_UnknownHousehold_ReturnsNotFound()
    {
        var householdId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId)).ReturnsAsync((Household?)null);

        var result = await _controller.GetMembers(householdId, "device-1");

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(404, problem.StatusCode);
    }

    // ── RemoveMember (spec 016, FR-004/FR-005) — by member id, never device id ──

    private (Guid HouseholdId, Membership Owner, Membership Other) HouseholdWithTwoMembers()
    {
        var householdId = Guid.NewGuid();
        var owner = new Membership { Id = Guid.NewGuid(), HouseholdId = householdId, DeviceId = "owner-device" };
        var other = new Membership { Id = Guid.NewGuid(), HouseholdId = householdId, DeviceId = "device-2" };
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId))
            .ReturnsAsync(new Household { Id = householdId, OwnerDeviceId = owner.DeviceId, Name = "List" });
        _mockMemberships.Setup(m => m.GetAllForHouseholdAsync(householdId)).ReturnsAsync([owner, other]);
        return (householdId, owner, other);
    }

    [Fact]
    public async Task RemoveMember_OwnerRemovesAnotherByMemberId_ReturnsNoContent()
    {
        var (householdId, owner, other) = HouseholdWithTwoMembers();

        var result = await _controller.RemoveMember(householdId, other.Id.ToString(), owner.DeviceId);

        Assert.IsType<NoContentResult>(result);
        _mockMemberships.Verify(m => m.DeleteAsync(householdId, "device-2"), Times.Once);
    }

    [Fact]
    public async Task RemoveMember_SelfLeaveAsMe_ReturnsNoContent()
    {
        var (householdId, _, other) = HouseholdWithTwoMembers();

        var result = await _controller.RemoveMember(householdId, "me", other.DeviceId);

        Assert.IsType<NoContentResult>(result);
        _mockMemberships.Verify(m => m.DeleteAsync(householdId, "device-2"), Times.Once);
    }

    [Fact]
    public async Task RemoveMember_NonOwnerRemovesSomeoneElse_ReturnsForbidden()
    {
        var (householdId, owner, other) = HouseholdWithTwoMembers();

        var result = await _controller.RemoveMember(householdId, owner.Id.ToString(), other.DeviceId);

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(403, problem.StatusCode);
        _mockMemberships.Verify(m => m.DeleteAsync(It.IsAny<Guid>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task RemoveMember_ByDeviceId_RemovesNobody()
    {
        var (householdId, owner, other) = HouseholdWithTwoMembers();

        var result = await _controller.RemoveMember(householdId, other.DeviceId, owner.DeviceId);

        Assert.IsType<NoContentResult>(result);
        _mockMemberships.Verify(m => m.DeleteAsync(It.IsAny<Guid>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task RemoveMember_OwnerLeavesWhileOthersExist_ReturnsConflict()
    {
        var (householdId, owner, _) = HouseholdWithTwoMembers();

        var result = await _controller.RemoveMember(householdId, "me", owner.DeviceId);

        var problem = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(409, problem.StatusCode);
        _mockMemberships.Verify(m => m.DeleteAsync(It.IsAny<Guid>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task RemoveMember_AlreadyAbsent_IsIdempotent()
    {
        var (householdId, owner, _) = HouseholdWithTwoMembers();

        var result = await _controller.RemoveMember(householdId, Guid.NewGuid().ToString(), owner.DeviceId);

        Assert.IsType<NoContentResult>(result);
        _mockMemberships.Verify(m => m.DeleteAsync(It.IsAny<Guid>(), It.IsAny<string>()), Times.Never);
    }

    // ── Device proof, rate limits and size caps (list-sharing security) ──────

    private HouseholdsController ControllerWith(Mock<IDeviceAuthenticator> devices, SharingLimiter? limiter = null) => new(
        _mockHouseholds.Object, _mockMemberships.Object, _mockInvites.Object, _mockDataFactory.Object,
        devices.Object, limiter ?? TestDevices.Limiter());

    private static Mock<IDeviceAuthenticator> Refusing(DeviceCheck check)
    {
        var mock = new Mock<IDeviceAuthenticator>();
        mock.Setup(d => d.VerifyAsync(It.IsAny<string?>())).ReturnsAsync(check);
        return mock;
    }

    public static TheoryData<string> Endpoints => new() { "invite", "redeem", "rename", "delete", "members", "remove" };

    [Theory]
    [MemberData(nameof(Endpoints))]
    public async Task EveryEndpoint_RefusesAnUnverifiedDevice_AndTouchesNothing(string endpoint)
    {
        var controller = ControllerWith(Refusing(DeviceCheck.WrongSecret));
        var householdId = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId))
            .ReturnsAsync(new Household { Id = householdId, OwnerDeviceId = "owner-device", Name = "List" });
        _mockMemberships.Setup(m => m.ExistsAsync(It.IsAny<Guid>(), It.IsAny<string>())).ReturnsAsync(true);

        IActionResult result = endpoint switch
        {
            "invite" => await controller.GenerateInvite(new GenerateInviteRequest { DeviceId = "owner-device", HouseholdId = householdId, InviteeLabel = "Sam" }),
            "redeem" => await controller.RedeemInvite("12345", new RedeemInviteRequest { DeviceId = "owner-device" }),
            "rename" => await controller.RenameHousehold(householdId, new RenameHouseholdRequest { DeviceId = "owner-device", Name = "x" }),
            "delete" => await controller.DeleteHousehold(householdId, "owner-device"),
            "members" => await controller.GetMembers(householdId, "owner-device"),
            _ => await controller.RemoveMember(householdId, "me", "owner-device"),
        };

        Assert.Equal(401, Assert.IsAssignableFrom<ObjectResult>(result).StatusCode);
        _mockHouseholds.Verify(h => h.DeleteAsync(It.IsAny<Guid>()), Times.Never);
        _mockHouseholds.Verify(h => h.UpdateNameAsync(It.IsAny<Guid>(), It.IsAny<string>()), Times.Never);
        _mockMemberships.Verify(m => m.DeleteAsync(It.IsAny<Guid>(), It.IsAny<string>()), Times.Never);
        _mockMemberships.Verify(m => m.GetAllForHouseholdAsync(It.IsAny<Guid>()), Times.Never);
        _mockInvites.Verify(i => i.GenerateAsync(It.IsAny<Guid>(), It.IsAny<string>(), It.IsAny<TimeSpan?>()), Times.Never);
        _mockInvites.Verify(i => i.RedeemAndCreateMembershipAsync(It.IsAny<string>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task RedeemInvite_WrongGuesses_AreLimited()
    {
        var controller = ControllerWith(TestDevices.AllowAll(),
            TestDevices.Limiter(new SharingLimits { RedeemAttemptsPerDevicePerHour = 3 }));
        _mockInvites.Setup(i => i.RedeemAndCreateMembershipAsync(It.IsAny<string>(), It.IsAny<string>()))
            .ReturnsAsync(new InviteRedemptionResult(InviteRedemptionOutcome.NotFound, null));

        for (var i = 0; i < 3; i++)
            Assert.Equal(404, Assert.IsAssignableFrom<ObjectResult>(
                await controller.RedeemInvite($"1000{i}", new RedeemInviteRequest { DeviceId = "guesser" })).StatusCode);

        var refused = await controller.RedeemInvite("10009", new RedeemInviteRequest { DeviceId = "guesser" });

        Assert.Equal(429, Assert.IsAssignableFrom<ObjectResult>(refused).StatusCode);
        _mockInvites.Verify(i => i.RedeemAndCreateMembershipAsync(It.IsAny<string>(), It.IsAny<string>()), Times.Exactly(3));
    }

    [Fact]
    public async Task RedeemInvite_Successes_DoNotUseUpTheLimit()
    {
        var controller = ControllerWith(TestDevices.AllowAll(),
            TestDevices.Limiter(new SharingLimits { RedeemAttemptsPerDevicePerHour = 2 }));
        var householdId = Guid.NewGuid();
        _mockInvites.Setup(i => i.RedeemAndCreateMembershipAsync(It.IsAny<string>(), "phone"))
            .ReturnsAsync(new InviteRedemptionResult(InviteRedemptionOutcome.Success, new Invite { HouseholdId = householdId }));
        _mockMemberships.Setup(m => m.GetAllForHouseholdAsync(householdId)).ReturnsAsync([]);
        var list = new Mock<IShoppingListRepository>();
        list.Setup(l => l.GetAllAsync()).ReturnsAsync([]);
        _mockDataFactory.Setup(d => d.CreateShoppingListRepository(householdId)).Returns(list.Object);
        var categories = new Mock<ICategoryRepository>();
        categories.Setup(c => c.GetAllAsync()).ReturnsAsync([]);
        _mockDataFactory.Setup(d => d.CreateCategoryRepository(householdId)).Returns(categories.Object);

        for (var i = 0; i < 5; i++)
            Assert.IsType<OkObjectResult>(await controller.RedeemInvite("12345", new RedeemInviteRequest { DeviceId = "phone" }));
    }

    [Theory]
    [InlineData("1234")]
    [InlineData("123456")]
    [InlineData("12a45")]
    public async Task RedeemInvite_NotAFiveDigitCode_IsNotFound_AndNotCounted(string code)
    {
        var controller = ControllerWith(TestDevices.AllowAll(),
            TestDevices.Limiter(new SharingLimits { RedeemAttemptsPerDevicePerHour = 1 }));

        for (var i = 0; i < 3; i++)
            Assert.Equal(404, Assert.IsAssignableFrom<ObjectResult>(
                await controller.RedeemInvite(code, new RedeemInviteRequest { DeviceId = "phone" })).StatusCode);
        _mockInvites.Verify(i => i.RedeemAndCreateMembershipAsync(It.IsAny<string>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task GenerateInvite_NewSharedLists_AreLimited()
    {
        var controller = ControllerWith(TestDevices.AllowAll(),
            TestDevices.Limiter(new SharingLimits { ListsCreatedPerDevicePerHour = 2 }));
        _mockHouseholds.Setup(h => h.CreateAsync(It.IsAny<string>(), It.IsAny<string>()))
            .ReturnsAsync(() => new Household { Id = Guid.NewGuid() });
        _mockInvites.Setup(i => i.GenerateAsync(It.IsAny<Guid>(), It.IsAny<string>(), It.IsAny<TimeSpan?>()))
            .ReturnsAsync(new Invite { Code = "12345" });
        var request = new GenerateInviteRequest { DeviceId = "phone", Name = "List", InviteeLabel = "Sam" };

        Assert.IsType<CreatedResult>(await controller.GenerateInvite(request));
        Assert.IsType<CreatedResult>(await controller.GenerateInvite(request));
        var refused = await controller.GenerateInvite(request);

        Assert.Equal(429, Assert.IsAssignableFrom<ObjectResult>(refused).StatusCode);
        _mockHouseholds.Verify(h => h.CreateAsync(It.IsAny<string>(), It.IsAny<string>()), Times.Exactly(2));
    }

    [Fact]
    public async Task GenerateInvite_TooManyItemsToSeed_IsRefused()
    {
        var request = new GenerateInviteRequest
        {
            DeviceId = "phone", Name = "List", InviteeLabel = "Sam",
            Items = Enumerable.Range(0, SharingInput.MaxSeedItems + 1)
                .Select(i => new ShoppingItemDto(Guid.NewGuid(), $"item {i}", null, null, Guid.NewGuid(), "", "Manual", false, DateTimeOffset.UtcNow, DateTimeOffset.UtcNow))
                .ToList(),
        };

        var result = await _controller.GenerateInvite(request);

        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(result).StatusCode);
        _mockHouseholds.Verify(h => h.CreateAsync(It.IsAny<string>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task GenerateInvite_CutsOverlongText()
    {
        _mockHouseholds.Setup(h => h.CreateAsync(It.IsAny<string>(), "phone")).ReturnsAsync(new Household { Id = Guid.NewGuid() });
        _mockInvites.Setup(i => i.GenerateAsync(It.IsAny<Guid>(), It.IsAny<string>(), It.IsAny<TimeSpan?>()))
            .ReturnsAsync(new Invite { Code = "12345" });

        await _controller.GenerateInvite(new GenerateInviteRequest
        {
            DeviceId = "phone", Name = new string('n', 5000), InviteeLabel = new string('l', 5000),
        });

        _mockHouseholds.Verify(h => h.CreateAsync(new string('n', SharingInput.MaxListName), "phone"), Times.Once);
        _mockInvites.Verify(i => i.GenerateAsync(It.IsAny<Guid>(), new string('l', SharingInput.MaxLabel), It.IsAny<TimeSpan?>()), Times.Once);
    }
}
