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

/// <summary>
/// "Alexa, open food manager" keeps listening and adds one Item per answer until the user
/// says they are done (open-testing feedback 2026-12-15: the full phrase per Item was a
/// mouthful). A one-shot "Alexa, tell food manager bread" still ends straight away.
/// </summary>
public class AlexaListeningSessionTests
{
    private const string ValidAccessToken = "valid-access-token";

    private readonly Mock<IHouseholdShoppingDataFactory> _mockDataFactory = new();
    private readonly Mock<IUserAccountRepository> _mockUserAccounts = new();
    private readonly Mock<IAlexaOAuthTokenRepository> _mockAlexaTokens = new();
    private readonly Mock<IShoppingListRepository> _mockRepo = new();
    private readonly AlexaController _controller;
    private Guid? _designatedHouseholdId = Guid.NewGuid();

    public AlexaListeningSessionTests()
    {
        var userAccountId = Guid.NewGuid();
        _mockAlexaTokens.Setup(t => t.FindByAccessTokenAsync(ValidAccessToken))
            .ReturnsAsync(new AlexaOAuthToken { Id = Guid.NewGuid(), UserAccountId = userAccountId, AccessTokenExpiresAt = DateTimeOffset.UtcNow.AddHours(1) });
        _mockUserAccounts.Setup(u => u.GetByIdAsync(userAccountId))
            .ReturnsAsync(() => new UserAccount { Id = userAccountId, DesignatedHouseholdId = _designatedHouseholdId });
        _mockDataFactory.Setup(f => f.CreateShoppingListRepository(It.IsAny<Guid>())).Returns(_mockRepo.Object);
        _mockRepo.Setup(r => r.AddAsync(It.IsAny<ShoppingItem>())).ReturnsAsync((ShoppingItem i) => i);

        _controller = new AlexaController(_mockDataFactory.Object, _mockUserAccounts.Object, _mockAlexaTokens.Object);
    }

    private static Session BuildSession(string? accessToken, bool listening) => new()
    {
        User = new User { AccessToken = accessToken },
        New = !listening,
        Attributes = listening ? new Dictionary<string, object> { ["listening"] = true } : new Dictionary<string, object>()
    };

    private static SkillRequest Launch(string? accessToken = ValidAccessToken) => new()
    {
        Session = BuildSession(accessToken, listening: false),
        Request = new LaunchRequest { Timestamp = DateTime.UtcNow }
    };

    private static SkillRequest Intent(string name, bool listening, string? item = null) => new()
    {
        Session = BuildSession(ValidAccessToken, listening),
        Request = new IntentRequest
        {
            Timestamp = DateTime.UtcNow,
            Intent = new Intent
            {
                Name = name,
                Slots = item is null
                    ? new Dictionary<string, Slot>()
                    : new Dictionary<string, Slot> { ["item"] = new() { Name = "item", Value = item } }
            }
        }
    };

    private static SkillResponse Response(IActionResult result) =>
        Assert.IsType<SkillResponse>(Assert.IsType<OkObjectResult>(result).Value);

    private static string Speech(SkillResponse response) =>
        Assert.IsType<PlainTextOutputSpeech>(response.Response.OutputSpeech).Text;

    private static bool IsListening(SkillResponse response) =>
        response.SessionAttributes is not null
        && response.SessionAttributes.TryGetValue("listening", out var value)
        && value is true;

