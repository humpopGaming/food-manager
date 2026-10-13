using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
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
    private readonly Moq.Mock<IGoogleIdentityService> _google = new();
    private readonly SqliteWebAuthRepository _web;
    private readonly SqliteAlexaOAuthTokenRepository _alexa;
    private readonly CapturingSender _sender = new();
    private readonly FakeClock _clock = new();

    public SignInMethodsControllerTests()
    {
        _web = new SqliteWebAuthRepository(_dbPath);
        _alexa = new SqliteAlexaOAuthTokenRepository(_dbPath);
        _accounts = new SqliteUserAccountRepository(_dbPath);
        _methods = new SqliteSignInMethodRepository(_dbPath);
        _sessions = new SqliteAppSessionTokenRepository(_dbPath);
        _memberships = new SqliteMembershipRepository(_dbPath);
        _codes = new SqliteEmailCodeRepository(_dbPath);
        _emailService = new EmailCodeService(_codes, _sender, new EmailCodeOptions { HmacKey = "k" }, _clock,
            NullLogger<EmailCodeService>.Instance);
        _methodService = new SignInMethodService(_methods);
        _sut = new SignInMethodsController(_sessions, _accounts, _methods, _methodService, _memberships,
            NullLogger<SignInMethodsController>.Instance, _emailService, _google.Object, _web, _alexa,
            new AccountMergeService(_accounts, _methods, _sessions, _alexa, _memberships));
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
        // The legacy account's stored address was never checked for email_verified, so it is not copied
        // onto the method row (where the merge offer would treat it as proved).
        Assert.Null(google.Email);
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

    [Fact]
    public async Task Remove_TwoConcurrentRemovalsOnATwoMethodAccount_LeaveExactlyOneMethod()
    {
        for (var round = 0; round < 5; round++)
        {
            var (account, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail($"r{round}@example.com"), $"r{round}@example.com");
            var second = await AddMethodAsync(account.Id, SignInProviders.Amazon, $"amzn-{round}", null);
            var first = (await _methods.ListForAccountAsync(account.Id)).First(m => m.Provider == "email");

            var results = await Task.WhenAll(
                _sut.Remove("email", first.Id.ToString("N")),
                _sut.Remove("amazon", second.Id.ToString("N")));

            Assert.Equal(1, results.Count(r => r is NoContentResult));
            Assert.Equal(1, results.Count(r => r is ConflictObjectResult));
            Assert.Single(await _methods.ListForAccountAsync(account.Id)); // never zero: the account can still sign in
        }
    }

    [Fact]
    public async Task Remove_WhenTheStoreKeepsRefusing_Answers503TryAgain_AndRemovesNothing()
    {
        var (account, token) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("t@example.com"), "t@example.com");
        var second = await AddMethodAsync(account.Id, SignInProviders.Amazon, "amzn-busy", null);
        var busy = new Mock<ISignInMethodRepository>();
        busy.Setup(r => r.TryRemoveKeepingOneAsync(It.IsAny<Guid>(), It.IsAny<Guid>())).ReturnsAsync(RemoveSignInMethodOutcome.TryAgain);
        var ctx = new DefaultHttpContext();
        ctx.Request.Headers.Authorization = $"Bearer {token}";
        var controller = new SignInMethodsController(_sessions, _accounts, busy.Object, _methodService, _memberships,
            NullLogger<SignInMethodsController>.Instance, _emailService, _google.Object, _web, _alexa,
            new AccountMergeService(_accounts, _methods, _sessions, _alexa, _memberships));
        controller.ControllerContext = new ControllerContext { HttpContext = ctx };

        var result = await controller.Remove("amazon", second.Id.ToString("N"));

        var obj = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(503, obj.StatusCode);
        Assert.Equal("try_again", Prop(obj.Value!, "error"));
        Assert.Equal(2, (await _methods.ListForAccountAsync(account.Id)).Count);
    }

    private SignInMethodsController ControllerWith(IMembershipRepository memberships, EmailCodeService? emailCodes = null, string? bearer = null)
    {
        var controller = new SignInMethodsController(_sessions, _accounts, _methods, _methodService, memberships,
            NullLogger<SignInMethodsController>.Instance, emailCodes ?? _emailService, _google.Object, _web, _alexa,
            new AccountMergeService(_accounts, _methods, _sessions, _alexa, memberships));
        var ctx = new DefaultHttpContext();
        if (bearer is not null) ctx.Request.Headers.Authorization = $"Bearer {bearer}";
        controller.ControllerContext = new ControllerContext { HttpContext = ctx };
        return controller;
    }

    [Fact]
    public async Task Remove_TheGoogleMethod_WhenTheVoiceListRekeyFails_ChangesNothing_AndARetryCompletes()
    {
        var householdId = Guid.NewGuid();
        var (account, token) = await SignedInAsync(SignInProviders.Google, "g-sub", "g@example.com");
        await AddMethodAsync(account.Id, SignInProviders.Amazon, "amzn-1", null);
        await _accounts.SetDesignatedHouseholdAsync(account.Id, householdId);
        await _memberships.CreateAsync(householdId, "google:g-sub", "G");
        var google = (await _methods.ListForAccountAsync(account.Id)).First(m => m.Provider == "google");

        var failing = true;
        var flaky = new Mock<IMembershipRepository>();
        flaky.Setup(m => m.RekeyAsync(It.IsAny<Guid>(), It.IsAny<string>(), It.IsAny<string>()))
            .Returns((Guid h, string o, string n) => failing ? throw new InvalidOperationException("simulated outage") : _memberships.RekeyAsync(h, o, n));
        var controller = ControllerWith(flaky.Object, bearer: token);

        await Assert.ThrowsAsync<InvalidOperationException>(() => controller.Remove("google", google.Id.ToString("N")));

        // The failed attempt left a consistent account: Google method and legacy subject intact.
        Assert.NotNull(await _methods.FindAsync("google", "g-sub"));
        Assert.Equal("g-sub", (await _accounts.GetByIdAsync(account.Id))!.GoogleSubject);
        Assert.True(await _memberships.ExistsAsync(householdId, "google:g-sub"));

        failing = false;
        Assert.IsType<NoContentResult>(await controller.Remove("google", google.Id.ToString("N")));

        Assert.Null(await _methods.FindAsync("google", "g-sub"));
        Assert.Null((await _accounts.GetByIdAsync(account.Id))!.GoogleSubject);
        Assert.False(await _memberships.ExistsAsync(householdId, "google:g-sub"));
        Assert.True(await _memberships.ExistsAsync(householdId, $"account:{account.Id}"));
    }

    [Fact]
    public async Task Remove_TheGoogleMethod_WhenTheAtomicDeleteFailsAfterTheLegacyCleanup_LeavesAConsistentAccount_AndARetryCompletes()
    {
        // Round 2 review: the legacy cleanup (re-key the voice list, clear GoogleSubject) runs BEFORE the
        // atomic delete. This proves the state a lost race (LastMethod) or an outage leaves behind is
        // consistent and fully usable, and that a retry finishes, so the cleanup need not move after the
        // delete (where a failed cleanup would let SignInMethodService.ListAsync resurrect the method
        // from the still-set legacy GoogleSubject).
        var householdId = Guid.NewGuid();
        var (account, token) = await SignedInAsync(SignInProviders.Google, "g-sub", "g@example.com");
        await AddMethodAsync(account.Id, SignInProviders.Amazon, "amzn-1", null);
        await _accounts.SetDesignatedHouseholdAsync(account.Id, householdId);
        await _memberships.CreateAsync(householdId, "google:g-sub", "G");
        var google = (await _methods.ListForAccountAsync(account.Id)).First(m => m.Provider == "google");

        var attempts = 0;
        var racy = new Mock<ISignInMethodRepository>();
        racy.Setup(m => m.FindAsync(It.IsAny<string>(), It.IsAny<string>())).Returns((string p, string s) => _methods.FindAsync(p, s));
        racy.Setup(m => m.ListForAccountAsync(It.IsAny<Guid>())).Returns((Guid a) => _methods.ListForAccountAsync(a));
        racy.Setup(m => m.TryAddAsync(It.IsAny<SignInMethod>())).Returns((SignInMethod m) => _methods.TryAddAsync(m));
        racy.Setup(m => m.TryRemoveKeepingOneAsync(It.IsAny<Guid>(), It.IsAny<Guid>())).Returns((Guid a, Guid id) => ++attempts switch
        {
            1 => Task.FromResult(RemoveSignInMethodOutcome.LastMethod), // a concurrent removal won the race
            2 => throw new InvalidOperationException("simulated outage"),
            _ => _methods.TryRemoveKeepingOneAsync(a, id),
        });
        var controller = new SignInMethodsController(_sessions, _accounts, racy.Object, new SignInMethodService(racy.Object), _memberships,
            NullLogger<SignInMethodsController>.Instance, _emailService, _google.Object, _web, _alexa,
            new AccountMergeService(_accounts, racy.Object, _sessions, _alexa, _memberships));
        var ctx = new DefaultHttpContext();
        ctx.Request.Headers.Authorization = $"Bearer {token}";
        controller.ControllerContext = new ControllerContext { HttpContext = ctx };

        async Task AssertConsistentWithGoogleStillAttachedAsync()
        {
            Assert.NotNull(await _methods.FindAsync("google", "g-sub"));
            Assert.Equal(2, (await _methods.ListForAccountAsync(account.Id)).Count); // nothing duplicated or lost
            var reloaded = (await _accounts.GetByIdAsync(account.Id))!;
            Assert.Null(reloaded.GoogleSubject); // the legacy subject is already cleared...
            // ...and the voice list lives under the key that account now resolves to.
            Assert.True(await _memberships.ExistsAsync(householdId, MembershipKeys.ForAccount(reloaded)));
            Assert.False(await _memberships.ExistsAsync(householdId, "google:g-sub"));
            // Signing in with Google still lands on the same account.
            Assert.Equal(account.Id, (await _accounts.GetOrCreateBySignInAsync(SignInProviders.Google, "g-sub", "g@example.com", null)).Id);
        }

        Assert.IsType<ConflictObjectResult>(await controller.Remove("google", google.Id.ToString("N")));
        await AssertConsistentWithGoogleStillAttachedAsync();

        await Assert.ThrowsAsync<InvalidOperationException>(() => controller.Remove("google", google.Id.ToString("N")));
        await AssertConsistentWithGoogleStillAttachedAsync();

        Assert.IsType<NoContentResult>(await controller.Remove("google", google.Id.ToString("N")));
        Assert.Null(await _methods.FindAsync("google", "g-sub"));
        Assert.Single(await _methods.ListForAccountAsync(account.Id));
        Assert.Null((await _accounts.GetByIdAsync(account.Id))!.GoogleSubject);
        Assert.True(await _memberships.ExistsAsync(householdId, $"account:{account.Id}"));
        // The removed identity is not resurrected by listing or by a fresh Google sign-in.
        Assert.Single(await _methodService.ListAsync((await _accounts.GetByIdAsync(account.Id))!));
        Assert.NotEqual(account.Id, (await _accounts.GetOrCreateBySignInAsync(SignInProviders.Google, "g-sub", "g@example.com", null)).Id);
    }

    [Fact]
    public async Task Remove_TheGoogleMethod_WhenARetryFindsTheMembershipAlreadyRekeyed_JustFinishes()
    {
        // The state a request that died between "re-key" and "clear the legacy subject" leaves behind.
        var householdId = Guid.NewGuid();
        var (account, _) = await SignedInAsync(SignInProviders.Google, "g-sub", "g@example.com");
        await AddMethodAsync(account.Id, SignInProviders.Amazon, "amzn-1", null);
        await _accounts.SetDesignatedHouseholdAsync(account.Id, householdId);
        await _memberships.CreateAsync(householdId, $"account:{account.Id}", "G");
        var google = (await _methods.ListForAccountAsync(account.Id)).First(m => m.Provider == "google");

        Assert.IsType<NoContentResult>(await _sut.Remove("google", google.Id.ToString("N")));

        Assert.Null((await _accounts.GetByIdAsync(account.Id))!.GoogleSubject);
        Assert.True(await _memberships.ExistsAsync(householdId, $"account:{account.Id}"));
    }

    [Fact]
    public async Task Remove_AnEmailMethod_WhenTidyingFailsAfterwards_StillSucceeds()
    {
        var (account, token) = await SignedInAsync(SignInProviders.Amazon, "amzn-1", null);
        var email = await AddMethodAsync(account.Id, SignInProviders.Email, SignInMethod.SubjectForEmail("b@example.com"), "b@example.com");
        var brokenCodes = new Mock<IEmailCodeRepository>();
        brokenCodes.Setup(r => r.DeleteAsync(It.IsAny<string>())).ThrowsAsync(new InvalidOperationException("simulated outage"));
        var emailService = new EmailCodeService(brokenCodes.Object, _sender, new EmailCodeOptions { HmacKey = "k" }, _clock,
            NullLogger<EmailCodeService>.Instance);
        var controller = ControllerWith(_memberships, emailService, token);

        var result = await controller.Remove("email", email.Id.ToString("N"));

        Assert.IsType<NoContentResult>(result); // the removal is what the user asked for, and it happened
        Assert.Null(await _methods.FindAsync("email", SignInMethod.SubjectForEmail("b@example.com")));
    }

    // ── POST /users/me/sign-in-methods/{google,email/verify,web} (T036) ──────

    private static object Prop(object body, string name) => body.GetType().GetProperty(name)!.GetValue(body)!;

    private static List<SignInMethodDto> MethodsBody(IActionResult result, int status)
    {
        var obj = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(status, obj.StatusCode);
        return (List<SignInMethodDto>)Prop(obj.Value!, "methods");
    }

    private async Task<string> SendCodeAsync(string address)
    {
        await _emailService.StartAsync(address, Guid.NewGuid().ToString("N"), "1.2.3.4");
        return _sender.Sent.Last(s => s.To == address).Code;
    }

    [Fact]
    public async Task AddGoogle_AttachesItWith201_AndShowsItInTheList()
    {
        var (account, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("a@example.com"), "a@example.com");
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("g-new", "g@example.com", "G"));

        var methods = MethodsBody(await _sut.AddGoogle(new AddGoogleMethodRequest { IdToken = "id-tok" }), 201);

        Assert.Equal(new[] { "email", "google" }, methods.Select(m => m.Provider).ToArray());
        Assert.Equal(account.Id, (await _methods.FindAsync(SignInProviders.Google, "g-new"))!.UserAccountId);
    }

    [Fact]
    public async Task AddGoogle_AlreadyOnThisAccount_Is200AndChangesNothing()
    {
        var (account, _) = await SignedInAsync(SignInProviders.Google, "g-same", "g@example.com");
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("g-same", "g@example.com", "G"));

        var methods = MethodsBody(await _sut.AddGoogle(new AddGoogleMethodRequest { IdToken = "id-tok" }), 200);

        Assert.Single(methods);
        Assert.Single(await _methods.ListForAccountAsync(account.Id));
    }

    [Fact]
    public async Task AddGoogle_InvalidTokenIs401_MissingIs400_NoBearerIs401()
    {
        await SignedInAsync(SignInProviders.Amazon, "amzn-1", null);
        _google.Setup(g => g.ValidateIdTokenAsync("bad")).ThrowsAsync(new InvalidOperationException("nope"));

        Assert.Equal(401, Assert.IsAssignableFrom<ObjectResult>(await _sut.AddGoogle(new AddGoogleMethodRequest { IdToken = "bad" })).StatusCode);
        Assert.Equal(400, Assert.IsAssignableFrom<ObjectResult>(await _sut.AddGoogle(new AddGoogleMethodRequest())).StatusCode);
        _sut.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() };
        Assert.Equal(401, Assert.IsAssignableFrom<ObjectResult>(await _sut.AddGoogle(new AddGoogleMethodRequest { IdToken = "x" })).StatusCode);
    }

    [Fact]
    public async Task AddEmail_WithTheRightCode_AttachesIt_AndFillsAnEmptyDisplayAddress()
    {
        var (account, _) = await SignedInAsync(SignInProviders.Amazon, "amzn-1", null);
        var code = await SendCodeAsync("new@example.com");

        var methods = MethodsBody(await _sut.AddEmail(new AddEmailMethodRequest { Email = " New@Example.com ", Code = code }), 201);

        Assert.Equal("new@example.com", methods.Single(m => m.Provider == "email").Email);
        Assert.Equal("new@example.com", (await _accounts.GetByIdAsync(account.Id))!.Email);
    }

    [Fact]
    public async Task AddEmail_WrongOrExpiredCode_Is400WithTheSameCodesAsSignIn()
    {
        await SignedInAsync(SignInProviders.Amazon, "amzn-1", null);
        var code = await SendCodeAsync("new@example.com");

        var wrong = Assert.IsAssignableFrom<ObjectResult>(await _sut.AddEmail(new AddEmailMethodRequest
        { Email = "new@example.com", Code = code == "000000" ? "111111" : "000000" }));
        var unknown = Assert.IsAssignableFrom<ObjectResult>(await _sut.AddEmail(new AddEmailMethodRequest { Email = "never@example.com", Code = "123456" }));

        Assert.Equal(400, wrong.StatusCode);
        Assert.Equal("code_mismatch", Prop(wrong.Value!, "error"));
        Assert.Equal(4, Prop(wrong.Value!, "attemptsLeft"));
        Assert.Equal(400, unknown.StatusCode);
        Assert.Equal("code_expired", Prop(unknown.Value!, "error"));
    }

    [Fact]
    public async Task AddWeb_WithTheMatchingVerifier_AttachesTheProviderMethod()
    {
        var (account, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("a@example.com"), "a@example.com");
        var (verifier, challenge) = Pkce();
        var handoff = await _web.SaveHandoffAsync(new WebAuthHandoff("microsoft", "ms-new", "m@example.com", "M", challenge));

        var methods = MethodsBody(await _sut.AddWeb(new AddWebMethodRequest { Handoff = handoff, CodeVerifier = verifier }), 201);

        Assert.Contains(methods, m => m.Provider == "microsoft" && m.Email == "m@example.com");
        Assert.Equal(account.Id, (await _methods.FindAsync("microsoft", "ms-new"))!.UserAccountId);
    }

    [Fact]
    public async Task AddWeb_WrongVerifierReusedOrMissingHandoff_Is400HandoffInvalid()
    {
        await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("a@example.com"), "a@example.com");
        var (verifier, challenge) = Pkce();
        var handoff = await _web.SaveHandoffAsync(new WebAuthHandoff("amazon", "amzn-9", null, null, challenge));

        var wrong = await _sut.AddWeb(new AddWebMethodRequest { Handoff = handoff, CodeVerifier = Pkce().Verifier });
        var reused = await _sut.AddWeb(new AddWebMethodRequest { Handoff = handoff, CodeVerifier = verifier });
        var none = await _sut.AddWeb(new AddWebMethodRequest());

        foreach (var r in new[] { wrong, reused, none })
        {
            var obj = Assert.IsAssignableFrom<ObjectResult>(r);
            Assert.Equal(400, obj.StatusCode);
            Assert.Equal("handoff_invalid", Prop(obj.Value!, "error"));
        }
        Assert.Null(await _methods.FindAsync("amazon", "amzn-9"));
    }

    private static (string Verifier, string Challenge) Pkce()
    {
        var verifier = Convert.ToBase64String(System.Security.Cryptography.RandomNumberGenerator.GetBytes(32)).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var challenge = Convert.ToBase64String(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.ASCII.GetBytes(verifier)))
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
        return (verifier, challenge);
    }

    [Fact]
    public async Task AddMethodOfAnotherAccount_Is409WithAMergeTicket_AndNothingMoves()
    {
        var (current, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var other = await _accounts.GetOrCreateBySignInAsync(SignInProviders.Amazon, "amzn-other", "y@example.com", "Y");
        await _alexa.IssueAsync(other.Id);
        await _accounts.SetDesignatedHouseholdAsync(other.Id, Guid.NewGuid());
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("g-other", "g@example.com", "G"));
        await _methods.TryAddAsync(new SignInMethod { Id = Guid.NewGuid(), Provider = "google", Subject = "g-other", UserAccountId = other.Id, AddedAt = DateTimeOffset.UtcNow });
        UseBearer(await _sessions.IssueAsync(current.Id, "d"));

        var result = await _sut.AddGoogle(new AddGoogleMethodRequest { IdToken = "id-tok" });

        var conflict = Assert.IsType<ConflictObjectResult>(result);
        var body = conflict.Value!;
        Assert.Equal("belongs_to_other_account", Prop(body, "error"));
        var ticket = (string)Prop(body, "mergeTicket");
        Assert.Equal(new MergeTicket(current.Id, other.Id), await _web.ConsumeMergeTicketAsync(ticket));
        var otherSummary = Prop(body, "otherAccount");
        // Amazon's profile address is whatever that profile says, so it is not shown: the app names
        // the providers instead.
        Assert.Null(Prop(otherSummary, "email"));
        Assert.Equal(new[] { "amazon", "google" }, ((List<string>)Prop(otherSummary, "providers")).Order().ToArray());
        Assert.True((bool)Prop(otherSummary, "alexaLinked"));
        Assert.True((bool)Prop(otherSummary, "hasVoiceList"));
        var currentSummary = Prop(body, "currentAccount");
        Assert.False((bool)Prop(currentSummary, "alexaLinked"));
        Assert.False((bool)Prop(currentSummary, "hasVoiceList"));
        // Nothing moved.
        Assert.Equal(other.Id, (await _methods.FindAsync("google", "g-other"))!.UserAccountId);
        Assert.Single(await _methods.ListForAccountAsync(current.Id));
    }

    [Fact]
    public async Task TheMergeOffer_ShowsAnAddressOnlyWhenItWasProved()
    {
        var (current, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        // Another account: Microsoft (profile address, unproved) plus an emailed-code method.
        var other = await _accounts.GetOrCreateBySignInAsync(SignInProviders.Microsoft, "ms-other", "claimed@example.com", "Y");
        await _methods.TryAddAsync(new SignInMethod { Id = Guid.NewGuid(), Provider = "email", Subject = SignInMethod.SubjectForEmail("proved@example.com"), UserAccountId = other.Id, Email = "proved@example.com", AddedAt = DateTimeOffset.UtcNow });
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("g-other", "g@example.com", "G"));
        await _methods.TryAddAsync(new SignInMethod { Id = Guid.NewGuid(), Provider = "google", Subject = "g-other", UserAccountId = other.Id, AddedAt = DateTimeOffset.UtcNow });
        UseBearer(await _sessions.IssueAsync(current.Id, "d"));

        var body = Assert.IsType<ConflictObjectResult>(await _sut.AddGoogle(new AddGoogleMethodRequest { IdToken = "id-tok" })).Value!;

        Assert.Equal("proved@example.com", Prop(Prop(body, "otherAccount"), "email"));
    }

    [Fact]
    public async Task APreFeatureGoogleAccount_IsOfferedWithNoAddress_ItsStoredAddressWasNeverVerified()
    {
        var (current, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var db = new SQLiteAsyncConnection(_dbPath);
        await db.CreateTableAsync<UserAccount>();
        await db.InsertAsync(new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "legacy-sub", Email = "unverified@example.com", Name = "Old", CreatedAt = DateTimeOffset.UtcNow });
        // Its own sign-in has not happened yet: the lazy list/read-through writes the method row.
        var legacy = (await db.Table<UserAccount>().Where(a => a.GoogleSubject == "legacy-sub").FirstAsync());
        await new SignInMethodService(_methods).ListAsync(legacy);
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("legacy-sub", "g@example.com", "G"));
        UseBearer(await _sessions.IssueAsync(current.Id, "d"));

        var body = Assert.IsType<ConflictObjectResult>(await _sut.AddGoogle(new AddGoogleMethodRequest { IdToken = "id-tok" })).Value!;

        Assert.Null(Prop(Prop(body, "otherAccount"), "email"));
        Assert.Equal(new[] { "google" }, ((List<string>)Prop(Prop(body, "otherAccount"), "providers")).ToArray());
    }

    [Fact]
    public async Task AMicrosoftOnlyOtherAccount_IsOfferedWithNoAddress_OnlyTheProvider()
    {
        var (current, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        await _accounts.GetOrCreateBySignInAsync(SignInProviders.Microsoft, "ms-other", "victim-lookalike@example.com", "Y");
        var (verifier, challenge) = Pkce();
        var handoff = await _web.SaveHandoffAsync(new WebAuthHandoff("microsoft", "ms-other", null, null, challenge));
        UseBearer(await _sessions.IssueAsync(current.Id, "d"));

        var body = Assert.IsType<ConflictObjectResult>(await _sut.AddWeb(new AddWebMethodRequest { Handoff = handoff, CodeVerifier = verifier })).Value!;

        var other = Prop(body, "otherAccount");
        Assert.Null(Prop(other, "email"));
        Assert.Equal(new[] { "microsoft" }, ((List<string>)Prop(other, "providers")).ToArray());
    }

    // ── A Google identity held only as another account's legacy GoogleSubject ─────────

    private async Task<UserAccount> LegacyOnlyGoogleAccountAsync(string subject)
    {
        var db = new SQLiteAsyncConnection(_dbPath);
        await db.CreateTableAsync<UserAccount>();
        var legacy = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = subject, Email = "old@example.com", Name = "Old", CreatedAt = DateTimeOffset.UtcNow };
        await db.InsertAsync(legacy);
        Assert.Null(await _methods.FindAsync(SignInProviders.Google, subject)); // no method row: the backfill has not run
        return legacy;
    }

    [Fact]
    public async Task AddGoogle_HeldOnlyAsAnotherAccountsLegacySubject_Is409WithAMergeTicket_NotAPlainAttach()
    {
        var legacy = await LegacyOnlyGoogleAccountAsync("legacy-sub");
        await _alexa.IssueAsync(legacy.Id);
        var (current, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("legacy-sub", "old@example.com", "Old"));

        var result = await _sut.AddGoogle(new AddGoogleMethodRequest { IdToken = "id-tok" });

        var body = Assert.IsType<ConflictObjectResult>(result).Value!;
        Assert.Equal("belongs_to_other_account", Prop(body, "error"));
        Assert.Equal(new MergeTicket(current.Id, legacy.Id), await _web.ConsumeMergeTicketAsync((string)Prop(body, "mergeTicket")));
        Assert.True((bool)Prop(Prop(body, "otherAccount"), "alexaLinked"));
        // Nothing moved: the legacy account keeps its identity, the current one has no Google method.
        Assert.Equal("legacy-sub", (await _accounts.GetByIdAsync(legacy.Id))!.GoogleSubject);
        Assert.DoesNotContain(await _methods.ListForAccountAsync(current.Id), m => m.Provider == "google");
    }

    [Fact]
    public async Task ConfirmingTheMergeOfALegacyOnlyGoogleAccount_KeepsThatGoogleIdentityOnTheTarget()
    {
        var legacy = await LegacyOnlyGoogleAccountAsync("legacy-sub");
        var (current, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("legacy-sub", "old@example.com", "Old"));
        var conflict = Assert.IsType<ConflictObjectResult>(await _sut.AddGoogle(new AddGoogleMethodRequest { IdToken = "id-tok" }));
        var ticket = (string)Prop(conflict.Value!, "mergeTicket");

        Assert.IsType<OkObjectResult>(await _sut.Merge(new MergeRequest { MergeTicket = ticket }));

        Assert.Null(await _accounts.GetByIdAsync(legacy.Id));
        Assert.Equal(current.Id, (await _accounts.GetOrCreateBySignInAsync(SignInProviders.Google, "legacy-sub", "old@example.com", "Old")).Id);
    }

    [Fact]
    public async Task AddGoogle_TheCallersOwnLegacySubject_StillJustAttaches()
    {
        var db = new SQLiteAsyncConnection(_dbPath);
        await db.CreateTableAsync<UserAccount>();
        var mine = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "my-legacy", Email = "me@example.com", Name = "Me", CreatedAt = DateTimeOffset.UtcNow };
        await db.InsertAsync(mine);
        UseBearer(await _sessions.IssueAsync(mine.Id, "d"));
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("my-legacy", "me@example.com", "Me"));

        var result = Assert.IsAssignableFrom<ObjectResult>(await _sut.AddGoogle(new AddGoogleMethodRequest { IdToken = "id-tok" }));

        Assert.Equal(201, result.StatusCode);
    }

    [Fact]
    public async Task TwoDifferentMethodsWithTheSameAddress_StayTwoSeparateAccounts_NeverMatchedByEmail()
    {
        var (current, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("same@example.com"), "same@example.com");
        // A Microsoft account that shows the same address, held by someone else.
        var other = await _accounts.GetOrCreateBySignInAsync(SignInProviders.Microsoft, "ms-same-address", "same@example.com", "M");
        var (verifier, challenge) = Pkce();
        var mine = await _web.SaveHandoffAsync(new WebAuthHandoff("microsoft", "ms-mine", "same@example.com", null, challenge));

        var result = await _sut.AddWeb(new AddWebMethodRequest { Handoff = mine, CodeVerifier = verifier });

        MethodsBody(result, 201); // a different method (different subject) simply attaches
        Assert.Equal(current.Id, (await _methods.FindAsync("microsoft", "ms-mine"))!.UserAccountId);
        Assert.Equal(other.Id, (await _methods.FindAsync("microsoft", "ms-same-address"))!.UserAccountId);
    }

    [Fact]
    public async Task AMethodPointingAtADeletedAccount_IsReplaced_NotMergedWithNothing()
    {
        var (current, _) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        await _methods.TryAddAsync(new SignInMethod { Id = Guid.NewGuid(), Provider = "amazon", Subject = "amzn-orphan", UserAccountId = Guid.NewGuid(), AddedAt = DateTimeOffset.UtcNow });
        var (verifier, challenge) = Pkce();
        var handoff = await _web.SaveHandoffAsync(new WebAuthHandoff("amazon", "amzn-orphan", null, null, challenge));

        MethodsBody(await _sut.AddWeb(new AddWebMethodRequest { Handoff = handoff, CodeVerifier = verifier }), 201);

        Assert.Equal(current.Id, (await _methods.FindAsync("amazon", "amzn-orphan"))!.UserAccountId);
    }

    // ── POST /users/me/merge (T040) ───────────────────────────────────────────

    private async Task<(UserAccount Target, UserAccount Source, string TargetToken, string SourceToken)> MergeSetupAsync()
    {
        var (target, targetToken) = await SignedInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var source = await _accounts.GetOrCreateBySignInAsync(SignInProviders.Amazon, "amzn-y", "y@example.com", "Y");
        var sourceToken = await _sessions.IssueAsync(source.Id, "other-phone");
        UseBearer(targetToken);
        return (target, source, targetToken, sourceToken);
    }

    [Fact]
    public async Task Merge_WithAValidTicketForThisAccount_Is200WithTheMergedSummary()
    {
        var (target, source, _, _) = await MergeSetupAsync();
        await _alexa.IssueAsync(source.Id);
        var ticket = await _web.SaveMergeTicketAsync(new MergeTicket(target.Id, source.Id));

        var result = await _sut.Merge(new MergeRequest { MergeTicket = ticket });

        var ok = Assert.IsType<OkObjectResult>(result);
        var methods = (List<SignInMethodDto>)Prop(ok.Value!, "methods");
        Assert.Equal(new[] { "email", "amazon" }, methods.Select(m => m.Provider).ToArray());
        Assert.True((bool)Prop(ok.Value!, "alexaLinked"));
        Assert.Null(await _accounts.GetByIdAsync(source.Id));
    }

    [Fact]
    public async Task AfterAMerge_EitherMethodSignsInToTheTarget_AndTheOtherDevicesSessionResolvesToIt()
    {
        var (target, source, _, sourceToken) = await MergeSetupAsync();
        var ticket = await _web.SaveMergeTicketAsync(new MergeTicket(target.Id, source.Id));

        await _sut.Merge(new MergeRequest { MergeTicket = ticket });

        Assert.Equal(target.Id, (await _accounts.GetOrCreateBySignInAsync("amazon", "amzn-y", null, null)).Id);
        Assert.Equal(target.Id, (await _accounts.GetOrCreateBySignInAsync("email", SignInMethod.SubjectForEmail("x@example.com"), null, null)).Id);
        Assert.Equal(target.Id, await _sessions.ResolveAccountAsync(sourceToken));
    }

    [Fact]
    public async Task Merge_TicketIssuedToADifferentAccount_Is400_AndNothingMerges()
    {
        var (target, source, _, _) = await MergeSetupAsync();
        var stranger = await _accounts.GetOrCreateBySignInAsync(SignInProviders.Microsoft, "ms-stranger", null, null);
        var strangerToken = await _sessions.IssueAsync(stranger.Id, "d");
        var ticket = await _web.SaveMergeTicketAsync(new MergeTicket(target.Id, source.Id)); // issued to target
        UseBearer(strangerToken); // a different signed-in account tries to use it

        var result = await _sut.Merge(new MergeRequest { MergeTicket = ticket });

        var bad = Assert.IsAssignableFrom<ObjectResult>(result);
        Assert.Equal(400, bad.StatusCode);
        Assert.Equal("ticket_invalid", Prop(bad.Value!, "error"));
        Assert.NotNull(await _accounts.GetByIdAsync(source.Id));
        Assert.Single(await _methods.ListForAccountAsync(target.Id));
    }

    [Fact]
    public async Task Merge_UsedExpiredOrMissingTicket_Is400()
    {
        var (target, source, _, _) = await MergeSetupAsync();
        var used = await _web.SaveMergeTicketAsync(new MergeTicket(target.Id, source.Id));
        await _sut.Merge(new MergeRequest { MergeTicket = used });
        var expired = await _web.SaveMergeTicketAsync(new MergeTicket(target.Id, Guid.NewGuid()), TimeSpan.FromMilliseconds(1));
        await Task.Delay(50);

        foreach (var request in new[]
        {
            new MergeRequest { MergeTicket = used },
            new MergeRequest { MergeTicket = expired },
            new MergeRequest { MergeTicket = "never-issued" },
            new MergeRequest(),
        })
        {
            var bad = Assert.IsAssignableFrom<ObjectResult>(await _sut.Merge(request));
            Assert.Equal(400, bad.StatusCode);
            Assert.Equal("ticket_invalid", Prop(bad.Value!, "error"));
        }
    }

    [Fact]
    public async Task Merge_RequiresABearerToken()
    {
        _sut.ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() };

        Assert.Equal(401, Assert.IsAssignableFrom<ObjectResult>(await _sut.Merge(new MergeRequest { MergeTicket = "x" })).StatusCode);
    }
}
