using Alexa.NET;
using Alexa.NET.Request;
using Alexa.NET.Request.Type;
using Alexa.NET.Response;
using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

public class AlexaControllerTests
{
    private const string ValidAccessToken = "valid-access-token";
    private static readonly Guid UncategorizedId = Guid.Parse("00000000-0009-0009-0009-000000000000");

    private readonly Mock<IHouseholdShoppingDataFactory> _mockDataFactory;
    private readonly Mock<IUserAccountRepository> _mockUserAccounts;
    private readonly Mock<IAlexaOAuthTokenRepository> _mockAlexaTokens;
    private readonly Mock<IShoppingListRepository> _mockRepo;
    private readonly AlexaController _controller;
    private readonly Guid _householdId = Guid.NewGuid();

    public AlexaControllerTests()
    {
        _mockDataFactory = new Mock<IHouseholdShoppingDataFactory>();
        _mockUserAccounts = new Mock<IUserAccountRepository>();
        _mockAlexaTokens = new Mock<IAlexaOAuthTokenRepository>();
        _mockRepo = new Mock<IShoppingListRepository>();

        _controller = new AlexaController(
            _mockDataFactory.Object,
            _mockUserAccounts.Object,
            _mockAlexaTokens.Object);

        // Default: ValidAccessToken resolves to a UserAccount linked to _householdId, whose
        // list-designated" happy path every add/edit/delete test builds on.
        SetUpLinkedAccount(_householdId);
    }

    private void SetUpLinkedAccount(Guid householdId, string accessToken = ValidAccessToken)
    {
        var userAccountId = Guid.NewGuid();
        _mockAlexaTokens.Setup(t => t.FindByAccessTokenAsync(accessToken))
            .ReturnsAsync(new AlexaOAuthToken { Id = Guid.NewGuid(), UserAccountId = userAccountId, AccessTokenExpiresAt = DateTimeOffset.UtcNow.AddHours(1) });
        _mockUserAccounts.Setup(u => u.GetByIdAsync(userAccountId))
            .ReturnsAsync(new UserAccount { Id = userAccountId, DesignatedHouseholdId = householdId });
        _mockDataFactory.Setup(f => f.CreateShoppingListRepository(householdId)).Returns(_mockRepo.Object);
    }

    private static Session BuildSession(string? accessToken) =>
        new() { User = new User { AccessToken = accessToken } };

    private static SkillRequest BuildAddItemRequest(
        string itemName, DateTime? timestamp = null, string? accessToken = ValidAccessToken, string? quantity = null) =>
        new()
        {
            Session = BuildSession(accessToken),
            Request = new IntentRequest
            {
                Intent = new Intent
                {
                    Name = "AddItemIntent",
                    Slots = quantity is null
                        ? new Dictionary<string, Slot>
                        {
                            ["item"] = new() { Name = "item", Value = itemName }
                        }
                        : new Dictionary<string, Slot>
                        {
                            ["item"] = new() { Name = "item", Value = itemName },
                            ["quantity"] = new() { Name = "quantity", Value = quantity }
                        }
                },
                Timestamp = timestamp ?? DateTime.UtcNow
            }
        };

    private static string GetSpeechText(IActionResult result)
    {
        var ok = Assert.IsType<OkObjectResult>(result);
        var response = Assert.IsType<SkillResponse>(ok.Value);
        var speech = Assert.IsType<PlainTextOutputSpeech>(response.Response.OutputSpeech);
        return speech.Text;
    }

    private static SkillRequest BuildRequestWithNoSlots(string intentName, string? accessToken = ValidAccessToken) =>
        new()
        {
            Session = BuildSession(accessToken),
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
    public async Task Post_AddItemIntent_ValidRequest_AddsItemToHouseholdRepository()
    {
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>()))
                 .ReturnsAsync((ShoppingItem i) => i);

        await _controller.Post(BuildAddItemRequest("milk"));