    [Fact]
    public async Task Launch_AsksWhatToAdd_AndKeepsListening()
    {
        var response = Response(await _controller.Post(Launch()));

        Assert.Equal("What shall I add?", Speech(response));
        Assert.False(response.Response.ShouldEndSession);
        Assert.NotNull(response.Response.Reprompt);
        Assert.True(IsListening(response));
        _mockRepo.Verify(r => r.AddAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }

    [Fact]
    public async Task Launch_Unlinked_AsksToLinkAndEnds()
    {
        var response = Response(await _controller.Post(Launch(accessToken: null)));

        Assert.Contains("link", Speech(response), StringComparison.OrdinalIgnoreCase);
        Assert.NotEqual(false, response.Response.ShouldEndSession);
        Assert.False(IsListening(response));
    }

    [Fact]
    public async Task Launch_LinkedWithNoVoiceList_SaysSoAndEnds()
    {
        _designatedHouseholdId = null;

        var response = Response(await _controller.Post(Launch()));

        Assert.Contains("voice list", Speech(response));
        Assert.NotEqual(false, response.Response.ShouldEndSession);
    }

    [Fact]
    public async Task AddItem_WhileListening_AddsAndAsksForMore()
    {
        var response = Response(await _controller.Post(Intent("AddItemIntent", listening: true, item: "bread")));

        Assert.Equal("Added bread. Anything else?", Speech(response));
        Assert.False(response.Response.ShouldEndSession);
        Assert.NotNull(response.Response.Reprompt);
        Assert.True(IsListening(response));
        _mockRepo.Verify(r => r.AddAsync(It.Is<ShoppingItem>(i => i.Source == ItemSource.Voice)), Times.Once);
    }

    [Fact]
    public async Task AddItem_OneShot_AddsAndEnds()
    {
        var response = Response(await _controller.Post(Intent("AddItemIntent", listening: false, item: "bread")));

        Assert.Equal("Added bread.", Speech(response));
        Assert.True(response.Response.ShouldEndSession);
    }

    [Fact]
    public async Task AddItem_WhileListening_NothingHeard_AsksAgainWithoutAdding()
    {
        var response = Response(await _controller.Post(Intent("AddItemIntent", listening: true)));

        Assert.False(response.Response.ShouldEndSession);
        Assert.True(IsListening(response));
        _mockRepo.Verify(r => r.AddAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }

    [Theory]
    [InlineData("all")]
    [InlineData("that's all")]
    [InlineData("That's it")]
    [InlineData("nothing")]
    [InlineData("nothing else")]
    [InlineData("done")]
    [InlineData("no")]
    public async Task DoneWordHeardAsAnItem_WhileListening_EndsWithoutAdding(string heard)
    {
        // Found on the dev skill 2026-12-15: with bare "{item}" samples, Alexa sometimes resolves
        // "that's all" to AddItemIntent with item "all" rather than to AMAZON.NoIntent.
        var response = Response(await _controller.Post(Intent("AddItemIntent", listening: true, item: heard)));

        Assert.Equal("Okay, your list is updated.", Speech(response));
        Assert.True(response.Response.ShouldEndSession);
        _mockRepo.Verify(r => r.AddAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }

    [Theory]
    [InlineData("AMAZON.NoIntent")]
    [InlineData("AMAZON.StopIntent")]
    [InlineData("AMAZON.CancelIntent")]
    public async Task Done_WhileListening_ConfirmsAndEnds(string intent)
    {
        var response = Response(await _controller.Post(Intent(intent, listening: true)));

        Assert.Equal("Okay, your list is updated.", Speech(response));
        Assert.True(response.Response.ShouldEndSession);
        _mockRepo.Verify(r => r.AddAsync(It.IsAny<ShoppingItem>()), Times.Never);
    }

    [Theory]
    [InlineData("AMAZON.StopIntent")]
    [InlineData("AMAZON.CancelIntent")]
    public async Task StopOrCancel_OutsideASession_EndsWithoutAnError(string intent)
    {
        var response = Response(await _controller.Post(Intent(intent, listening: false)));

        Assert.Equal("Okay.", Speech(response));
        Assert.True(response.Response.ShouldEndSession);
    }

    [Fact]
    public async Task Yes_WhileListening_AsksWhatToAdd()
    {
        var response = Response(await _controller.Post(Intent("AMAZON.YesIntent", listening: true)));

        Assert.Equal("What would you like to add?", Speech(response));
        Assert.False(response.Response.ShouldEndSession);
        Assert.True(IsListening(response));
    }

    [Fact]
    public async Task Fallback_WhileListening_AsksAgain()
    {
        var response = Response(await _controller.Post(Intent("AMAZON.FallbackIntent", listening: true)));

        // Words the skill doesn't know only come through reliably after "add" (dev skill, 2026-12-15).
        Assert.Equal("Sorry, I didn't catch that. Try saying add, then the item.", Speech(response));
        Assert.False(response.Response.ShouldEndSession);
        Assert.True(IsListening(response));
    }

    [Fact]
    public async Task Fallback_OneShot_TeachesTheAddPhrase()
    {
        var response = Response(await _controller.Post(Intent("AMAZON.FallbackIntent", listening: false)));

        Assert.Equal("Sorry, I didn't catch that. Try saying: tell food manager to add, then the item.", Speech(response));
        Assert.True(response.Response.ShouldEndSession);
    }

    [Fact]
    public async Task AddItem_WhileListening_UnknownWordCameThroughBlank_TeachesTheAddPhrase()
    {
        var response = Response(await _controller.Post(Intent("AddItemIntent", listening: true)));

        Assert.Equal("Sorry, I didn't catch that. Try saying add, then the item.", Speech(response));
    }

    [Fact]
    public async Task Help_ExplainsTheShortPhrases_AndKeepsListening()
    {
        var response = Response(await _controller.Post(Intent("AMAZON.HelpIntent", listening: false)));

        Assert.Contains("tell food manager bread", Speech(response));
        Assert.False(response.Response.ShouldEndSession);
        Assert.True(IsListening(response));
    }

    [Fact]
    public async Task SessionEnded_ReturnsNoSpeech()
    {
        var request = new SkillRequest
        {
            Session = BuildSession(ValidAccessToken, listening: true),
            Request = new SessionEndedRequest { Timestamp = DateTime.UtcNow, Reason = Reason.UserInitiated }
        };

        var response = Response(await _controller.Post(request));

        Assert.Null(response.Response.OutputSpeech);
    }
}
