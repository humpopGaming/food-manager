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
    public async Task Start_ResendAfterCooldownWhileTheCodeIsLive_SendsTheSameCode_SoNobodyCanInvalidateIt()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var first = _sender.Sent[0].Code;
        _clock.Advance(TimeSpan.FromSeconds(61));

        var second = await _sut.StartAsync("a@example.com", "req-2", "198.51.100.9"); // e.g. someone else asking

        Assert.Equal(StartOutcome.Sent, second.Outcome);
        Assert.Equal(2, _sender.Sent.Count);
        Assert.Equal(first, _sender.Sent[1].Code);
        Assert.Equal(VerifyOutcome.Success, (await _sut.VerifyAsync("a@example.com", first)).Outcome);
    }

    [Fact]
    public async Task Start_Resend_DoesNotResetTheAttemptCounter()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var right = _sender.Sent[0].Code;
        var wrong = right == "000000" ? "111111" : "000000";
        for (var i = 0; i < 3; i++) await _sut.VerifyAsync("a@example.com", wrong);
        _clock.Advance(TimeSpan.FromSeconds(61));

        await _sut.StartAsync("a@example.com", "req-2", Ip);

        var state = (await _repo.GetAsync(Hash("a@example.com")))!;
        Assert.Equal(3, state.Attempts);
        Assert.Equal(1, (await _sut.VerifyAsync("a@example.com", wrong)).AttemptsLeft);
    }

    [Fact]
    public async Task Start_Resend_RefreshesTheExpiry_SoTheNewEmailIsNotAboutToExpire()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var code = _sender.Sent[0].Code;
        _clock.Advance(TimeSpan.FromMinutes(9)); // 1 minute left on the original

        await _sut.StartAsync("a@example.com", "req-2", Ip);

        var state = (await _repo.GetAsync(Hash("a@example.com")))!;
        Assert.Equal(_clock.GetUtcNow().AddMinutes(10), state.ExpiresAt);
        Assert.Equal(code, _sender.Sent[1].Code); // still the same code
        _clock.Advance(TimeSpan.FromMinutes(5)); // past the original expiry
        Assert.Equal(VerifyOutcome.Success, (await _sut.VerifyAsync("a@example.com", code)).Outcome);
    }

    [Fact]
    public async Task Start_RepeatedResends_NeverKeepOneCodeAliveBeyondTwiceTheLifetimeFromWhenItWasIssued()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var issued = _clock.GetUtcNow();
        var code = _sender.Sent[0].Code;
        _clock.Advance(TimeSpan.FromMinutes(9));
        await _sut.StartAsync("a@example.com", "req-2", Ip);
        Assert.Equal(_clock.GetUtcNow().AddMinutes(10), (await _repo.GetAsync(Hash("a@example.com")))!.ExpiresAt); // extended (19 min)

        _clock.Advance(TimeSpan.FromMinutes(9));
        await _sut.StartAsync("a@example.com", "req-3", Ip);

        var state = (await _repo.GetAsync(Hash("a@example.com")))!;
        Assert.Equal(issued.AddMinutes(20), state.ExpiresAt); // capped: not 18 + 10 = 28
        Assert.Equal(issued, state.IssuedAt);
        Assert.Equal(code, _sender.Sent[2].Code);

        _clock.Advance(TimeSpan.FromMinutes(3)); // 21 minutes after issue
        Assert.Equal(VerifyOutcome.Expired, (await _sut.VerifyAsync("a@example.com", code)).Outcome);
    }

    [Fact]
    public async Task Start_AResendOfALegacyCodeWithNoIssueTime_DoesNotExtendIt()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var state = (await _repo.GetAsync(Hash("a@example.com")))!;
        var issued = state.ExpiresAt.AddMinutes(-10);
        state.IssuedAt = default; // issued before IssuedAt existed
        await _repo.SaveAsync(state);
        _clock.Advance(TimeSpan.FromMinutes(9));
        await _sut.StartAsync("a@example.com", "req-2", Ip);

        Assert.Equal(issued.AddMinutes(10), (await _repo.GetAsync(Hash("a@example.com")))!.ExpiresAt);
    }

    [Fact]
    public async Task Start_ASendThatFailsOnAResend_ReturnsTheQuotaItTook()
    {
        // Address quota 5: four ordinary sends, then a resend whose email fails, then one more must still fit.
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        for (var i = 2; i <= 4; i++)
        {
            _clock.Advance(TimeSpan.FromSeconds(61));
            await _sut.StartAsync("a@example.com", $"req-{i}", Ip);
        }
        _clock.Advance(TimeSpan.FromSeconds(61));
        _sender.Fail = true;
        await Assert.ThrowsAsync<InvalidOperationException>(() => _sut.StartAsync("a@example.com", "req-5", Ip));
        _clock.Advance(TimeSpan.FromSeconds(61));
        await Assert.ThrowsAsync<InvalidOperationException>(() => _sut.StartAsync("a@example.com", "req-6", Ip));
        _clock.Advance(TimeSpan.FromSeconds(61));
        _sender.Fail = false;

        // Two failed sends took no quota, so the fifth (and last) send of the hour still goes through.
        Assert.Equal(StartOutcome.Sent, (await _sut.StartAsync("a@example.com", "req-7", Ip)).Outcome);
    }

    [Fact]
    public async Task Start_ASendThatFailsOnAFirstSend_ReturnsTheQuotaItTook()
    {
        _sender.Fail = true;
        for (var i = 0; i < 8; i++)
        {
            await Assert.ThrowsAsync<InvalidOperationException>(() => _sut.StartAsync("a@example.com", $"r{i}", Ip));
            _clock.Advance(TimeSpan.FromSeconds(61));
        }
        _sender.Fail = false;

        Assert.Equal(StartOutcome.Sent, (await _sut.StartAsync("a@example.com", "ok", Ip)).Outcome);
    }

    [Fact]
    public async Task Start_AfterTheCodeExpired_IssuesANewCode()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var first = _sender.Sent[0].Code;
        _clock.Advance(TimeSpan.FromMinutes(11));

        var second = await _sut.StartAsync("a@example.com", "req-2", Ip);

        Assert.Equal(StartOutcome.Sent, second.Outcome);
        Assert.Equal(VerifyOutcome.Success, (await _sut.VerifyAsync("a@example.com", _sender.Sent[1].Code)).Outcome);
        Assert.NotNull(first);
    }

    [Fact]
    public async Task Start_AfterTheAttemptsWereUsedUp_IssuesANewCode()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var wrong = _sender.Sent[0].Code == "000000" ? "111111" : "000000";
        for (var i = 0; i < 5; i++) await _sut.VerifyAsync("a@example.com", wrong);
        _clock.Advance(TimeSpan.FromSeconds(61));

        await _sut.StartAsync("a@example.com", "req-2", Ip);

        var state = (await _repo.GetAsync(Hash("a@example.com")))!;
        Assert.Equal(0, state.Attempts);
        Assert.Equal(VerifyOutcome.Success, (await _sut.VerifyAsync("a@example.com", _sender.Sent[1].Code)).Outcome);
    }

    [Fact]
    public async Task Start_ASendThatFailsOnAResend_LeavesTheLiveCodeWorking()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var live = _sender.Sent[0].Code;
        _clock.Advance(TimeSpan.FromSeconds(61));
        _sender.Fail = true;

        await Assert.ThrowsAsync<InvalidOperationException>(() => _sut.StartAsync("a@example.com", "req-2", Ip));

        _sender.Fail = false;
        Assert.Equal(VerifyOutcome.Success, (await _sut.VerifyAsync("a@example.com", live)).Outcome);
    }

    [Fact]
    public async Task Start_RefusedRequests_DoNotUseUpTheAddressOrIpQuota()
    {
        // 5 sends to one address use its whole hourly quota...
        for (var i = 0; i < 5; i++)
        {
            Assert.Equal(StartOutcome.Sent, (await _sut.StartAsync("victim@example.com", $"r{i}", Ip)).Outcome);
            _clock.Advance(TimeSpan.FromSeconds(61));
        }
        // ...then a flood of refused requests for it must not eat into the IP's own quota (20/h).
        for (var i = 0; i < 30; i++)
            Assert.Equal(StartOutcome.RateLimited, (await _sut.StartAsync("victim@example.com", $"f{i}", Ip)).Outcome);

        for (var i = 0; i < 15; i++)
            Assert.Equal(StartOutcome.Sent, (await _sut.StartAsync($"other{i}@example.com", "r", Ip)).Outcome);
    }

    [Fact]
    public async Task Start_ARequestRefusedByTheIpLimit_GivesTheAddressItsSlotBack()
    {
        for (var i = 0; i < 20; i++) await _sut.StartAsync($"user{i}@example.com", "r", Ip);

        Assert.Equal(StartOutcome.RateLimited, (await _sut.StartAsync("target@example.com", "r", Ip)).Outcome);

        // The same address from another IP still has its whole quota of 5.
        for (var i = 0; i < 5; i++)
        {
            Assert.Equal(StartOutcome.Sent, (await _sut.StartAsync("target@example.com", $"q{i}", "198.51.100.2")).Outcome);
            _clock.Advance(TimeSpan.FromSeconds(61));
        }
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
    public async Task Verify_ParallelGuesses_NeverMakeMoreThanFiveAttempts()
    {
        await _sut.StartAsync("a@example.com", "req-1", Ip);
        var right = _sender.Sent[0].Code;
        var wrong = right == "000000" ? "111111" : "000000";

        var results = await Task.WhenAll(Enumerable.Range(0, 25).Select(_ => _sut.VerifyAsync("a@example.com", wrong, Ip)));

        Assert.True(5 == results.Count(r => r.Outcome == VerifyOutcome.Mismatch),
            string.Join(",", results.Select(r => $"{r.Outcome}:{r.AttemptsLeft}")));
        // The rest are refused: by the code's attempt limit, or (the daily wrong-guess budget of 15
        // being shared by the burst) by the address cap. Either way none of them is a sixth guess.
        Assert.Equal(20, results.Count(r => r.Outcome is VerifyOutcome.Expired or VerifyOutcome.RateLimited));
        Assert.Equal(5, (await _repo.GetAsync(Hash("a@example.com")))!.Attempts);
        Assert.Equal(VerifyOutcome.Expired, (await _sut.VerifyAsync("a@example.com", right, Ip)).Outcome);
    }

    [Fact]
    public async Task Verify_PerIpLimit_StopsGuessingAcrossManyAddresses_ButNotAnotherIp()
    {
        for (var i = 0; i < 30; i++)
            Assert.Equal(VerifyOutcome.Expired, (await _sut.VerifyAsync($"nobody{i}@example.com", "123456", Ip)).Outcome);

        var limited = await _sut.VerifyAsync("nobody31@example.com", "123456", Ip);
        var otherIp = await _sut.VerifyAsync("nobody31@example.com", "123456", "198.51.100.3");

        Assert.Equal(VerifyOutcome.RateLimited, limited.Outcome);
        Assert.InRange(limited.RetryAfterSeconds, 1, 3600);
        Assert.Equal(VerifyOutcome.Expired, otherIp.Outcome);
    }

    [Fact]
    public async Task Start_WithNoResolvableIp_SkipsThePerIpLimit_AndWarns_NotOneSharedBucket()
    {
        for (var i = 0; i < 25; i++)
            Assert.Equal(StartOutcome.Sent, (await _sut.StartAsync($"user{i}@example.com", "r", clientIp: null)).Outcome);

        Assert.Contains(_logger.Messages, m => m.Contains("address unknown", StringComparison.OrdinalIgnoreCase));
        // The per-address limit still applies without an IP.
        for (var i = 0; i < 5; i++)
        {
            Assert.Equal(StartOutcome.Sent, (await _sut.StartAsync("same@example.com", $"s{i}", null)).Outcome);
            _clock.Advance(TimeSpan.FromSeconds(61));
        }
        Assert.Equal(StartOutcome.RateLimited, (await _sut.StartAsync("same@example.com", "s9", null)).Outcome);
    }

    [Fact]
    public async Task Verify_WithNoResolvableIp_SkipsThePerIpLimit_AndWarns()
    {
        for (var i = 0; i < 35; i++)
            Assert.Equal(VerifyOutcome.Expired, (await _sut.VerifyAsync($"nobody{i}@example.com", "123456", clientIp: null)).Outcome);

        Assert.Contains(_logger.Messages, m => m.Contains("address unknown", StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public async Task Start_PerIpLimit_CountsAnIPv6Slash64AsOneClient()
    {
        for (var i = 0; i < 20; i++)
            Assert.Equal(StartOutcome.Sent, (await _sut.StartAsync($"user{i}@example.com", "r", $"2001:db8:1:2:{i:x}::{i + 1:x}")).Outcome);

        var sameSlash64 = await _sut.StartAsync("user21@example.com", "r", "2001:db8:1:2:ffff:ffff:ffff:ffff");
        var otherSlash64 = await _sut.StartAsync("user22@example.com", "r", "2001:db8:1:3::1");

        Assert.Equal(StartOutcome.RateLimited, sameSlash64.Outcome);
        Assert.Equal(StartOutcome.Sent, otherSlash64.Outcome);
    }

    [Fact]
    public async Task Verify_PerIpLimit_CountsAnIPv6Slash64AsOneClient()
    {
        for (var i = 0; i < 30; i++)
            await _sut.VerifyAsync($"nobody{i}@example.com", "123456", $"2001:db8:1:2:{i:x}::{i + 1:x}");

        var same = await _sut.VerifyAsync("x@example.com", "123456", "2001:db8:1:2:ffff::1");
        var other = await _sut.VerifyAsync("x@example.com", "123456", "2001:db8:1:9::1");

        Assert.Equal(VerifyOutcome.RateLimited, same.Outcome);
        Assert.Equal(VerifyOutcome.Expired, other.Outcome);
    }

    // ── Per-address cap on wrong guesses (spec 030 review: ~25 guesses/hour was a brute-force budget) ──

    private EmailCodeService WithFailedGuessCap(int cap) => new(
        _repo, _sender, new EmailCodeOptions { HmacKey = "test-hmac-key", MaxFailedVerifiesPerAddressPerDay = cap }, _clock, _logger);

    private static string WrongFor(string right) => right == "000000" ? "111111" : "000000";

    [Fact]
    public async Task Verify_TheDefaultCaps_AreFifteenWrongGuessesPerSourcePerDay_AndFiftyPerAddress()
    {
        Assert.Equal(15, new EmailCodeOptions().MaxFailedVerifiesPerSourcePerDay);
        Assert.Equal(50, new EmailCodeOptions().MaxFailedVerifiesPerAddressPerDay); // the many-IP backstop

        // Three codes' worth of wrong guesses (5 each) use the whole budget...
        for (var round = 0; round < 3; round++)
        {
            await _sut.StartAsync("a@example.com", $"r{round}", Ip);
            var wrong = WrongFor(_sender.Sent[^1].Code);
            for (var i = 0; i < 5; i++) Assert.Equal(VerifyOutcome.Mismatch, (await _sut.VerifyAsync("a@example.com", wrong, Ip)).Outcome);
            _clock.Advance(TimeSpan.FromSeconds(61));
        }
        await _sut.StartAsync("a@example.com", "r9", Ip);

        // ...so even the right code is refused now, and it says when to come back.
        var locked = await _sut.VerifyAsync("a@example.com", _sender.Sent[^1].Code, Ip);

        Assert.Equal(VerifyOutcome.RateLimited, locked.Outcome);
        Assert.InRange(locked.RetryAfterSeconds, 1, 86400);
        Assert.True(locked.Daily, "the caller must be able to say try again tomorrow");
    }

    private EmailCodeService WithCaps(int perSource, int perAddress) => new(
        _repo, _sender,
        new EmailCodeOptions { HmacKey = "test-hmac-key", MaxFailedVerifiesPerSourcePerDay = perSource, MaxFailedVerifiesPerAddressPerDay = perAddress },
        _clock, _logger);

    [Fact]
    public async Task Verify_OneSourceThatSpendsItsWrongGuesses_OnlyLocksItself_NotTheAddressForEveryoneElse()
    {
        var sut = WithCaps(perSource: 3, perAddress: 50);
        await sut.StartAsync("victim@example.com", "r1", Ip);
        var right = _sender.Sent[0].Code;
        var wrong = WrongFor(right);
        await sut.VerifyAsync("victim@example.com", wrong, "198.51.100.66"); // the attacker
        await sut.VerifyAsync("victim@example.com", wrong, "198.51.100.66");
        await sut.VerifyAsync("victim@example.com", wrong, "198.51.100.66");

        var attackerAgain = await sut.VerifyAsync("victim@example.com", right, "198.51.100.66");
        var victim = await sut.VerifyAsync("victim@example.com", right, Ip);

        Assert.Equal(VerifyOutcome.RateLimited, attackerAgain.Outcome);
        Assert.True(attackerAgain.Daily);
        Assert.InRange(attackerAgain.RetryAfterSeconds, 1, 86400);
        Assert.Equal(VerifyOutcome.Success, victim.Outcome);
    }

    [Fact]
    public async Task Verify_TheSourceCap_CountsAnIPv6Slash64AsOneSource()
    {
        var sut = WithCaps(perSource: 2, perAddress: 50);
        await sut.StartAsync("a@example.com", "r1", Ip);
        var right = _sender.Sent[0].Code;
        var wrong = WrongFor(right);
        await sut.VerifyAsync("a@example.com", wrong, "2001:db8:1:2::1");
        await sut.VerifyAsync("a@example.com", wrong, "2001:db8:1:2:ffff::9");

        Assert.Equal(VerifyOutcome.RateLimited, (await sut.VerifyAsync("a@example.com", right, "2001:db8:1:2:abcd::1")).Outcome);
        Assert.Equal(VerifyOutcome.Success, (await sut.VerifyAsync("a@example.com", right, "2001:db8:1:3::1")).Outcome);
    }

    [Fact]
    public async Task Verify_ManyIpsSpendingTheBackstop_LockTheAddress_ForEveryone()
    {
        var sut = WithCaps(perSource: 100, perAddress: 3);
        await sut.StartAsync("a@example.com", "r1", Ip);
        var right = _sender.Sent[0].Code;
        var wrong = WrongFor(right);
        await sut.VerifyAsync("a@example.com", wrong, "198.51.100.1");
        await sut.VerifyAsync("a@example.com", wrong, "198.51.100.2");
        await sut.VerifyAsync("a@example.com", wrong, "198.51.100.3");

        var anyone = await sut.VerifyAsync("a@example.com", right, "198.51.100.4");

        Assert.Equal(VerifyOutcome.RateLimited, anyone.Outcome);
        Assert.True(anyone.Daily);
    }

    [Fact]
    public async Task Verify_WithNoResolvableIp_SkipsTheSourceCap_ButTheBackstopStillApplies()
    {
        var sut = WithCaps(perSource: 1, perAddress: 3);
        await sut.StartAsync("a@example.com", "r1", Ip);
        var right = _sender.Sent[0].Code;
        var wrong = WrongFor(right);

        for (var i = 0; i < 3; i++) // would be refused after one if unknown callers shared a source bucket
            Assert.Equal(VerifyOutcome.Mismatch, (await sut.VerifyAsync("a@example.com", wrong, null)).Outcome);

        var fourth = await sut.VerifyAsync("a@example.com", right, null);
        Assert.Equal(VerifyOutcome.RateLimited, fourth.Outcome);
        Assert.True(fourth.Daily);
        Assert.Contains(_logger.Messages, m => m.Contains("address unknown", StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public async Task Verify_ARightCode_GivesBackBothWrongGuessSlots()
    {
        var sut = WithCaps(perSource: 2, perAddress: 2);
        await sut.StartAsync("a@example.com", "r1", Ip);
        var wrong = WrongFor(_sender.Sent[0].Code);
        await sut.VerifyAsync("a@example.com", wrong, Ip);
        Assert.Equal(VerifyOutcome.Success, (await sut.VerifyAsync("a@example.com", _sender.Sent[0].Code, Ip)).Outcome);
        _clock.Advance(TimeSpan.FromSeconds(61));
        await sut.StartAsync("a@example.com", "r2", Ip);
        var wrong2 = WrongFor(_sender.Sent[^1].Code);

        // Two used of each cap would be a lock; the right code returned its slots, so one guess is still free.
        Assert.Equal(VerifyOutcome.Mismatch, (await sut.VerifyAsync("a@example.com", wrong2, Ip)).Outcome);
    }

    [Fact]
    public async Task Verify_AGuessRefusedByTheBackstop_GivesTheSourceSlotBack()
    {
        var sut = WithCaps(perSource: 2, perAddress: 1);
        await sut.StartAsync("a@example.com", "r1", Ip);
        var right = _sender.Sent[0].Code;
        var wrong = WrongFor(right);
        await sut.VerifyAsync("a@example.com", wrong, "198.51.100.1"); // spends the backstop
        await sut.VerifyAsync("a@example.com", wrong, Ip);             // refused by the backstop: must not cost Ip a slot

        _clock.Advance(TimeSpan.FromHours(25));
        await sut.StartAsync("a@example.com", "r2", Ip);
        var wrongNew = WrongFor(_sender.Sent[^1].Code);
        Assert.Equal(VerifyOutcome.Mismatch, (await sut.VerifyAsync("a@example.com", wrongNew, Ip)).Outcome);
    }

    [Fact]
    public async Task Verify_ALockedAddress_IsAvailableAgainAfterTheDay()
    {
        var sut = WithFailedGuessCap(2);
        await sut.StartAsync("a@example.com", "r1", Ip);
        var wrong = WrongFor(_sender.Sent[0].Code);
        await sut.VerifyAsync("a@example.com", wrong, Ip);
        await sut.VerifyAsync("a@example.com", wrong, Ip);
        Assert.Equal(VerifyOutcome.RateLimited, (await sut.VerifyAsync("a@example.com", _sender.Sent[0].Code, Ip)).Outcome);

        _clock.Advance(TimeSpan.FromHours(25));
        await sut.StartAsync("a@example.com", "r2", Ip);

        Assert.Equal(VerifyOutcome.Success, (await sut.VerifyAsync("a@example.com", _sender.Sent[^1].Code, Ip)).Outcome);
    }

    [Fact]
    public async Task Verify_ARightCode_DoesNotUseUpTheWrongGuessBudget()
    {
        var sut = WithFailedGuessCap(3);
        await sut.StartAsync("a@example.com", "r1", Ip);
        var wrong = WrongFor(_sender.Sent[0].Code);
        await sut.VerifyAsync("a@example.com", wrong, Ip);
        await sut.VerifyAsync("a@example.com", wrong, Ip);
        Assert.Equal(VerifyOutcome.Success, (await sut.VerifyAsync("a@example.com", _sender.Sent[0].Code, Ip)).Outcome);
        _clock.Advance(TimeSpan.FromSeconds(61));
        await sut.StartAsync("a@example.com", "r2", Ip);
        var wrong2 = WrongFor(_sender.Sent[^1].Code);

        // One slot is left (2 used of 3), so one more wrong guess is judged, then the cap bites.
        Assert.Equal(VerifyOutcome.Mismatch, (await sut.VerifyAsync("a@example.com", wrong2, Ip)).Outcome);
        Assert.Equal(VerifyOutcome.RateLimited, (await sut.VerifyAsync("a@example.com", wrong2, Ip)).Outcome);
    }

    [Fact]
    public async Task Verify_TheCap_IsPerAddress_AndANoCodeAttemptDoesNotCountAgainstIt()
    {
        var sut = WithFailedGuessCap(2);
        for (var i = 0; i < 5; i++) // no code exists for this address: nothing was guessed
            Assert.Equal(VerifyOutcome.Expired, (await sut.VerifyAsync("nocode@example.com", "123456", Ip)).Outcome);
        await sut.StartAsync("a@example.com", "r1", Ip);
        var wrong = WrongFor(_sender.Sent[^1].Code);
        await sut.VerifyAsync("a@example.com", wrong, Ip);
        await sut.VerifyAsync("a@example.com", wrong, Ip);
        await sut.StartAsync("b@example.com", "r2", Ip);

        Assert.Equal(VerifyOutcome.RateLimited, (await sut.VerifyAsync("a@example.com", wrong, Ip)).Outcome);
        Assert.Equal(VerifyOutcome.Success, (await sut.VerifyAsync("b@example.com", _sender.Sent[^1].Code, Ip)).Outcome);
        Assert.Equal(VerifyOutcome.Expired, (await sut.VerifyAsync("nocode@example.com", "123456", Ip)).Outcome);
    }

    [Fact]
    public async Task Verify_ALockedGuess_DoesNotUseUpAnAttemptOnTheLiveCode()
    {
        var sut = WithFailedGuessCap(1);
        await sut.StartAsync("a@example.com", "r1", Ip);
        var wrong = WrongFor(_sender.Sent[0].Code);
        await sut.VerifyAsync("a@example.com", wrong, Ip);

        await sut.VerifyAsync("a@example.com", wrong, Ip); // refused by the cap

        Assert.Equal(1, (await _repo.GetAsync(Hash("a@example.com")))!.Attempts);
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

/// <summary>The same service rules on the production (DynamoDB) store: the per-source wrong-guess cap,
/// the many-IP backstop and the resend expiry cap.</summary>
public sealed class DynamoDbEmailCodeServiceTests : IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;
    private readonly FakeClock _clock = new();
    private readonly CapturingSender _sender = new();

    public DynamoDbEmailCodeServiceTests(DynamoDbTestFixture fixture) => _fixture = fixture;

    private EmailCodeService Service(int perSource, int perAddress, DynamoDbEmailCodeRepository repo) => new(
        repo, _sender,
        new EmailCodeOptions { HmacKey = "k", MaxFailedVerifiesPerSourcePerDay = perSource, MaxFailedVerifiesPerAddressPerDay = perAddress },
        _clock, new CapturingLogger<EmailCodeService>());

    private static string WrongFor(string right) => right == "000000" ? "111111" : "000000";

    [Fact]
    public async Task OneSourceLocksOnlyItself_AndManyIpsReachTheBackstop()
    {
        var repo = new DynamoDbEmailCodeRepository(_fixture.Provider);
        var sut = Service(perSource: 2, perAddress: 3, repo);
        var address = $"{Guid.NewGuid():N}@example.com";
        await sut.StartAsync(address, "r1", "203.0.113.7");
        var right = _sender.Sent[0].Code;
        var wrong = WrongFor(right);
        await sut.VerifyAsync(address, wrong, "198.51.100.66");
        await sut.VerifyAsync(address, wrong, "198.51.100.66");

        var attacker = await sut.VerifyAsync(address, right, "198.51.100.66");
        Assert.Equal(VerifyOutcome.RateLimited, attacker.Outcome);
        Assert.True(attacker.Daily);

        await sut.VerifyAsync(address, wrong, "198.51.100.67"); // third wrong guess in all: the backstop is spent
        var owner = await sut.VerifyAsync(address, right, "203.0.113.7");
        Assert.Equal(VerifyOutcome.RateLimited, owner.Outcome);
        Assert.True(owner.Daily);
    }

    [Fact]
    public async Task RepeatedResends_NeverExtendTheCodeBeyondTwiceTheLifetimeFromIssue()
    {
        var repo = new DynamoDbEmailCodeRepository(_fixture.Provider);
        var sut = Service(15, 50, repo);
        var address = $"{Guid.NewGuid():N}@example.com";
        await sut.StartAsync(address, "r1", "203.0.113.7");
        var issued = _clock.GetUtcNow();
        _clock.Advance(TimeSpan.FromMinutes(9));
        await sut.StartAsync(address, "r2", "203.0.113.7");
        _clock.Advance(TimeSpan.FromMinutes(9));
        await sut.StartAsync(address, "r3", "203.0.113.7");

        var state = (await repo.GetAsync(FoodManager.Shared.Models.SignInMethod.SubjectForEmail(address)))!;
        Assert.Equal(issued.AddMinutes(20).ToUnixTimeSeconds(), state.ExpiresAt.ToUnixTimeSeconds());
        Assert.Equal(issued.ToUnixTimeSeconds(), state.IssuedAt.ToUnixTimeSeconds());
    }
}
