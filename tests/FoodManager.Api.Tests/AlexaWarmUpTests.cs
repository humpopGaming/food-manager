extern alias alexa;
using alexa::FoodManager.AlexaLambda;
using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Issue #169: the warm-up run while the Alexa Lambda starts.</summary>
public class AlexaWarmUpTests
{
    private readonly Mock<IHouseholdShoppingDataFactory> _data = new(MockBehavior.Strict);
    private readonly Mock<IUserAccountRepository> _accounts = new(MockBehavior.Strict);
    private readonly Mock<IAlexaOAuthTokenRepository> _tokens = new(MockBehavior.Strict);
    private readonly List<string> _log = [];

    private AlexaController Controller() => new(_data.Object, _accounts.Object, _tokens.Object);

    private Task WarmUp(TimeSpan? budget = null) =>
        AlexaWarmUp.RunAsync(Controller(), budget ?? TimeSpan.FromSeconds(30), _log.Add);

    [Fact]
    public async Task Reaches_the_token_lookup_and_changes_nothing()
    {
        // Strict mocks: anything beyond this one read would throw and be logged.
        _tokens.Setup(t => t.FindByAccessTokenAsync(AlexaWarmUp.AccessToken))
            .ReturnsAsync((AlexaOAuthToken?)null);

        await WarmUp();

        _tokens.Verify(t => t.FindByAccessTokenAsync(AlexaWarmUp.AccessToken), Times.Once);
        Assert.Empty(_log);
    }

    [Fact]
    public async Task A_failure_is_logged_and_does_not_stop_the_Lambda_starting()
    {
        _tokens.Setup(t => t.FindByAccessTokenAsync(It.IsAny<string>()))
            .ThrowsAsync(new InvalidOperationException("no table"));

        await WarmUp();

        Assert.Contains("InvalidOperationException", Assert.Single(_log));
    }

    [Fact]
    public async Task A_slow_store_is_abandoned_after_the_budget()
    {
        _tokens.Setup(t => t.FindByAccessTokenAsync(It.IsAny<string>()))
            .Returns(new TaskCompletionSource<AlexaOAuthToken?>().Task);

        await WarmUp(TimeSpan.FromMilliseconds(50)).WaitAsync(TimeSpan.FromSeconds(30));

        Assert.Contains("gave up", Assert.Single(_log));
    }
}
