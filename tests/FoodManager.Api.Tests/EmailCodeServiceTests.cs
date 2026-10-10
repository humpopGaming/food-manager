using FoodManager.Api.Services;
using Microsoft.Extensions.Logging;
using Xunit;

namespace FoodManager.Api.Tests;

internal sealed class FakeClock : TimeProvider
{
    private DateTimeOffset _now = new(2026, 10, 10, 10, 0, 0, TimeSpan.Zero);
    public override DateTimeOffset GetUtcNow() => _now;
    public void Advance(TimeSpan by) => _now += by;
}

internal sealed class CapturingSender : IEmailCodeSender
{
    public List<(string To, string Code)> Sent { get; } = [];
    public bool Fail { get; set; }

    public Task SendAsync(string toAddress, string code, CancellationToken cancellationToken = default)
    {
        if (Fail) throw new InvalidOperationException("simulated send failure");
        Sent.Add((toAddress, code));
        return Task.CompletedTask;
    }
}

internal sealed class CapturingLogger<T> : ILogger<T>
{
    public List<string> Messages { get; } = [];
    public IDisposable? BeginScope<TState>(TState state) where TState : notnull => null;
    public bool IsEnabled(LogLevel logLevel) => true;
    public void Log<TState>(LogLevel logLevel, EventId eventId, TState state, Exception? exception, Func<TState, Exception?, string> formatter)
    {
        Messages.Add(formatter(state, exception));
        if (exception is not null) Messages.Add(exception.ToString());
    }
}

