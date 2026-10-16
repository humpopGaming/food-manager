using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Real SQLite repositories end to end, so sign-in is exercised as a whole (account +
/// method + session token) rather than as mocks of each.</summary>
public sealed class AuthControllerTests : IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-auth-{Guid.NewGuid()}.db");
    private readonly FakeClock _clock = new();
    private readonly CapturingSender _sender = new();
    private readonly SqliteUserAccountRepository _accounts;
    private readonly SqliteSignInMethodRepository _methods;
    private readonly SqliteAppSessionTokenRepository _sessions;
    private readonly SqliteEmailCodeRepository _codes;
    private readonly EmailCodeService _emailService;
    private readonly Mock<IGoogleIdentityService> _google = new();
    private readonly AuthController _sut;

    public AuthControllerTests()
    {
        _accounts = new SqliteUserAccountRepository(_dbPath);
        _methods = new SqliteSignInMethodRepository(_dbPath);
        _sessions = new SqliteAppSessionTokenRepository(_dbPath);
        _codes = new SqliteEmailCodeRepository(_dbPath);
        _emailService = new EmailCodeService(_codes, _sender, new EmailCodeOptions { HmacKey = "k" }, _clock, NullLogger<EmailCodeService>.Instance);
        _sut = new AuthController(
            new SignInService(_accounts, _sessions, new SignInMethodService(_methods)), _emailService,
            _google.Object, NullLogger<AuthController>.Instance)
        {
            ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() },
        };
    }

    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }

    private static T Body<T>(IActionResult result, int status) where T : class
    {
        var obj = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(status, obj.StatusCode ?? 200);
        return Assert.IsType<T>(obj.Value);
    }

    private static object Prop(object body, string name) => body.GetType().GetProperty(name)!.GetValue(body)!;

    private async Task<string> StartAndGetCodeAsync(string email, string requestId = "req-1")
    {
        var started = await _sut.EmailStart(new EmailStartRequest { Email = email, RequestId = requestId });
        Assert.Equal(202, Assert.IsAssignableFrom<ObjectResult>(started).StatusCode);
        return _sender.Sent.Last(s => s.To == email.ToLowerInvariant()).Code;
    }

    // ── POST /auth/email/start ──────────────────────────────────────────────

    [Fact]
    public async Task EmailStart_KnownAndUnknownAddress_GetTheSame202Body()
    {
        var code = await StartAndGetCodeAsync("known@example.com");
        await _sut.EmailVerify(new EmailVerifyRequest { Email = "known@example.com", Code = code });
        _clock.Advance(TimeSpan.FromMinutes(2));

        var known = await _sut.EmailStart(new EmailStartRequest { Email = "known@example.com", RequestId = "r2" });
        var unknown = await _sut.EmailStart(new EmailStartRequest { Email = "unknown@example.com", RequestId = "r3" });

        Assert.Equal(202, Assert.IsAssignableFrom<ObjectResult>(known).StatusCode);
        Assert.Equal(202, Assert.IsAssignableFrom<ObjectResult>(unknown).StatusCode);
        Assert.Equal(60, Prop(Assert.IsAssignableFrom<ObjectResult>(known).Value!, "resendAfterSeconds"));
        Assert.Equal(60, Prop(Assert.IsAssignableFrom<ObjectResult>(unknown).Value!, "resendAfterSeconds"));
    }

    [Fact]
    public async Task EmailStart_MalformedAddress_Is400AndSendsNothing()
    {
        var result = await _sut.EmailStart(new EmailStartRequest { Email = "nope", RequestId = "r" });

        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(result).StatusCode);
        Assert.Empty(_sender.Sent);
    }

    [Fact]
    public async Task EmailStart_TooSoonAfterAnotherSend_Is429WithRetryAfterSeconds()
    {
        await StartAndGetCodeAsync("a@example.com", "r1");

        var result = await _sut.EmailStart(new EmailStartRequest { Email = "a@example.com", RequestId = "r2" });

        var obj = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(429, obj.StatusCode);
        Assert.Equal("rate_limited", Prop(obj.Value!, "error"));
        Assert.True((int)Prop(obj.Value!, "retryAfterSeconds") > 0);
    }

    [Fact]
    public async Task EmailStart_WhenTheSenderFails_Is503()
    {
        _sender.Fail = true;

        var result = await _sut.EmailStart(new EmailStartRequest { Email = "a@example.com", RequestId = "r" });

        Assert.Equal(503, Assert.IsAssignableFrom<ObjectResult>(result).StatusCode);
    }

    [Fact]
    public async Task EmailStart_KeysThePerIpLimitOnTheConnectionAddress_NotAForgeableForwardedForHeader()
    {
        _sut.ControllerContext.HttpContext.Connection.RemoteIpAddress = System.Net.IPAddress.Parse("203.0.113.9");
        // 20 sends from the same connection address hit the per-IP limit however the header varies.
        for (var i = 0; i < 20; i++)
        {
            _sut.ControllerContext.HttpContext.Request.Headers["X-Forwarded-For"] = $"10.0.0.{i}, 198.51.100.{i}";
            Assert.Equal(202, Assert.IsAssignableFrom<ObjectResult>(
                await _sut.EmailStart(new EmailStartRequest { Email = $"u{i}@example.com", RequestId = "r" })).StatusCode);
        }

        var next = await _sut.EmailStart(new EmailStartRequest { Email = "u99@example.com", RequestId = "r" });

        Assert.Equal(429, Assert.IsAssignableFrom<ObjectResult>(next).StatusCode);
    }

    // ── POST /auth/email/verify ─────────────────────────────────────────────

    [Fact]
    public async Task EmailVerify_RightCode_ReturnsSignInResponseWithAWorkingSessionToken()
    {
        var code = await StartAndGetCodeAsync("Alice@Example.com");

        var result = await _sut.EmailVerify(new EmailVerifyRequest { Email = "Alice@Example.com", Code = code, DeviceId = "dev-1" });

        var body = Body<SignInResponse>(result, 200);
        Assert.True(body.Created);
        Assert.Equal("alice@example.com", body.Account.Email);
        var method = Assert.Single(body.Account.Methods);
        Assert.Equal("email", method.Provider);
        Assert.Equal("alice@example.com", method.Email);
        var accountId = await _sessions.ResolveAccountAsync(body.SessionToken);
        Assert.NotNull(accountId);
        Assert.Equal(accountId, (await _methods.FindAsync("email", SignInMethod.SubjectForEmail("alice@example.com")))!.UserAccountId);
    }

    [Fact]
    public async Task EmailVerify_SecondSignInWithTheSameAddress_ReachesTheSameAccount()
    {
        var first = Body<SignInResponse>(await _sut.EmailVerify(new EmailVerifyRequest
        { Email = "a@example.com", Code = await StartAndGetCodeAsync("a@example.com", "r1") }), 200);
        _clock.Advance(TimeSpan.FromMinutes(2));
        var second = Body<SignInResponse>(await _sut.EmailVerify(new EmailVerifyRequest
        { Email = "a@example.com", Code = await StartAndGetCodeAsync("a@example.com", "r2") }), 200);

        Assert.False(second.Created);
        Assert.Equal(await _sessions.ResolveAccountAsync(first.SessionToken), await _sessions.ResolveAccountAsync(second.SessionToken));
    }

    [Fact]
    public async Task EmailVerify_WhenTheDailyWrongGuessBudgetIsSpent_Is429WithTheDailyLimitReason()
    {
        var code = await StartAndGetCodeAsync("a@example.com");
        var limited = new AuthController(
            new SignInService(_accounts, _sessions, new SignInMethodService(_methods)),
            new EmailCodeService(_codes, _sender, new EmailCodeOptions { HmacKey = "k", MaxFailedVerifiesPerAddressPerDay = 1 }, _clock, NullLogger<EmailCodeService>.Instance),
            _google.Object, NullLogger<AuthController>.Instance)
        {
            ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() },
        };
        var wrong = code == "000000" ? "111111" : "000000";
        await limited.EmailVerify(new EmailVerifyRequest { Email = "a@example.com", Code = wrong });

        var result = await limited.EmailVerify(new EmailVerifyRequest { Email = "a@example.com", Code = code });

        var obj = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(429, obj.StatusCode);
        Assert.Equal("rate_limited", Prop(obj.Value!, "error"));
        Assert.Equal("daily_limit", Prop(obj.Value!, "reason"));
    }

    [Fact]
    public async Task EmailVerify_WrongCode_Is400CodeMismatchWithAttemptsLeft()
    {
        var code = await StartAndGetCodeAsync("a@example.com");
        var wrong = code == "000000" ? "111111" : "000000";

        var result = await _sut.EmailVerify(new EmailVerifyRequest { Email = "a@example.com", Code = wrong });

        var obj = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(400, obj.StatusCode);
        Assert.Equal("code_mismatch", Prop(obj.Value!, "error"));
        Assert.Equal(4, Prop(obj.Value!, "attemptsLeft"));
    }

    [Fact]
    public async Task EmailVerify_ReusedOrUnknownCode_Is400CodeExpired()
    {
        var code = await StartAndGetCodeAsync("a@example.com");
        await _sut.EmailVerify(new EmailVerifyRequest { Email = "a@example.com", Code = code });

        var reused = await _sut.EmailVerify(new EmailVerifyRequest { Email = "a@example.com", Code = code });
        var unknown = await _sut.EmailVerify(new EmailVerifyRequest { Email = "never@example.com", Code = "123456" });

        foreach (var r in new[] { reused, unknown })
        {
            var obj = Assert.IsAssignableFrom<ObjectResult>(r);
            Assert.Equal(400, obj.StatusCode);
            Assert.Equal("code_expired", Prop(obj.Value!, "error"));
        }
    }

    // ── DELETE /users/me leaves no live email code (FR-020) ─────────────────

    [Fact]
    public async Task DeleteAccount_LeavesNoLiveEmailCodeForTheAccountsAddress_AndTheSameAddressStartsFresh()
    {
        var code = await StartAndGetCodeAsync("gone@example.com", "r1");
        var signedIn = Body<SignInResponse>(await _sut.EmailVerify(new EmailVerifyRequest { Email = "gone@example.com", Code = code }), 200);
        _clock.Advance(TimeSpan.FromMinutes(2));
        await StartAndGetCodeAsync("gone@example.com", "r2"); // a fresh live code exists again

        var users = new UserAccountsController(
            _accounts, Mock.Of<IHouseholdRepository>(), Mock.Of<IMembershipRepository>(), Mock.Of<IHouseholdShoppingDataFactory>(),
            Mock.Of<IGoogleIdentityService>(), new SqliteAlexaOAuthTokenRepository(_dbPath), NullLogger<UserAccountsController>.Instance,
            _sessions, _methods, _emailService);
        var ctx = new DefaultHttpContext();
        ctx.Request.Headers.Authorization = $"Bearer {signedIn.SessionToken}";
        users.ControllerContext = new ControllerContext { HttpContext = ctx };

        var deleted = await users.DeleteAccount();

        Assert.IsType<NoContentResult>(deleted);
        Assert.Null(await _codes.GetAsync(SignInMethod.SubjectForEmail("gone@example.com")));
        Assert.Null(await _methods.FindAsync("email", SignInMethod.SubjectForEmail("gone@example.com")));
        // Signing in again with the same address makes a brand new account.
        _clock.Advance(TimeSpan.FromMinutes(2));
        var again = Body<SignInResponse>(await _sut.EmailVerify(new EmailVerifyRequest
        { Email = "gone@example.com", Code = await StartAndGetCodeAsync("gone@example.com", "r3") }), 200);
        Assert.True(again.Created);
    }

    // ── POST /auth/google ───────────────────────────────────────────────────

    [Fact]
    public async Task Google_ValidIdToken_ReturnsSignInResponseWithASessionToken()
    {
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("g-sub-1", "g@example.com", "Gee"));

        var result = await _sut.Google(new GoogleSignInRequest { IdToken = "id-tok", DeviceId = "dev-1" });

        var body = Body<SignInResponse>(result, 200);
        Assert.True(body.Created);
        Assert.Equal("g@example.com", body.Account.Email);
        Assert.Equal("google", Assert.Single(body.Account.Methods).Provider);
        Assert.NotNull(await _sessions.ResolveAccountAsync(body.SessionToken));
    }

    [Fact]
    public async Task Google_PreFeatureAccount_IsReached_KeepsItsAlexaLinkAndSessions()
    {
        var db = new SQLite.SQLiteAsyncConnection(_dbPath);
        await db.CreateTableAsync<UserAccount>();
        var legacyId = Guid.NewGuid();
        await db.InsertAsync(new UserAccount { Id = legacyId, GoogleSubject = "legacy-sub", Email = "old@example.com", Name = "Old", CreatedAt = DateTimeOffset.UtcNow });
        var alexa = new SqliteAlexaOAuthTokenRepository(_dbPath);
        await alexa.IssueAsync(legacyId);
        var oldSession = await _sessions.IssueAsync(legacyId, "device-old");
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("legacy-sub", "old@example.com", "Old"));

        var body = Body<SignInResponse>(await _sut.Google(new GoogleSignInRequest { IdToken = "id-tok", DeviceId = "device-new" }), 200);

        Assert.False(body.Created);
        Assert.Equal(legacyId, await _sessions.ResolveAccountAsync(body.SessionToken));
        Assert.True(await alexa.HasActiveTokenAsync(legacyId));
        Assert.Equal(legacyId, await _sessions.ResolveAccountAsync(oldSession));
        Assert.Equal("google", Assert.Single(body.Account.Methods).Provider); // lazily written
    }

    [Fact]
    public async Task Google_InvalidIdToken_Is401()
    {
        _google.Setup(g => g.ValidateIdTokenAsync("bad")).ThrowsAsync(new InvalidOperationException("nope"));

        var result = await _sut.Google(new GoogleSignInRequest { IdToken = "bad" });

        Assert.Equal(401, Assert.IsAssignableFrom<ObjectResult>(result).StatusCode);
    }

    [Fact]
    public async Task Google_MissingIdToken_Is400()
    {
        var result = await _sut.Google(new GoogleSignInRequest());

        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(result).StatusCode);
    }
}