        _mockRepo.Verify(r => r.AddAsync(It.Is<ShoppingItem>(i =>
            i.Name == "Milk" &&
            i.CategoryId == UncategorizedId &&
            i.Source == ItemSource.Voice)), Times.Once);
    }

    [Fact]
    public async Task Post_AddItemIntent_ValidRequest_ReturnsOkWithSkillResponse()
    {
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>()))
                 .ReturnsAsync((ShoppingItem i) => i);

        var result = await _controller.Post(BuildAddItemRequest("milk"));

        var ok = Assert.IsType<OkObjectResult>(result);
        Assert.NotNull(ok.Value);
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

    [Fact]
    public async Task Post_AddItemIntent_NoQuantity_SpeaksResolvedItemNameOnly()
    {
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);

        var result = await _controller.Post(BuildAddItemRequest("milk"));

        Assert.Equal("Added milk.", GetSpeechText(result));
    }

    [Fact]
    public async Task Post_AddItemIntent_WithQuantity_SpeaksResolvedItemAndQuantity()
    {
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);

        var result = await _controller.Post(BuildAddItemRequest("milk", quantity: "2"));

        Assert.Equal("Added 2 milk.", GetSpeechText(result));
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
            Session = BuildSession(ValidAccessToken),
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
        Assert.Equal("Removed milk.", GetSpeechText(result));
    }

    [Fact]
    public async Task Post_DeleteItemIntent_NonExistentItem_ReturnsNotFoundSpeech()
    {
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([]);

        var request = new SkillRequest
        {
            Session = BuildSession(ValidAccessToken),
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

    // ── Edit Item ─────────────────────────────────────────────────────────────

    [Fact]
    public async Task Post_EditItemIntent_ExistingItem_Updates()
    {
        var itemId = Guid.NewGuid();
        var existing = new ShoppingItem { Id = itemId, Name = "milk", CategoryId = Guid.NewGuid() };
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([existing]);
        _mockRepo.Setup(r => r.UpdateAsync(It.IsAny<ShoppingItem>()))
                 .ReturnsAsync((ShoppingItem i) => i);

        var request = new SkillRequest
        {
            Session = BuildSession(ValidAccessToken),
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
        Assert.Equal("Updated milk to 2 litres.", GetSpeechText(result));
    }

    [Fact]
    public async Task Post_EditItemIntent_NoQuantityGiven_DoesNotSpeakPersistedQuantity()
    {
        var itemId = Guid.NewGuid();
        var existing = new ShoppingItem { Id = itemId, Name = "milk", Quantity = 3m, CategoryId = Guid.NewGuid() };
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([existing]);
        _mockRepo.Setup(r => r.UpdateAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);

        var request = new SkillRequest
        {
            Session = BuildSession(ValidAccessToken),
            Request = new IntentRequest
            {
                Intent = new Intent
                {
                    Name = "EditItemIntent",
                    Slots = new Dictionary<string, Slot>
                    {
                        ["item"] = new() { Name = "item", Value = "milk" },
                        ["newItem"] = new() { Name = "newItem", Value = "oat milk" }
                    }
                },
                Timestamp = DateTime.UtcNow
            }
        };

        var result = await _controller.Post(request);

        Assert.Equal("Updated milk to oat milk.", GetSpeechText(result));
    }

    // The server never picks a Category for a voice Item: the app does, on-device, when it syncs (#123).

    private static SkillRequest BuildEditRequest(params (string Name, string Value)[] slots) =>
        new()
        {
            Session = BuildSession(ValidAccessToken),
            Request = new IntentRequest
            {
                Intent = new Intent
                {
                    Name = "EditItemIntent",
                    Slots = slots.ToDictionary(s => s.Name, s => new Slot { Name = s.Name, Value = s.Value })
                },
                Timestamp = DateTime.UtcNow
            }
        };

    private async Task<ShoppingItem> EditAsync(ShoppingItem existing, params (string Name, string Value)[] slots)
    {
        ShoppingItem? saved = null;
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([existing]);
        _mockRepo.Setup(r => r.UpdateAsync(It.IsAny<ShoppingItem>()))
                 .Callback((ShoppingItem i) => saved = i)
                 .ReturnsAsync((ShoppingItem i) => i);

        await _controller.Post(BuildEditRequest(slots));

        return saved!;
    }

    [Fact]
    public async Task Post_EditItemIntent_QuantityOnly_KeepsTheUsersCategory()
    {
        var chosen = Guid.NewGuid();
        var existing = new ShoppingItem { Id = Guid.NewGuid(), Name = "eggs", CategoryId = chosen, Source = ItemSource.Manual };

        var saved = await EditAsync(existing, ("item", "eggs"), ("quantity", "12"));

        Assert.Equal(chosen, saved.CategoryId);
        Assert.Equal(ItemSource.Manual, saved.Source);
    }

    [Fact]
    public async Task Post_EditItemIntent_SameNameInAnotherCase_KeepsTheUsersCategory()
    {
        var chosen = Guid.NewGuid();
        var existing = new ShoppingItem { Id = Guid.NewGuid(), Name = "Eggs", CategoryId = chosen };

        var saved = await EditAsync(existing, ("item", "eggs"), ("newItem", "eggs"), ("quantity", "6"));

        Assert.Equal(chosen, saved.CategoryId);
    }

    [Fact]
    public async Task Post_EditItemIntent_Rename_LeavesTheCategoryForTheAppToChoose()
    {
        var existing = new ShoppingItem { Id = Guid.NewGuid(), Name = "milk", CategoryId = Guid.NewGuid(), Source = ItemSource.Manual };

        var saved = await EditAsync(existing, ("item", "milk"), ("newItem", "washing powder"));

        Assert.Equal(UncategorizedId, saved.CategoryId);
        Assert.Equal(ItemSource.Voice, saved.Source);
    }

    [Fact]
    public async Task Post_EditItemIntent_NonExistentItem_ReturnsNotFoundSpeech()
    {
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([]);

        var request = new SkillRequest
        {
            Session = BuildSession(ValidAccessToken),
            Request = new IntentRequest
            {
                Intent = new Intent
                {
                    Name = "EditItemIntent",
                    Slots = new Dictionary<string, Slot>
                    {
                        ["item"] = new() { Name = "eggs" }
                    }
                },
                Timestamp = DateTime.UtcNow
            }
        };

        var result = await _controller.Post(request);

        Assert.IsType<OkObjectResult>(result);
        _mockRepo.Verify(r => r.UpdateAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }

    // ── Unlinked / not-yet-configured accounts (US4) ────────────────────────────

    [Fact]
    public async Task Post_NoAccessToken_ReturnsLinkAccountCardWithoutTouchingAnyRepository()
    {
        var result = await _controller.Post(BuildAddItemRequest("milk", accessToken: null));

        var ok = Assert.IsType<OkObjectResult>(result);
        var response = Assert.IsType<SkillResponse>(ok.Value);
        Assert.IsType<LinkAccountCard>(response.Response.Card);
        _mockRepo.Verify(r => r.AddAsync(It.IsAny<ShoppingItem>()), Times.Never);
        _mockDataFactory.Verify(f => f.CreateShoppingListRepository(It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task Post_UnrecognizedAccessToken_ReturnsLinkAccountCardWithoutTouchingAnyRepository()
    {
        _mockAlexaTokens.Setup(t => t.FindByAccessTokenAsync("unrecognized-token")).ReturnsAsync((AlexaOAuthToken?)null);

        var result = await _controller.Post(BuildAddItemRequest("milk", accessToken: "unrecognized-token"));

        var ok = Assert.IsType<OkObjectResult>(result);
        var response = Assert.IsType<SkillResponse>(ok.Value);
        Assert.IsType<LinkAccountCard>(response.Response.Card);
        _mockDataFactory.Verify(f => f.CreateShoppingListRepository(It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task Post_LinkedAccountWithNoDesignatedList_ReturnsDistinctPromptNotALinkAccountCard()
    {
        const string token = "linked-no-list-token";
        var userAccountId = Guid.NewGuid();
        _mockAlexaTokens.Setup(t => t.FindByAccessTokenAsync(token))
            .ReturnsAsync(new AlexaOAuthToken { Id = Guid.NewGuid(), UserAccountId = userAccountId, AccessTokenExpiresAt = DateTimeOffset.UtcNow.AddHours(1) });
        _mockUserAccounts.Setup(u => u.GetByIdAsync(userAccountId))
            .ReturnsAsync(new UserAccount { Id = userAccountId, DesignatedHouseholdId = null });

        var result = await _controller.Post(BuildAddItemRequest("milk", accessToken: token));

        var ok = Assert.IsType<OkObjectResult>(result);
        var response = Assert.IsType<SkillResponse>(ok.Value);
        Assert.Null(response.Response.Card);
        Assert.IsType<PlainTextOutputSpeech>(response.Response.OutputSpeech);
        _mockDataFactory.Verify(f => f.CreateShoppingListRepository(It.IsAny<Guid>()), Times.Never);
    }

    // ── Which account Alexa is linked to (2026-10-15) ───────────────────────────
    // Alexa keeps one link per Alexa user. When a user re-links the skill under another account,
    // the old account's link must stop reading as "Connected", so the link is tied to the Alexa user.

    private static SkillRequest BuildSkillEvent(Request request, string alexaUserId) => new()
    {
        Context = new Context { System = new AlexaSystem { User = new User { UserId = alexaUserId } } },
        Request = request,
    };

    [Fact]
    public async Task Post_AccountLinkedEvent_TiesTheNewLinkToTheAlexaUser()
    {
        var tokenId = Guid.NewGuid();
        var accountId = Guid.NewGuid();
        _mockAlexaTokens.Setup(t => t.FindByAccessTokenAsync("new-link-token"))
            .ReturnsAsync(new AlexaOAuthToken { Id = tokenId, UserAccountId = accountId, AccessTokenExpiresAt = DateTimeOffset.UtcNow.AddHours(1) });

        var result = await _controller.Post(BuildSkillEvent(new AccountLinkSkillEventRequest
        {
            Type = "AlexaSkillEvent.SkillAccountLinked",
            Body = new AccountLinkSkillEventDetail { AccessToken = "new-link-token" },
        }, "amzn1.ask.account.U1"));

        Assert.IsType<OkObjectResult>(result);
        _mockAlexaTokens.Verify(t => t.BindAlexaUserAsync(tokenId, accountId, "amzn1.ask.account.U1"), Times.Once);
        _mockDataFactory.Verify(f => f.CreateShoppingListRepository(It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task Post_SkillDisabledEvent_RevokesThatAlexaUsersLink()
    {
        var result = await _controller.Post(BuildSkillEvent(new SkillEnablementSkillEventRequest
        {
            Type = "AlexaSkillEvent.SkillDisabled",
        }, "amzn1.ask.account.U1"));

        Assert.IsType<OkObjectResult>(result);
        _mockAlexaTokens.Verify(t => t.RevokeForAlexaUserAsync("amzn1.ask.account.U1"), Times.Once);
    }

    [Fact]
    public async Task Post_IntentFromALinkNotYetTiedToThisAlexaUser_TiesIt_AndNotAgainOnceTied()
    {
        var tokenId = Guid.NewGuid();
        var accountId = Guid.NewGuid();
        var token = new AlexaOAuthToken { Id = tokenId, UserAccountId = accountId, AccessTokenExpiresAt = DateTimeOffset.UtcNow.AddHours(1) };
        _mockAlexaTokens.Setup(t => t.FindByAccessTokenAsync("tie-token")).ReturnsAsync(token);
        _mockUserAccounts.Setup(u => u.GetByIdAsync(accountId)).ReturnsAsync(new UserAccount { Id = accountId });
        var request = BuildRequestWithNoSlots("ListQueryIntent", accessToken: "tie-token");
        request.Session.User.UserId = "amzn1.ask.account.U1";

        await _controller.Post(request);
        token.AlexaUserId = "amzn1.ask.account.U1";
        await _controller.Post(request);

        _mockAlexaTokens.Verify(t => t.BindAlexaUserAsync(tokenId, accountId, "amzn1.ask.account.U1"), Times.Once);
    }

    // ── Cross-household isolation (US3) ─────────────────────────────────────────

    [Fact]
    public async Task Post_TwoDifferentLinkedTokens_ResolveToTheirOwnDistinctHouseholds()
    {
        const string secondToken = "second-valid-access-token";
        var secondHouseholdId = Guid.NewGuid();
        var secondRepo = new Mock<IShoppingListRepository>();
        var secondUserAccountId = Guid.NewGuid();
        _mockAlexaTokens.Setup(t => t.FindByAccessTokenAsync(secondToken))
            .ReturnsAsync(new AlexaOAuthToken { Id = Guid.NewGuid(), UserAccountId = secondUserAccountId, AccessTokenExpiresAt = DateTimeOffset.UtcNow.AddHours(1) });
        _mockUserAccounts.Setup(u => u.GetByIdAsync(secondUserAccountId))
            .ReturnsAsync(new UserAccount { Id = secondUserAccountId, DesignatedHouseholdId = secondHouseholdId });
        _mockDataFactory.Setup(f => f.CreateShoppingListRepository(secondHouseholdId)).Returns(secondRepo.Object);

        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);
        secondRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);

        await _controller.Post(BuildAddItemRequest("milk", accessToken: ValidAccessToken));
        await _controller.Post(BuildAddItemRequest("eggs", accessToken: secondToken));

        _mockRepo.Verify(r => r.AddAsync(It.Is<ShoppingItem>(i => i.Name == "Milk")), Times.Once);
        _mockRepo.Verify(r => r.AddAsync(It.Is<ShoppingItem>(i => i.Name == "Eggs")), Times.Never);
        secondRepo.Verify(r => r.AddAsync(It.Is<ShoppingItem>(i => i.Name == "Eggs")), Times.Once);
        secondRepo.Verify(r => r.AddAsync(It.Is<ShoppingItem>(i => i.Name == "Milk")), Times.Never);
    }

    // ── List Query (US3) ─────────────────────────────────────────────────────

    [Fact]
    public async Task Post_ListQueryIntent_ItemsOnList_ReadsBackNamesAndQuantities()
    {
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([
            new ShoppingItem { Id = Guid.NewGuid(), Name = "milk", Quantity = 2m, CategoryId = Guid.NewGuid() },
            new ShoppingItem { Id = Guid.NewGuid(), Name = "eggs", CategoryId = Guid.NewGuid() }
        ]);

        var result = await _controller.Post(BuildRequestWithNoSlots("ListQueryIntent"));

        Assert.Equal("On your list: 2 Milk, Eggs.", GetSpeechText(result));
    }

    [Fact]
    public async Task Post_ListQueryIntent_EmptyList_SpeaksEmptyMessage()
    {
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync([]);

        var result = await _controller.Post(BuildRequestWithNoSlots("ListQueryIntent"));

        Assert.Equal("Your shopping list is empty.", GetSpeechText(result));
    }

    [Fact]
    public async Task Post_ListQueryIntent_MoreThanTenItems_CapsAndAppendsAndNMore()
    {
        var items = Enumerable.Range(1, 13)
            .Select(n => new ShoppingItem { Id = Guid.NewGuid(), Name = $"item{n}", CategoryId = Guid.NewGuid() })
            .ToList();
        _mockRepo.Setup(r => r.GetAllAsync()).ReturnsAsync(items);

        var result = await _controller.Post(BuildRequestWithNoSlots("ListQueryIntent"));

        var speech = GetSpeechText(result);
        Assert.StartsWith("On your list: Item1, Item2, Item3, Item4, Item5, Item6, Item7, Item8, Item9, Item10", speech);
        Assert.EndsWith("...and 3 more.", speech);
    }

    [Fact]
    public async Task Post_ListQueryIntent_NoDesignatedList_DoesNotTouchAnyRepository()
    {
        const string token = "linked-no-list-token-query";
        var userAccountId = Guid.NewGuid();
        _mockAlexaTokens.Setup(t => t.FindByAccessTokenAsync(token))
            .ReturnsAsync(new AlexaOAuthToken { Id = Guid.NewGuid(), UserAccountId = userAccountId, AccessTokenExpiresAt = DateTimeOffset.UtcNow.AddHours(1) });
        _mockUserAccounts.Setup(u => u.GetByIdAsync(userAccountId))
            .ReturnsAsync(new UserAccount { Id = userAccountId, DesignatedHouseholdId = null });

        var result = await _controller.Post(BuildRequestWithNoSlots("ListQueryIntent", accessToken: token));

        Assert.IsType<OkObjectResult>(result);
        _mockDataFactory.Verify(f => f.CreateShoppingListRepository(It.IsAny<Guid>()), Times.Never);
    }
}