public sealed class EmailCodeServiceTests : IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-ecs-{Guid.NewGuid()}.db");
    private readonly FakeClock _clock = new();
    private readonly CapturingSender _sender = new();
    private readonly CapturingLogger<EmailCodeService> _logger = new();
    private readonly SqliteEmailCodeRepository _repo;
    private readonly EmailCodeService _sut;

    public EmailCodeServiceTests()
    {
        _repo = new SqliteEmailCodeRepository(_dbPath);
        _sut = new EmailCodeService(_repo, _sender, new EmailCodeOptions { HmacKey = "test-hmac-key" }, _clock, _logger);
    }

    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }

    private const string Ip = "203.0.113.7";

    [Fact]
    public async Task Start_SendsASixDigitCode_ToTheNormalisedAddress()
    {
        var result = await _sut.StartAsync(" Alice@Example.COM ", "req-1", Ip);

        Assert.Equal(StartOutcome.Sent, result.Outcome);
        var sent = Assert.Single(_sender.Sent);
        Assert.Equal("alice@example.com", sent.To);
        Assert.Matches(@"^\d{6}$", sent.Code);
    }

    [Fact]
    public async Task Start_StoresOnlyAnHmacOfTheCode()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);

        var state = await _repo.GetAsync(Hash("a@example.com"));
        Assert.NotNull(state);
        Assert.DoesNotContain(_sender.Sent[0].Code, state!.CodeHmac);
        Assert.Equal(_clock.GetUtcNow().AddMinutes(10), state.ExpiresAt);
    }

    [Theory]
    [InlineData("")]
    [InlineData("not-an-address")]
    [InlineData("a@b")]
    [InlineData("two@@example.com")]
    public async Task Start_MalformedAddress_IsInvalidAndSendsNothing(string address)
    {
        var result = await _sut.StartAsync(address, "req-1", Ip);

        Assert.Equal(StartOutcome.InvalidAddress, result.Outcome);
        Assert.Empty(_sender.Sent);
    }

    [Fact]
    public async Task Start_SameRequestIdWithinExpiry_SendsNothingMore()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        _clock.Advance(TimeSpan.FromSeconds(90));

        var again = await _sut.StartAsync("a@example.com", "req-1", Ip);

        Assert.Equal(StartOutcome.AlreadySent, again.Outcome);
        Assert.Single(_sender.Sent);
    }

    [Fact]
    public async Task Start_DifferentRequestIdWithinCooldown_IsRateLimitedWithRetryAfter()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        _clock.Advance(TimeSpan.FromSeconds(20));

        var second = await _sut.StartAsync("a@example.com", "req-2", Ip);

        Assert.Equal(StartOutcome.RateLimited, second.Outcome);
        Assert.Equal(40, second.RetryAfterSeconds);
        Assert.Single(_sender.Sent);
    }

    [Fact]
    public async Task Start_AfterCooldown_SendsANewCodeAndOldOneStopsWorking()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var first = _sender.Sent[0].Code;
        _clock.Advance(TimeSpan.FromSeconds(61));

        var second = await _sut.StartAsync("a@example.com", "req-2", Ip);

        Assert.Equal(StartOutcome.Sent, second.Outcome);
        Assert.Equal(2, _sender.Sent.Count);
        if (_sender.Sent[1].Code != first)
            Assert.Equal(VerifyOutcome.Mismatch, (await _sut.VerifyAsync("a@example.com", first)).Outcome);
    }

    [Fact]
    public async Task Start_SixthSendForOneAddressInAnHour_IsRateLimited()
    {
        for (var i = 0; i < 5; i++)
        {
            Assert.Equal(StartOutcome.Sent, (await _sut.StartAsync("a@example.com", $"req-{i}", Ip)).Outcome);
            _clock.Advance(TimeSpan.FromSeconds(61));
        }

        var sixth = await _sut.StartAsync("a@example.com", "req-6", Ip);

        Assert.Equal(StartOutcome.RateLimited, sixth.Outcome);
        Assert.InRange(sixth.RetryAfterSeconds, 1, 3600);
        Assert.Equal(5, _sender.Sent.Count);
    }

    [Fact]
    public async Task Start_TwentyFirstSendFromOneIpInAnHour_IsRateLimited()
    {
        for (var i = 0; i < 20; i++)
            Assert.Equal(StartOutcome.Sent, (await _sut.StartAsync($"user{i}@example.com", "r", Ip)).Outcome);

        var next = await _sut.StartAsync("user21@example.com", "r", Ip);
        var otherIp = await _sut.StartAsync("user22@example.com", "r", "198.51.100.1");

        Assert.Equal(StartOutcome.RateLimited, next.Outcome);
        Assert.Equal(StartOutcome.Sent, otherIp.Outcome);
    }

    [Fact]
    public async Task Start_WhenSendFails_DropsTheCodeAndRethrows()
    {
        _sender.Fail = true;

        await Assert.ThrowsAsync<InvalidOperationException>(() => _sut.StartAsync("a@example.com", "req-1", Ip));

        Assert.Null(await _repo.GetAsync(Hash("a@example.com")));
    }

    [Fact]
    public async Task Verify_RightCode_SucceedsOnce_ThenIsExpired()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var code = _sender.Sent[0].Code;

        var first = await _sut.VerifyAsync("A@Example.com", code);
        var second = await _sut.VerifyAsync("a@example.com", code);

        Assert.Equal(VerifyOutcome.Success, first.Outcome);
        Assert.Equal(VerifyOutcome.Expired, second.Outcome);
    }

    [Fact]
    public async Task Verify_WrongCode_ReportsAttemptsLeft_ThenDiesAfterFive()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var right = _sender.Sent[0].Code;
        var wrong = right == "000000" ? "111111" : "000000";

        for (var left = 4; left >= 0; left--)
        {
            var miss = await _sut.VerifyAsync("a@example.com", wrong);
            Assert.Equal(VerifyOutcome.Mismatch, miss.Outcome);
            Assert.Equal(left, miss.AttemptsLeft);
        }

        Assert.Equal(VerifyOutcome.Expired, (await _sut.VerifyAsync("a@example.com", right)).Outcome);
    }

    [Fact]
    public async Task Verify_AfterTenMinutes_IsExpired()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var code = _sender.Sent[0].Code;
        _clock.Advance(TimeSpan.FromMinutes(10) + TimeSpan.FromSeconds(1));

        Assert.Equal(VerifyOutcome.Expired, (await _sut.VerifyAsync("a@example.com", code)).Outcome);
    }

    [Fact]
    public async Task Verify_NoCodeForAddress_IsExpired()
    {
        Assert.Equal(VerifyOutcome.Expired, (await _sut.VerifyAsync("nobody@example.com", "123456")).Outcome);
    }

    [Fact]
    public async Task Verify_NonDigitInput_IsAMismatch()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);

        Assert.Equal(VerifyOutcome.Mismatch, (await _sut.VerifyAsync("a@example.com", "abcdef")).Outcome);
    }

    [Fact]
    public async Task WithoutAnHmacKey_BothOperationsReportUnavailable_AndSendNothing()
    {
        var unconfigured = new EmailCodeService(_repo, _sender, new EmailCodeOptions(), _clock, _logger);

        Assert.Equal(StartOutcome.Unavailable, (await unconfigured.StartAsync("a@example.com", "r", Ip)).Outcome);
        Assert.Equal(VerifyOutcome.Unavailable, (await unconfigured.VerifyAsync("a@example.com", "123456")).Outcome);
        Assert.Empty(_sender.Sent);
    }

    [Fact]
    public async Task NoAddressOrCodeAppearsInAnyLogMessage()
    {
        await _sut.StartAsync("secret.person@example.com", "req-1", Ip);
        var code = _sender.Sent[0].Code;
        await _sut.VerifyAsync("secret.person@example.com", "000000" == code ? "111111" : "000000");
        await _sut.VerifyAsync("secret.person@example.com", code);
        _sender.Fail = true;
        _clock.Advance(TimeSpan.FromMinutes(2));
        await Assert.ThrowsAsync<InvalidOperationException>(() => _sut.StartAsync("secret.person@example.com", "req-2", Ip));

        Assert.NotEmpty(_logger.Messages);
        Assert.All(_logger.Messages, m =>
        {
            Assert.DoesNotContain("secret.person", m, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("example.com", m, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain(code, m);
            Assert.DoesNotContain(Ip, m);
        });
    }

    private static string Hash(string email) => FoodManager.Shared.Models.SignInMethod.SubjectForEmail(email);
}
