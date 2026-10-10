using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using SQLite;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Real SQLite repositories end to end: the controller's rules are about what the stores
/// hold afterwards, not about which mock was called.</summary>
public sealed class SignInMethodsControllerTests : IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-methods-{Guid.NewGuid()}.db");
    private readonly SqliteUserAccountRepository _accounts;
    private readonly SqliteSignInMethodRepository _methods;
    private readonly SqliteAppSessionTokenRepository _sessions;
    private readonly SqliteMembershipRepository _memberships;
    private readonly SqliteEmailCodeRepository _codes;
    private readonly EmailCodeService _emailService;
    private readonly SignInMethodService _methodService;
    private readonly SignInMethodsController _sut;

    public SignInMethodsControllerTests()
    {
        _accounts = new SqliteUserAccountRepository(_dbPath);
        _methods = new SqliteSignInMethodRepository(_dbPath);
        _sessions = new SqliteAppSessionTokenRepository(_dbPath);
        _memberships = new SqliteMembershipRepository(_dbPath);
        _codes = new SqliteEmailCodeRepository(_dbPath);
        _emailService = new EmailCodeService(_codes, new CapturingSender(), new EmailCodeOptions { HmacKey = "k" }, new FakeClock(),
            NullLogger<EmailCodeService>.Instance);
        _methodService = new SignInMethodService(_methods);
        _sut = new SignInMethodsController(_sessions, _accounts, _methods, _methodService, _memberships,
            NullLogger<SignInMethodsController>.Instance, _emailService);
    }

    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }

    private void UseBearer(string token)
    {
        var ctx = new DefaultHttpContext();
        ctx.Request.Headers.Authorization = $"Bearer {token}";
        _sut.ControllerContext = new ControllerContext { HttpContext = ctx };
    }

    private async Task<(UserAccount Account, string Token)> SignedInAsync(string provider, string subject, string? email)
    {
        var account = await _accounts.GetOrCreateBySignInAsync(provider, subject, email, null);
        var token = await _sessions.IssueAsync(account.Id, "device-1");
        UseBearer(token);
        return (account, token);
    }

    private async Task<SignInMethod> AddMethodAsync(Guid accountId, string provider, string subject, string? email)
    {
        var method = new SignInMethod { Id = Guid.NewGuid(), Provider = provider, Subject = subject, UserAccountId = accountId, Email = email, AddedAt = DateTimeOffset.UtcNow };
        Assert.Equal(AddSignInMethodOutcome.Added, (await _methods.TryAddAsync(method)).Outcome);
        return method;
    }

    private static List<SignInMethodDto> MethodsOf(IActionResult result)
    {
        var ok = Assert.IsType<OkObjectResult>(result);
        return (List<SignInMethodDto>)ok.Value!.GetType().GetProperty("methods")!.GetValue(ok.Value)!;
    }

    // ── GET /users/me/sign-in-methods ───────────────────────────────────────

    [Fact]
    public async Task List_RequiresABearerToken()
    {
        _sut.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() };
        Assert.Equal(401, Assert.IsAssignableFrom<ObjectResult>(await _sut.List()).StatusCode);

        UseBearer("revoked");
        Assert.Equal(401, Assert.IsAssignableFrom<ObjectResult>(await _sut.List()).StatusCode);
    }

    [Fact]
    public async Task List_ReturnsTheAccountsMethodsWithIdsAndAddresses()
    {
        var (account, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("a@example.com"), "a@example.com");
        await AddMethodAsync(account.Id, SignInProviders.Amazon, "amzn-1", null);

        var methods = MethodsOf(await _sut.List());

        Assert.Equal(new[] { "email", "amazon" }, methods.Select(m => m.Provider).ToArray());
        Assert.Equal("a@example.com", methods[0].Email);
        Assert.All(methods, m => Assert.Equal(32, m.Id.Length));
    }

    [Fact]
    public async Task List_LazilyWritesTheGoogleRowForAPreFeatureAccount()
    {
        var db = new SQLiteAsyncConnection(_dbPath);
        await db.CreateTableAsync<UserAccount>();
        var legacy = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "legacy-sub", Email = "old@example.com", Name = "Old", CreatedAt = DateTimeOffset.UtcNow };
        await db.InsertAsync(legacy);
        UseBearer(await _sessions.IssueAsync(legacy.Id, "d"));
        Assert.Null(await _methods.FindAsync(SignInProviders.Google, "legacy-sub"));

        var methods = MethodsOf(await _sut.List());

        var google = Assert.Single(methods);
        Assert.Equal("google", google.Provider);
        Assert.Equal("old@example.com", google.Email);
        Assert.Equal(legacy.Id, (await _methods.FindAsync(SignInProviders.Google, "legacy-sub"))!.UserAccountId);
    }

    // ── DELETE /users/me/sign-in-methods/{provider}/{methodId} ──────────────

    [Fact]
    public async Task Remove_DeletesTheMethodAndItsLookup_AndKeepsTheSession()
    {
        var (account, token) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("a@example.com"), "a@example.com");
        var second = await AddMethodAsync(account.Id, SignInProviders.Amazon, "amzn-1", null);

        var result = await _sut.Remove("amazon", second.Id.ToString("N"));

        Assert.IsType<NoContentResult>(result);
        Assert.Null(await _methods.FindAsync(SignInProviders.Amazon, "amzn-1"));
        Assert.Single(await _methods.ListForAccountAsync(account.Id));
        Assert.Equal(account.Id, await _sessions.ResolveAccountAsync(token)); // still signed in
    }

    [Fact]
    public async Task Remove_TheLastMethod_Is409LastMethod_AndChangesNothing()
    {
        var (account, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("a@example.com"), "a@example.com");
        var only = (await _methods.ListForAccountAsync(account.Id)).Single();

        var result = await _sut.Remove("email", only.Id.ToString("N"));

        var conflict = Assert.IsType<ConflictObjectResult>(result);
        Assert.Equal("last_method", conflict.Value!.GetType().GetProperty("error")!.GetValue(conflict.Value));
        Assert.Single(await _methods.ListForAccountAsync(account.Id));
    }

    [Fact]
    public async Task Remove_UnknownWrongProviderOrAnotherAccountsMethod_Is404()
    {
        var (account, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("a@example.com"), "a@example.com");
        var mine = await AddMethodAsync(account.Id, SignInProviders.Amazon, "amzn-1", null);
        var other = await _accounts.GetOrCreateBySignInAsync(SignInProviders.Microsoft, "ms-other", null, null);
        var theirs = (await _methods.ListForAccountAsync(other.Id)).Single();
        UseBearer(await _sessions.IssueAsync(account.Id, "d"));

        foreach (var result in new[]
        {
            await _sut.Remove("amazon", Guid.NewGuid().ToString("N")),
            await _sut.Remove("email", mine.Id.ToString("N")), // right id, wrong provider
            await _sut.Remove("microsoft", theirs.Id.ToString("N")), // another account's
            await _sut.Remove("amazon", "not-a-guid"),
        })
        {
            Assert.Equal(404, Assert.IsAssignableFrom<ObjectResult>(result).StatusCode);
        }
        Assert.NotNull(await _methods.FindAsync(SignInProviders.Microsoft, "ms-other"));
    }

    [Fact]
    public async Task Remove_RequiresABearerToken()
    {
        _sut.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() };

        Assert.Equal(401, Assert.IsAssignableFrom<ObjectResult>(await _sut.Remove("email", Guid.NewGuid().ToString("N"))).StatusCode);
    }

    [Fact]
    public async Task Remove_TheMethodTheDisplayAddressCameFrom_ShowsAnotherMethodsAddress()
    {
        var (account, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("first@example.com"), "first@example.com");
        await AddMethodAsync(account.Id, SignInProviders.Microsoft, "ms-1", "second@example.com");
        var first = (await _methods.ListForAccountAsync(account.Id)).First(m => m.Provider == "email");

        await _sut.Remove("email", first.Id.ToString("N"));

        Assert.Equal("second@example.com", (await _accounts.GetByIdAsync(account.Id))!.Email);
    }

    [Fact]
    public async Task Remove_TheOnlyMethodWithAnAddress_ClearsTheDisplayAddress()
    {
        var (account, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("first@example.com"), "first@example.com");
        var amazon = await AddMethodAsync(account.Id, SignInProviders.Amazon, "amzn-1", null);
        var email = (await _methods.ListForAccountAsync(account.Id)).First(m => m.Provider == "email");

        await _sut.Remove("email", email.Id.ToString("N"));

        Assert.Equal(string.Empty, (await _accounts.GetByIdAsync(account.Id))!.Email);
        Assert.NotNull(await _methods.FindAsync("amazon", "amzn-1"));
        _ = amazon;
    }

    [Fact]
    public async Task Remove_AMethodWhoseAddressIsNotTheDisplayAddress_LeavesTheDisplayAddress()
    {
        var (account, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("first@example.com"), "first@example.com");
        var second = await AddMethodAsync(account.Id, SignInProviders.Microsoft, "ms-1", "second@example.com");

        await _sut.Remove("microsoft", second.Id.ToString("N"));

        Assert.Equal("first@example.com", (await _accounts.GetByIdAsync(account.Id))!.Email);
    }

    [Fact]
    public async Task Remove_AnEmailMethod_AlsoDropsAnyLiveCodeForThatAddress()
    {
        var (account, _) = await SignedInAsync(SignInProviders.Amazon, "amzn-1", null);
        var email = await AddMethodAsync(account.Id, SignInProviders.Email, SignInMethod.SubjectForEmail("b@example.com"), "b@example.com");
        await _emailService.StartAsync("b@example.com", "r", "1.2.3.4");
        Assert.NotNull(await _codes.GetAsync(SignInMethod.SubjectForEmail("b@example.com")));

        await _sut.Remove("email", email.Id.ToString("N"));

        Assert.Null(await _codes.GetAsync(SignInMethod.SubjectForEmail("b@example.com")));
    }

    [Fact]
    public async Task Remove_TheGoogleMethod_StopsThatGoogleIdentityReachingTheAccount_AndKeepsTheVoiceListMembership()
    {
        var householdId = Guid.NewGuid();
        var (account, _) = await SignedInAsync(SignInProviders.Google, "g-sub", "g@example.com");
        await AddMethodAsync(account.Id, SignInProviders.Amazon, "amzn-1", null);
        await _accounts.SetDesignatedHouseholdAsync(account.Id, householdId);
        await _memberships.CreateAsync(householdId, "google:g-sub", "G");
        var google = (await _methods.ListForAccountAsync(account.Id)).First(m => m.Provider == "google");

        var result = await _sut.Remove("google", google.Id.ToString("N"));

        Assert.IsType<NoContentResult>(result);
        Assert.Null((await _accounts.GetByIdAsync(account.Id))!.GoogleSubject);
        var signedInAgain = await _accounts.GetOrCreateBySignInAsync(SignInProviders.Google, "g-sub", "g@example.com", "G");
        Assert.NotEqual(account.Id, signedInAgain.Id);
        // The list listing does not bring the removed Google method back.
        Assert.DoesNotContain(MethodsOf(await _sut.List()), m => m.Provider == "google");
        // The account's voice-list membership moved to its account key.
        Assert.False(await _memberships.ExistsAsync(householdId, "google:g-sub"));
        Assert.True(await _memberships.ExistsAsync(householdId, $"account:{account.Id}"));
    }
}
