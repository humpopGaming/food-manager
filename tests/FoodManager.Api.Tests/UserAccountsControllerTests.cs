using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

public class UserAccountsControllerTests
{
    private readonly Mock<IUserAccountRepository> _mockUserAccounts;
    private readonly Mock<IHouseholdRepository> _mockHouseholds;
    private readonly Mock<IMembershipRepository> _mockMemberships;
    private readonly Mock<IHouseholdShoppingDataFactory> _mockDataFactory;
    private readonly Mock<IGoogleIdentityService> _mockGoogleIdentity;
    private readonly Mock<IAlexaOAuthTokenRepository> _mockAlexaTokens;
    private readonly Mock<IAppSessionTokenRepository> _mockSessionTokens;
    private readonly Mock<ISignInMethodRepository> _mockSignInMethods = new();
    private readonly UserAccountsController _controller;

    public UserAccountsControllerTests()
    {
        _mockUserAccounts = new Mock<IUserAccountRepository>();
        _mockHouseholds = new Mock<IHouseholdRepository>();
        _mockMemberships = new Mock<IMembershipRepository>();
        _mockDataFactory = new Mock<IHouseholdShoppingDataFactory>();
        _mockGoogleIdentity = new Mock<IGoogleIdentityService>();
        _mockAlexaTokens = new Mock<IAlexaOAuthTokenRepository>();
        _mockSessionTokens = new Mock<IAppSessionTokenRepository>();

        _controller = new UserAccountsController(
            _mockUserAccounts.Object,
            _mockHouseholds.Object,
            _mockMemberships.Object,
            _mockDataFactory.Object,
            _mockGoogleIdentity.Object,
            _mockAlexaTokens.Object,
            NullLogger<UserAccountsController>.Instance,
            _mockSessionTokens.Object,
            _mockSignInMethods.Object);
    }

    private void UseBearer(string token)
    {
        var ctx = new DefaultHttpContext();
        ctx.Request.Headers.Authorization = $"Bearer {token}";
        _controller.ControllerContext = new ControllerContext { HttpContext = ctx };
    }

    private void SetUpValidToken(string idToken, string subject, string email, string name) =>
        _mockGoogleIdentity.Setup(g => g.ValidateIdTokenAsync(idToken)).ReturnsAsync((subject, email, name));

    // ── POST /users/me/voice-list ──────────────────────────────────────────────

    [Fact]
    public async Task DesignateVoiceList_NeverSharedList_CreatesHouseholdAndBothMemberships()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1", Email = "alice@example.com", Name = "Alice" };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);

        var deviceId = Guid.NewGuid().ToString();
        var household = new Household { Id = Guid.NewGuid(), Name = "My List", OwnerDeviceId = deviceId, CreatedAt = DateTimeOffset.UtcNow };
        _mockHouseholds.Setup(h => h.CreateAsync("My List", deviceId)).ReturnsAsync(household);
        _mockMemberships.Setup(m => m.ExistsAsync(household.Id, "google:sub-1")).ReturnsAsync(false);

        var request = new DesignateVoiceListRequest
        {
            GoogleIdToken = "good-token",
            ListName = "My List",
            DeviceId = deviceId,
            Items = new List<ShoppingItemDto>(),
            Categories = new List<CategoryDto>()
        };

        var result = await _controller.DesignateVoiceList(request);

        var ok = Assert.IsType<OkObjectResult>(result);
        var response = Assert.IsType<DesignateVoiceListResponse>(ok.Value);
        Assert.Equal(household.Id, response.HouseholdId);
        Assert.Equal("My List", response.Name);

