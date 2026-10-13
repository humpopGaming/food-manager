using FoodManager.Api.Services;
using Microsoft.Extensions.Logging;
using Xunit;

namespace FoodManager.Api.Tests;

public sealed class StartupChecksTests
{
    private sealed class LevelLogger : ILogger<StartupChecksTests>
    {
        public List<(LogLevel Level, string Message)> Entries { get; } = [];
        public IDisposable? BeginScope<TState>(TState state) where TState : notnull => null;
        public bool IsEnabled(LogLevel logLevel) => true;
        public void Log<TState>(LogLevel logLevel, EventId eventId, TState state, Exception? exception, Func<TState, Exception?, string> formatter) =>
            Entries.Add((logLevel, formatter(state, exception)));
    }

    [Fact]
    public void MissingHmacKeyOutsideDevelopment_IsLoggedCritical_InTheShapeTheServerErrorAlarmMatches()
    {
        var logger = new LevelLogger();

        var logged = StartupChecks.LogMissingLinkingKey(logger, new EmailCodeOptions { HmacKey = null }, isDevelopment: false);

        Assert.True(logged);
        var entry = Assert.Single(logger.Entries);
        Assert.Equal(LogLevel.Critical, entry.Level);
        Assert.Contains("logged-event", entry.Message);
        Assert.Contains("origin=server", entry.Message);
        Assert.DoesNotContain("origin=client", entry.Message);
        Assert.Contains("EmailCode:HmacKey", entry.Message);
    }

    [Fact]
    public void AnEmptyKeyOutsideDevelopment_IsAlsoLogged()
    {
        var logger = new LevelLogger();

        Assert.True(StartupChecks.LogMissingLinkingKey(logger, new EmailCodeOptions { HmacKey = "" }, isDevelopment: false));
    }

    [Fact]
    public void NothingIsLogged_WhenTheKeyIsPresent()
    {
        var logger = new LevelLogger();

        Assert.False(StartupChecks.LogMissingLinkingKey(logger, new EmailCodeOptions { HmacKey = "a-key" }, isDevelopment: false));
        Assert.Empty(logger.Entries);
    }

    [Fact]
    public void NothingIsLogged_InDevelopment()
    {
        var logger = new LevelLogger();

        Assert.False(StartupChecks.LogMissingLinkingKey(logger, new EmailCodeOptions { HmacKey = null }, isDevelopment: true));
        Assert.Empty(logger.Entries);
    }
}