        _mockMemberships.Verify(m => m.CreateAsync(household.Id, deviceId, string.Empty), Times.Once);
        _mockMemberships.Verify(m => m.CreateAsync(household.Id, "google:sub-1", "Alice"), Times.Once);
        _mockDataFactory.Verify(d => d.SeedAsync(household.Id, It.IsAny<IReadOnlyList<ShoppingItemDto>>(), It.IsAny<IReadOnlyList<CategoryDto>>()), Times.Once);
        _mockUserAccounts.Verify(u => u.SetDesignatedHouseholdAsync(account.Id, household.Id), Times.Once);
    }

    [Fact]
    public async Task DesignateVoiceList_AlreadySharedList_OwnerDevice_EnsuresGoogleMembershipOnly()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1", Email = "alice@example.com", Name = "Alice" };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);

        var deviceId = Guid.NewGuid().ToString();
        var household = new Household { Id = Guid.NewGuid(), Name = "Shared List", OwnerDeviceId = deviceId, CreatedAt = DateTimeOffset.UtcNow };
        _mockHouseholds.Setup(h => h.GetByIdAsync(household.Id)).ReturnsAsync(household);
        _mockMemberships.Setup(m => m.ExistsAsync(household.Id, "google:sub-1")).ReturnsAsync(false);

        var request = new DesignateVoiceListRequest
        {
            GoogleIdToken = "good-token",
            HouseholdId = household.Id,
            DeviceId = deviceId
        };

        var result = await _controller.DesignateVoiceList(request);

        var ok = Assert.IsType<OkObjectResult>(result);
        var response = Assert.IsType<DesignateVoiceListResponse>(ok.Value);
        Assert.Equal(household.Id, response.HouseholdId);

        _mockHouseholds.Verify(h => h.CreateAsync(It.IsAny<string>(), It.IsAny<string>()), Times.Never);
        _mockMemberships.Verify(m => m.CreateAsync(household.Id, "google:sub-1", "Alice"), Times.Once);
        _mockUserAccounts.Verify(u => u.SetDesignatedHouseholdAsync(account.Id, household.Id), Times.Once);
    }

    [Fact]
    public async Task DesignateVoiceList_AlreadySharedList_NonOwnerDevice_Returns403()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1" };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);

        var ownerDeviceId = Guid.NewGuid().ToString();
        var callerDeviceId = Guid.NewGuid().ToString();
        var household = new Household { Id = Guid.NewGuid(), Name = "Shared List", OwnerDeviceId = ownerDeviceId, CreatedAt = DateTimeOffset.UtcNow };
        _mockHouseholds.Setup(h => h.GetByIdAsync(household.Id)).ReturnsAsync(household);

        var request = new DesignateVoiceListRequest
        {
            GoogleIdToken = "good-token",
            HouseholdId = household.Id,
            DeviceId = callerDeviceId
        };

        var result = await _controller.DesignateVoiceList(request);

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status403Forbidden, problem.StatusCode);
        _mockUserAccounts.Verify(u => u.SetDesignatedHouseholdAsync(It.IsAny<Guid>(), It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task DesignateVoiceList_GoogleMembershipAlreadyExists_DoesNotCreateDuplicate()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1" };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);

        var deviceId = Guid.NewGuid().ToString();
        var household = new Household { Id = Guid.NewGuid(), Name = "Shared List", OwnerDeviceId = deviceId, CreatedAt = DateTimeOffset.UtcNow };
        _mockHouseholds.Setup(h => h.GetByIdAsync(household.Id)).ReturnsAsync(household);
        _mockMemberships.Setup(m => m.ExistsAsync(household.Id, "google:sub-1")).ReturnsAsync(true);

        var request = new DesignateVoiceListRequest
        {
            GoogleIdToken = "good-token",
            HouseholdId = household.Id,
            DeviceId = deviceId
        };

        await _controller.DesignateVoiceList(request);

        _mockMemberships.Verify(m => m.CreateAsync(household.Id, "google:sub-1", It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task DesignateVoiceList_InvalidGoogleIdToken_Returns401()
    {
        _mockGoogleIdentity.Setup(g => g.ValidateIdTokenAsync("bad-token")).ThrowsAsync(new InvalidOperationException("bad token"));

        var request = new DesignateVoiceListRequest { GoogleIdToken = "bad-token", ListName = "My List", DeviceId = "device-1" };

        var result = await _controller.DesignateVoiceList(request);

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status401Unauthorized, problem.StatusCode);
    }

    [Fact]
    public async Task DesignateVoiceList_NoHouseholdIdAndNoListName_Returns400()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice"))
            .ReturnsAsync(new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1" });

        var request = new DesignateVoiceListRequest { GoogleIdToken = "good-token", DeviceId = "device-1" };

        var result = await _controller.DesignateVoiceList(request);

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status400BadRequest, problem.StatusCode);
    }

    // ── Change designated list (US5) ────────────────────────────────────────────

    [Fact]
    public async Task DesignateVoiceList_CalledAgainForDifferentHousehold_OverwritesDesignationLeavingTokensUntouched()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1", DesignatedHouseholdId = Guid.NewGuid() };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);

        var deviceId = Guid.NewGuid().ToString();
        var newHousehold = new Household { Id = Guid.NewGuid(), Name = "Second List", OwnerDeviceId = deviceId, CreatedAt = DateTimeOffset.UtcNow };
        _mockHouseholds.Setup(h => h.GetByIdAsync(newHousehold.Id)).ReturnsAsync(newHousehold);
        _mockMemberships.Setup(m => m.ExistsAsync(newHousehold.Id, "google:sub-1")).ReturnsAsync(false);

        var request = new DesignateVoiceListRequest
        {
            GoogleIdToken = "good-token",
            HouseholdId = newHousehold.Id,
            DeviceId = deviceId
        };

        var result = await _controller.DesignateVoiceList(request);

        var ok = Assert.IsType<OkObjectResult>(result);
        var response = Assert.IsType<DesignateVoiceListResponse>(ok.Value);
        Assert.Equal(newHousehold.Id, response.HouseholdId);
        _mockUserAccounts.Verify(u => u.SetDesignatedHouseholdAsync(account.Id, newHousehold.Id), Times.Once);
        _mockAlexaTokens.Verify(t => t.IssueAsync(It.IsAny<Guid>()), Times.Never);
        _mockAlexaTokens.Verify(t => t.RevokeAllForAccountAsync(It.IsAny<Guid>()), Times.Never);
    }

    // ── POST /users/me/voice-list/claim (spec 031 US5) ──────────────────────────
    // A new or reinstalled phone of an account that already has a voice list: the list exists only
    // on the server, owned by a device that is gone. Claiming gives this device access to it.

    private (UserAccount Account, Household Household) SetUpClaimable(string ownerDeviceId = "old-device")
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var householdId = Guid.NewGuid();
        var account = new UserAccount
        {
            Id = Guid.NewGuid(), GoogleSubject = "sub-1", Email = "alice@example.com", Name = "Alice",
            DesignatedHouseholdId = householdId
        };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);
        var household = new Household { Id = householdId, Name = "Aldi list", OwnerDeviceId = ownerDeviceId, CreatedAt = DateTimeOffset.UtcNow };
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId)).ReturnsAsync(household);

        var categoryId = Guid.NewGuid();
        var shoppingRepo = new Mock<IShoppingListRepository>();
        shoppingRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([
            new ShoppingItem { Id = Guid.NewGuid(), Name = "bread", CategoryId = categoryId, Source = ItemSource.Voice },
            new ShoppingItem { Id = Guid.NewGuid(), Name = "Kylie", CategoryId = categoryId, Source = ItemSource.Voice }]);
        var categoryRepo = new Mock<ICategoryRepository>();
        categoryRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([new Category { Id = categoryId, Name = "Bakery" }]);
        _mockDataFactory.Setup(d => d.CreateShoppingListRepository(householdId)).Returns(shoppingRepo.Object);
        _mockDataFactory.Setup(d => d.CreateCategoryRepository(householdId)).Returns(categoryRepo.Object);
        return (account, household);
    }

    [Fact]
    public async Task ClaimVoiceList_AddsTheDeviceAsMemberAndOwnerAndReturnsTheSnapshot()
    {
        var (account, household) = SetUpClaimable();
        _mockMemberships.Setup(m => m.ExistsAsync(household.Id, "new-device")).ReturnsAsync(false);
        _mockMemberships.Setup(m => m.ExistsAsync(household.Id, "google:sub-1")).ReturnsAsync(true);

        var result = await _controller.ClaimVoiceList(new ClaimVoiceListRequest { GoogleIdToken = "good-token", DeviceId = "new-device" });

        var ok = Assert.IsType<OkObjectResult>(result);
        var body = Assert.IsType<RedeemInviteResponse>(ok.Value);
        Assert.Equal(household.Id, body.HouseholdId);
        Assert.Equal("Aldi list", body.Name);
        Assert.Equal("new-device", body.OwnerDeviceId);
        Assert.Equal(new[] { "Kylie", "bread" }, body.Items.Select(i => i.Name).OrderBy(n => n, StringComparer.Ordinal));
        Assert.Equal("Bakery", Assert.Single(body.Categories).Name);
        _mockMemberships.Verify(m => m.CreateAsync(household.Id, "new-device", It.IsAny<string>()), Times.Once);
        _mockHouseholds.Verify(h => h.SetOwnerAsync(household.Id, "new-device"), Times.Once);
    }

    [Fact]
    public async Task ClaimVoiceList_AlreadyAMember_DoesNotAddASecondMembership()
    {
        var (_, household) = SetUpClaimable();
        _mockMemberships.Setup(m => m.ExistsAsync(household.Id, "new-device")).ReturnsAsync(true);
        _mockMemberships.Setup(m => m.ExistsAsync(household.Id, "google:sub-1")).ReturnsAsync(true);

        await _controller.ClaimVoiceList(new ClaimVoiceListRequest { GoogleIdToken = "good-token", DeviceId = "new-device" });

        _mockMemberships.Verify(m => m.CreateAsync(household.Id, "new-device", It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task ClaimVoiceList_CalledTwice_ReturnsTheSameThing()
    {
        var (_, household) = SetUpClaimable();
        _mockMemberships.Setup(m => m.ExistsAsync(household.Id, It.IsAny<string>())).ReturnsAsync(true);
        var request = new ClaimVoiceListRequest { GoogleIdToken = "good-token", DeviceId = "new-device" };

        var first = Assert.IsType<RedeemInviteResponse>(Assert.IsType<OkObjectResult>(await _controller.ClaimVoiceList(request)).Value);
        var second = Assert.IsType<RedeemInviteResponse>(Assert.IsType<OkObjectResult>(await _controller.ClaimVoiceList(request)).Value);

        Assert.Equal(first.HouseholdId, second.HouseholdId);
        Assert.Equal(first.OwnerDeviceId, second.OwnerDeviceId);
        Assert.Equal(first.Items.Count, second.Items.Count);
        _mockMemberships.Verify(m => m.CreateAsync(It.IsAny<Guid>(), It.IsAny<string>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task ClaimVoiceList_OnlyEverTouchesTheCallersOwnDesignatedHousehold()
    {
        var (_, household) = SetUpClaimable();
        var someoneElses = Guid.NewGuid();
        _mockHouseholds.Setup(h => h.GetByIdAsync(someoneElses))
            .ReturnsAsync(new Household { Id = someoneElses, Name = "Not yours", OwnerDeviceId = "other-device", CreatedAt = DateTimeOffset.UtcNow });
        _mockMemberships.Setup(m => m.ExistsAsync(It.IsAny<Guid>(), It.IsAny<string>())).ReturnsAsync(true);

        await _controller.ClaimVoiceList(new ClaimVoiceListRequest { GoogleIdToken = "good-token", DeviceId = "new-device" });

        _mockHouseholds.Verify(h => h.SetOwnerAsync(household.Id, "new-device"), Times.Once);
        _mockHouseholds.Verify(h => h.SetOwnerAsync(someoneElses, It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task ClaimVoiceList_LeavesTheDesignationAndAlexaTokensAlone()
    {
        var (_, household) = SetUpClaimable();
        _mockMemberships.Setup(m => m.ExistsAsync(household.Id, It.IsAny<string>())).ReturnsAsync(false);

        await _controller.ClaimVoiceList(new ClaimVoiceListRequest { GoogleIdToken = "good-token", DeviceId = "new-device" });

        _mockUserAccounts.Verify(u => u.SetDesignatedHouseholdAsync(It.IsAny<Guid>(), It.IsAny<Guid>()), Times.Never);
        _mockAlexaTokens.Verify(t => t.IssueAsync(It.IsAny<Guid>()), Times.Never);
        _mockAlexaTokens.Verify(t => t.RevokeAllForAccountAsync(It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task ClaimVoiceList_InvalidCredential_Returns401AndChangesNothing()
    {
        _mockGoogleIdentity.Setup(g => g.ValidateIdTokenAsync("bad-token")).ThrowsAsync(new InvalidOperationException("bad token"));

        var result = await _controller.ClaimVoiceList(new ClaimVoiceListRequest { GoogleIdToken = "bad-token", DeviceId = "new-device" });

        Assert.Equal(StatusCodes.Status401Unauthorized, Assert.IsType<ObjectResult>(result).StatusCode);
        _mockHouseholds.Verify(h => h.SetOwnerAsync(It.IsAny<Guid>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task ClaimVoiceList_NoDeviceId_Returns400()
    {
        SetUpClaimable();

        var result = await _controller.ClaimVoiceList(new ClaimVoiceListRequest { GoogleIdToken = "good-token", DeviceId = " " });

        Assert.Equal(StatusCodes.Status400BadRequest, Assert.IsType<ObjectResult>(result).StatusCode);
        _mockHouseholds.Verify(h => h.SetOwnerAsync(It.IsAny<Guid>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task ClaimVoiceList_AccountWithNoVoiceList_Returns404NoVoiceList()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice"))
            .ReturnsAsync(new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1", DesignatedHouseholdId = null });

        var result = await _controller.ClaimVoiceList(new ClaimVoiceListRequest { GoogleIdToken = "good-token", DeviceId = "new-device" });

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status404NotFound, problem.StatusCode);
        Assert.Equal("no_voice_list", Assert.IsType<ProblemDetails>(problem.Value).Extensions["reason"]);
        _mockHouseholds.Verify(h => h.SetOwnerAsync(It.IsAny<Guid>(), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task ClaimVoiceList_DesignatedHouseholdNoLongerExists_Returns404()
    {
        var (_, household) = SetUpClaimable();
        _mockHouseholds.Setup(h => h.GetByIdAsync(household.Id)).ReturnsAsync((Household?)null);

        var result = await _controller.ClaimVoiceList(new ClaimVoiceListRequest { GoogleIdToken = "good-token", DeviceId = "new-device" });

        Assert.Equal(StatusCodes.Status404NotFound, Assert.IsType<ObjectResult>(result).StatusCode);
        _mockHouseholds.Verify(h => h.SetOwnerAsync(It.IsAny<Guid>(), It.IsAny<string>()), Times.Never);
    }

    // ── GET /users/me ───────────────────────────────────────────────────────────

    [Fact]
    public async Task GetStatus_NoDesignationAndNoLink_ReturnsFalseAndNulls()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1", Email = "alice@example.com", Name = "Alice", DesignatedHouseholdId = null };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);
        _mockAlexaTokens.Setup(t => t.HasActiveTokenAsync(account.Id)).ReturnsAsync(false);

        var result = await _controller.GetStatus("good-token");

        var ok = Assert.IsType<OkObjectResult>(result);
        var response = Assert.IsType<UserStatusResponse>(ok.Value);
        Assert.Equal("alice@example.com", response.Email);
        Assert.Equal("Alice", response.Name);
        Assert.Null(response.DesignatedHouseholdId);
        Assert.Null(response.DesignatedListName);
        Assert.False(response.AlexaLinked);
    }

    [Fact]
    public async Task GetStatus_DesignatedListAndLinked_ReturnsTrueAndListName()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var householdId = Guid.NewGuid();
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1", Email = "alice@example.com", Name = "Alice", DesignatedHouseholdId = householdId };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId)).ReturnsAsync(new Household { Id = householdId, Name = "My List", OwnerDeviceId = "device-1", CreatedAt = DateTimeOffset.UtcNow });
        _mockAlexaTokens.Setup(t => t.HasActiveTokenAsync(account.Id)).ReturnsAsync(true);

        var result = await _controller.GetStatus("good-token");

        var ok = Assert.IsType<OkObjectResult>(result);
        var response = Assert.IsType<UserStatusResponse>(ok.Value);
        Assert.Equal(householdId, response.DesignatedHouseholdId);
        Assert.Equal("My List", response.DesignatedListName);
        Assert.True(response.AlexaLinked);
    }

    // ── spec 012: bearer app-session-token auth ────────────────────────────────

    [Fact]
    public async Task GetStatus_BearerToken_TakesPrecedence_AndReportsSignedIn()
    {
        var accountId = Guid.NewGuid();
        var account = new UserAccount { Id = accountId, GoogleSubject = "sub-1", Email = "alice@example.com", Name = "Alice" };
        _mockSessionTokens.Setup(s => s.ResolveAccountAsync("bearer-abc")).ReturnsAsync(accountId);
        _mockUserAccounts.Setup(u => u.GetByIdAsync(accountId)).ReturnsAsync(account);
        _mockAlexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);
        UseBearer("bearer-abc");

        var result = await _controller.GetStatus(googleIdToken: null);

        var response = Assert.IsType<UserStatusResponse>(Assert.IsType<OkObjectResult>(result).Value);
        Assert.True(response.SignedIn);
        Assert.Equal("alice@example.com", response.Email);
        _mockGoogleIdentity.Verify(g => g.ValidateIdTokenAsync(It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task GetStatus_InvalidBearerToken_Returns401()
    {
        _mockSessionTokens.Setup(s => s.ResolveAccountAsync("revoked")).ReturnsAsync((Guid?)null);
        UseBearer("revoked");

        var result = await _controller.GetStatus(googleIdToken: null);

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status401Unauthorized, problem.StatusCode);
    }

    [Fact]
    public async Task GetStatus_NoAuthAtAll_Returns401()
    {
        var result = await _controller.GetStatus(googleIdToken: null);

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status401Unauthorized, problem.StatusCode);
    }

    [Fact]
    public async Task GetStatus_GoogleIdTokenPath_StillWorksVerbatim_AndReportsNotSignedIn()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1", Email = "alice@example.com", Name = "Alice" };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);
        _mockAlexaTokens.Setup(t => t.HasActiveTokenAsync(account.Id)).ReturnsAsync(false);

        var result = await _controller.GetStatus("good-token");

        var response = Assert.IsType<UserStatusResponse>(Assert.IsType<OkObjectResult>(result).Value);
        Assert.False(response.SignedIn);
    }

    [Fact]
    public async Task GetStatus_ExtendedPayload_HasDesignatedHouseholdId()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var householdId = Guid.NewGuid();
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1", Email = "alice@example.com", Name = "Alice", DesignatedHouseholdId = householdId };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);
        _mockHouseholds.Setup(h => h.GetByIdAsync(householdId)).ReturnsAsync(new Household { Id = householdId, Name = "My List", OwnerDeviceId = "device-1" });
        _mockAlexaTokens.Setup(t => t.HasActiveTokenAsync(account.Id)).ReturnsAsync(true);

        var result = await _controller.GetStatus("good-token");

        var response = Assert.IsType<UserStatusResponse>(Assert.IsType<OkObjectResult>(result).Value);
        Assert.Equal(householdId, response.DesignatedHouseholdId);
        Assert.Equal("My List", response.DesignatedListName);
    }

    // ── POST /users/me/sign-out ────────────────────────────────────────────────

    [Fact]
    public async Task SignOut_WhileAlexaConnected_WithoutFlag_Returns409()
    {
        var accountId = Guid.NewGuid();
        _mockSessionTokens.Setup(s => s.ResolveAccountAsync("bearer")).ReturnsAsync(accountId);
        _mockUserAccounts.Setup(u => u.GetByIdAsync(accountId)).ReturnsAsync(new UserAccount { Id = accountId });
        _mockAlexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);
        UseBearer("bearer");

        var result = await _controller.SignOut();

        var conflict = Assert.IsType<ConflictObjectResult>(result);
        Assert.Equal("alexa_connected", Assert.IsType<SignOutConflictResponse>(conflict.Value).Error);
        _mockSessionTokens.Verify(s => s.RevokeAsync(It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task SignOut_NotConnected_RevokesOnlyThisDeviceToken_KeepsAccount()
    {
        var accountId = Guid.NewGuid();
        _mockSessionTokens.Setup(s => s.ResolveAccountAsync("bearer")).ReturnsAsync(accountId);
        _mockUserAccounts.Setup(u => u.GetByIdAsync(accountId)).ReturnsAsync(new UserAccount { Id = accountId });
        _mockAlexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(false);
        UseBearer("bearer");

        var result = await _controller.SignOut();

        Assert.IsType<NoContentResult>(result);
        _mockSessionTokens.Verify(s => s.RevokeAsync("bearer"), Times.Once);
        _mockAlexaTokens.Verify(t => t.RevokeAllForAccountAsync(It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task SignOut_WithDisconnectAlexaFlag_RevokesLinkClearsDesignationAndToken()
    {
        var accountId = Guid.NewGuid();
        _mockSessionTokens.Setup(s => s.ResolveAccountAsync("bearer")).ReturnsAsync(accountId);
        _mockUserAccounts.Setup(u => u.GetByIdAsync(accountId)).ReturnsAsync(new UserAccount { Id = accountId });
        _mockAlexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);
        UseBearer("bearer");

        var result = await _controller.SignOut(disconnectAlexa: true);

        Assert.IsType<NoContentResult>(result);
        _mockAlexaTokens.Verify(t => t.RevokeAllForAccountAsync(accountId), Times.Once);
        _mockUserAccounts.Verify(u => u.ClearDesignatedHouseholdAsync(accountId), Times.Once);
        _mockSessionTokens.Verify(s => s.RevokeAsync("bearer"), Times.Once);
    }

    // ── DELETE /users/me/alexa-link ─────────────────────────────────────────────

    [Fact]
    public async Task DisconnectAlexa_NothingLinked_IsIdempotentAndRevokesNothingMeaningful()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1" };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);

        var result = await _controller.DisconnectAlexa(new DisconnectAlexaRequest { GoogleIdToken = "good-token" });

        Assert.IsType<NoContentResult>(result);
        _mockAlexaTokens.Verify(t => t.RevokeAllForAccountAsync(account.Id), Times.Once);
    }

    [Fact]
    public async Task DisconnectAlexa_ActiveLink_RevokesAndLeavesDesignationUntouched()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1", DesignatedHouseholdId = Guid.NewGuid() };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);

        var result = await _controller.DisconnectAlexa(new DisconnectAlexaRequest { GoogleIdToken = "good-token" });

        Assert.IsType<NoContentResult>(result);
        _mockAlexaTokens.Verify(t => t.RevokeAllForAccountAsync(account.Id), Times.Once);
        _mockUserAccounts.Verify(u => u.SetDesignatedHouseholdAsync(It.IsAny<Guid>(), It.IsAny<Guid>()), Times.Never);
    }

    // ── DELETE /users/me/voice-list ─────────────────────────────────────────────

    [Fact]
    public async Task UnlinkVoiceList_DesignatedList_ClearsDesignationAndLeavesAlexaLinkUntouched()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1", DesignatedHouseholdId = Guid.NewGuid() };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);

        var result = await _controller.UnlinkVoiceList(new DisconnectAlexaRequest { GoogleIdToken = "good-token" });

        Assert.IsType<NoContentResult>(result);
        _mockUserAccounts.Verify(u => u.ClearDesignatedHouseholdAsync(account.Id), Times.Once);
        _mockAlexaTokens.Verify(t => t.RevokeAllForAccountAsync(It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task UnlinkVoiceList_NothingDesignated_IsIdempotent()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1", DesignatedHouseholdId = null };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);

        var result = await _controller.UnlinkVoiceList(new DisconnectAlexaRequest { GoogleIdToken = "good-token" });

        Assert.IsType<NoContentResult>(result);
        _mockUserAccounts.Verify(u => u.ClearDesignatedHouseholdAsync(account.Id), Times.Once);
    }

    [Fact]
    public async Task UnlinkVoiceList_InvalidGoogleIdToken_Returns401()
    {
        _mockGoogleIdentity.Setup(g => g.ValidateIdTokenAsync("bad-token")).ThrowsAsync(new InvalidOperationException("bad token"));

        var result = await _controller.UnlinkVoiceList(new DisconnectAlexaRequest { GoogleIdToken = "bad-token" });

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status401Unauthorized, problem.StatusCode);
        _mockUserAccounts.Verify(u => u.ClearDesignatedHouseholdAsync(It.IsAny<Guid>()), Times.Never);
    }

    // ── DELETE /users/me (spec 020) ────────────────────────────────────────────

    [Fact]
    public async Task DeleteAccount_Bearer_DeletesEverythingInOrderAndReturnsNoContent()
    {
        var accountId = Guid.NewGuid();
        var householdId = Guid.NewGuid();
        var account = new UserAccount { Id = accountId, GoogleSubject = "sub-1", Email = "alice@example.com", Name = "Alice", DesignatedHouseholdId = householdId };
        _mockSessionTokens.Setup(t => t.ResolveAccountAsync("bearer-1")).ReturnsAsync(accountId);
        _mockUserAccounts.Setup(u => u.GetByIdAsync(accountId)).ReturnsAsync(account);
        UseBearer("bearer-1");

        var calls = new List<string>();
        _mockAlexaTokens.Setup(a => a.DeleteAllForAccountAsync(accountId)).Callback(() => calls.Add("alexa")).Returns(Task.CompletedTask);
        _mockMemberships.Setup(m => m.DeleteAsync(householdId, "google:sub-1")).Callback(() => calls.Add("membership")).Returns(Task.CompletedTask);
        _mockUserAccounts.Setup(u => u.DeleteAsync(accountId)).Callback(() => calls.Add("account")).Returns(Task.CompletedTask);
        _mockSessionTokens.Setup(t => t.DeleteAllForAccountAsync(accountId)).Callback(() => calls.Add("sessions")).Returns(Task.CompletedTask);

        var result = await _controller.DeleteAccount();

        Assert.IsType<NoContentResult>(result);
        // Session tokens last, so a mid-way failure can be retried with the same credential.
        Assert.Equal(new[] { "alexa", "membership", "account", "sessions" }, calls);
    }

    [Fact]
    public async Task DeleteAccount_NoDesignatedHousehold_SkipsMembershipRemoval()
    {
        var accountId = Guid.NewGuid();
        var account = new UserAccount { Id = accountId, GoogleSubject = "sub-1", Email = "alice@example.com", Name = "Alice" };
        _mockSessionTokens.Setup(t => t.ResolveAccountAsync("bearer-1")).ReturnsAsync(accountId);
        _mockUserAccounts.Setup(u => u.GetByIdAsync(accountId)).ReturnsAsync(account);
        UseBearer("bearer-1");

        var result = await _controller.DeleteAccount();

        Assert.IsType<NoContentResult>(result);
        _mockMemberships.Verify(m => m.DeleteAsync(It.IsAny<Guid>(), It.IsAny<string>()), Times.Never);
        _mockUserAccounts.Verify(u => u.DeleteAsync(accountId), Times.Once);
    }

    [Fact]
    public async Task DeleteAccount_GoogleIdToken_DeletesTheAccount()
    {
        SetUpValidToken("good-token", "sub-1", "alice@example.com", "Alice");
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1", Email = "alice@example.com", Name = "Alice" };
        _mockUserAccounts.Setup(u => u.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(account);

        var result = await _controller.DeleteAccount(new DisconnectAlexaRequest { GoogleIdToken = "good-token" });

        Assert.IsType<NoContentResult>(result);
        _mockUserAccounts.Verify(u => u.DeleteAsync(account.Id), Times.Once);
        _mockSessionTokens.Verify(t => t.DeleteAllForAccountAsync(account.Id), Times.Once);
        _mockAlexaTokens.Verify(a => a.DeleteAllForAccountAsync(account.Id), Times.Once);
    }

    [Fact]
    public async Task DeleteAccount_NoCredentials_Returns401AndDeletesNothing()
    {
        var result = await _controller.DeleteAccount();

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status401Unauthorized, problem.StatusCode);
        _mockUserAccounts.Verify(u => u.DeleteAsync(It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task DeleteAccount_RevokedBearer_Returns401AndDeletesNothing()
    {
        _mockSessionTokens.Setup(t => t.ResolveAccountAsync("stale")).ReturnsAsync((Guid?)null);
        UseBearer("stale");

        var result = await _controller.DeleteAccount();

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status401Unauthorized, problem.StatusCode);
        _mockUserAccounts.Verify(u => u.DeleteAsync(It.IsAny<Guid>()), Times.Never);
    }

    // ── spec 030 T007: voice-list membership key ───────────────────────────────

    [Fact]
    public void MembershipKeys_GoogleAccountKeepsGoogleKey_NonGoogleAccountUsesAccountId()
    {
        var google = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "sub-1" };
        var other = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = null };

        Assert.Equal("google:sub-1", MembershipKeys.ForAccount(google));
        Assert.Equal($"account:{other.Id}", MembershipKeys.ForAccount(other));
    }

    [Fact]
    public async Task DesignateVoiceList_NonGoogleAccount_CreatesAccountKeyedMembership()
    {
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = null, Email = "z@example.com", Name = "" };
        _mockSessionTokens.Setup(t => t.ResolveAccountAsync("bearer-z")).ReturnsAsync(account.Id);
        _mockUserAccounts.Setup(u => u.GetByIdAsync(account.Id)).ReturnsAsync(account);
        UseBearer("bearer-z");
        var deviceId = Guid.NewGuid().ToString();
        var household = new Household { Id = Guid.NewGuid(), Name = "My List", OwnerDeviceId = deviceId, CreatedAt = DateTimeOffset.UtcNow };
        _mockHouseholds.Setup(h => h.CreateAsync("My List", deviceId)).ReturnsAsync(household);
        _mockMemberships.Setup(m => m.ExistsAsync(household.Id, $"account:{account.Id}")).ReturnsAsync(false);

        var result = await _controller.DesignateVoiceList(new DesignateVoiceListRequest { ListName = "My List", DeviceId = deviceId });

        Assert.IsType<OkObjectResult>(result);
        _mockMemberships.Verify(m => m.CreateAsync(household.Id, $"account:{account.Id}", "z@example.com"), Times.Once);
        _mockMemberships.Verify(m => m.CreateAsync(household.Id, It.Is<string>(k => k.StartsWith("google:")), It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task DeleteAccount_NonGoogleAccount_RemovesTheAccountKeyedMembership()
    {
        var householdId = Guid.NewGuid();
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = null, DesignatedHouseholdId = householdId };
        _mockSessionTokens.Setup(t => t.ResolveAccountAsync("bearer-z")).ReturnsAsync(account.Id);
        _mockUserAccounts.Setup(u => u.GetByIdAsync(account.Id)).ReturnsAsync(account);
        UseBearer("bearer-z");

        var result = await _controller.DeleteAccount();

        Assert.IsType<NoContentResult>(result);
        _mockMemberships.Verify(m => m.DeleteAsync(householdId, $"account:{account.Id}"), Times.Once);
    }

    [Fact]
    public async Task DeleteAccount_RemovesEverySignInMethod_BeforeTheSessionTokens()
    {
        var account = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = null, Email = "z@example.com" };
        _mockSessionTokens.Setup(t => t.ResolveAccountAsync("bearer-z")).ReturnsAsync(account.Id);
        _mockUserAccounts.Setup(u => u.GetByIdAsync(account.Id)).ReturnsAsync(account);
        UseBearer("bearer-z");
        var calls = new List<string>();
        _mockSignInMethods.Setup(m => m.DeleteAllForAccountAsync(account.Id)).Callback(() => calls.Add("methods")).Returns(Task.CompletedTask);
        _mockSessionTokens.Setup(t => t.DeleteAllForAccountAsync(account.Id)).Callback(() => calls.Add("sessions")).Returns(Task.CompletedTask);

        var result = await _controller.DeleteAccount();

        Assert.IsType<NoContentResult>(result);
        Assert.Equal(new[] { "methods", "sessions" }, calls);
    }
}
