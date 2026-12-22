using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Covers the by-identity poll — the only mode <see cref="LinkStatusController"/>
/// still supports after the nonce/PKCE redirect-exchange and resume-poll modes (and
/// <c>POST /link-status</c>, <c>GET /alexa/linked</c>) were removed as dead code (spec 013 design
/// doc decision 3 — CLAUDE.md documented the client no longer calls them).</summary>
public class LinkStatusControllerTests
{
    private readonly Mock<IAppSessionTokenRepository> _sessions = new();
    private readonly Mock<IUserAccountRepository> _accounts = new();
    private readonly Mock<IAlexaOAuthTokenRepository> _alexaTokens = new();
    private readonly Mock<IHouseholdRepository> _households = new();
    private readonly Mock<IGoogleIdentityService> _google = new();
    private readonly Mock<IDeviceAuthenticator> _devices = TestDevices.AllowAll();
    private readonly LinkStatusController _sut;

    public LinkStatusControllerTests()
    {
        _sut = new LinkStatusController(
            _sessions.Object, _accounts.Object, _alexaTokens.Object, _households.Object, _google.Object,
            NullLogger<LinkStatusController>.Instance,
            _devices.Object);
        _sessions.Setup(s => s.IssueAsync(It.IsAny<Guid>(), It.IsAny<string?>())).ReturnsAsync("session-token-abc");
    }

    private UserAccount Account(Guid? id = null, Guid? designated = null, string subject = "sub-1") => new()
    {
        Id = id ?? Guid.NewGuid(),
        GoogleSubject = subject,
        Email = "alice@example.com",
        Name = "Alice",
        DesignatedHouseholdId = designated
    };

    private static LinkStatusResponse Linked(IActionResult result) => Assert.IsType<LinkStatusResponse>(Assert.IsType<OkObjectResult>(result).Value);

    [Fact]
    public async Task ByIdentity_ExistingLink_ReturnsLinkedWithSessionToken()
    {
        var accountId = Guid.NewGuid();
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("sub-1", "alice@example.com", "Alice"));
        _accounts.Setup(a => a.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);

        var result = await _sut.Poll(new LinkStatusController.PollRequest { GoogleIdToken = "id-tok" });

        var body = Linked(result);
        Assert.Equal("linked", body.Status);
        Assert.Equal("session-token-abc", body.SessionToken);
    }

    [Fact]
    public async Task ByIdentity_WithOwnedOriginatingList_DesignatesItAsTheVoiceList()
    {
        var accountId = Guid.NewGuid();
        var listId = Guid.NewGuid();
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("sub-1", "alice@example.com", "Alice"));
        _accounts.Setup(a => a.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(Account(accountId));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);
        _households.Setup(h => h.GetByIdAsync(listId)).ReturnsAsync(new Household { Id = listId, Name = "Groceries", OwnerDeviceId = "device-1" });

        var result = await _sut.Poll(new LinkStatusController.PollRequest
        {
            GoogleIdToken = "id-tok",
            OriginatingListId = listId,
            OriginatingListName = "Groceries",
            DeviceId = "device-1",
        });

        var body = Linked(result);
        Assert.Equal("auto", body.VoiceListSet);
        _accounts.Verify(a => a.SetDesignatedHouseholdAsync(accountId, listId), Times.Once);
    }

    [Fact]
    public async Task ByIdentity_WithUnownedOriginatingList_SkipsDesignation()
    {
        var accountId = Guid.NewGuid();
        var listId = Guid.NewGuid();
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("sub-1", "alice@example.com", "Alice"));
        _accounts.Setup(a => a.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(Account(accountId));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);
        _households.Setup(h => h.GetByIdAsync(listId)).ReturnsAsync(new Household { Id = listId, Name = "Groceries", OwnerDeviceId = "someone-else" });

        var result = await _sut.Poll(new LinkStatusController.PollRequest
        {
            GoogleIdToken = "id-tok", OriginatingListId = listId, DeviceId = "device-1",
        });

        Assert.Equal("not_owner", Linked(result).DesignationSkipped);
        _accounts.Verify(a => a.SetDesignatedHouseholdAsync(It.IsAny<Guid>(), It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task ByIdentity_LocalOnlyOriginatingList_ReturnsPendingLocal()
    {
        // The originating list is local-only — the server has never seen it (households.GetByIdAsync
        // returns null). Must not create an empty household; the client completes designation
        // through the normal seeding path instead (see BuildLinkedResponseAsync's remarks).
        var accountId = Guid.NewGuid();
        var listId = Guid.NewGuid();
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("sub-1", "alice@example.com", "Alice"));
        _accounts.Setup(a => a.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(Account(accountId));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);
        _households.Setup(h => h.GetByIdAsync(listId)).ReturnsAsync((Household?)null);

        var result = await _sut.Poll(new LinkStatusController.PollRequest
        {
            GoogleIdToken = "id-tok", OriginatingListId = listId, DeviceId = "device-1",
        });

        Assert.Equal("pending_local", Linked(result).VoiceListSet);
        Assert.Null(Linked(result).DesignationSkipped);
        _accounts.Verify(a => a.SetDesignatedHouseholdAsync(It.IsAny<Guid>(), It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task ByIdentity_PassesDeviceIdToIssueAsync_SoRepeatedPollsDontAccumulateTokens()
    {
        // Every by-identity poll (including a repeat "Check connection"/"Try again" tap on an
        // already-linked account) mints a session token; without device-scoped revocation those
        // pile up forever since AppSessionToken has no expiry.
        var accountId = Guid.NewGuid();
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("sub-1", "alice@example.com", "Alice"));
        _accounts.Setup(a => a.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(Account(accountId));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);

        await _sut.Poll(new LinkStatusController.PollRequest { GoogleIdToken = "id-tok", DeviceId = "device-1" });

        _sessions.Verify(s => s.IssueAsync(accountId, "device-1"), Times.Once);
    }

    [Fact]
    public async Task ByIdentity_NoLink_ReturnsNotLinked()
    {
        var accountId = Guid.NewGuid();
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("sub-1", "alice@example.com", "Alice"));
        _accounts.Setup(a => a.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(false);

        var result = await _sut.Poll(new LinkStatusController.PollRequest { GoogleIdToken = "id-tok" });

        Assert.Equal("not_linked", Linked(result).Status);
    }

    [Fact]
    public async Task ByIdentity_NoLinkButARevokedOne_SaysItWasPreviouslyLinked()
    {
        var accountId = Guid.NewGuid();
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("sub-1", "alice@example.com", "Alice"));
        _accounts.Setup(a => a.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(false);
        _alexaTokens.Setup(t => t.WasEverLinkedAsync(accountId)).ReturnsAsync(true);

        var body = Linked(await _sut.Poll(new LinkStatusController.PollRequest { GoogleIdToken = "id-tok" }));

        Assert.Equal("not_linked", body.Status);
        Assert.True(body.AlexaPreviouslyLinked);
    }

    [Fact]
    public async Task ByIdentity_InvalidToken_Returns401()
    {
        _google.Setup(g => g.ValidateIdTokenAsync("bad")).ThrowsAsync(new InvalidOperationException("nope"));

        var result = await _sut.Poll(new LinkStatusController.PollRequest { GoogleIdToken = "bad" });

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status401Unauthorized, problem.StatusCode);
    }

    [Fact]
    public async Task MissingGoogleIdToken_Returns400()
    {
        var result = await _sut.Poll(new LinkStatusController.PollRequest());

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status400BadRequest, problem.StatusCode);
    }

    [Fact]
    public void Poll_BindsFromBodyOnly_AndIsNotReachableByGet()
    {
        var method = typeof(LinkStatusController).GetMethod(nameof(LinkStatusController.Poll))!;

        // Routed as POST /link-status/poll — never GET, so nothing lands in the access log.
        Assert.Null(method.GetCustomAttributes(typeof(Microsoft.AspNetCore.Mvc.HttpGetAttribute), false).Cast<Microsoft.AspNetCore.Mvc.HttpGetAttribute>().FirstOrDefault());
        var post = Assert.Single(method.GetCustomAttributes(typeof(Microsoft.AspNetCore.Mvc.HttpPostAttribute), false).Cast<Microsoft.AspNetCore.Mvc.HttpPostAttribute>());
        Assert.Equal("/link-status/poll", post.Template);

        var param = Assert.Single(method.GetParameters());
        Assert.NotNull(param.GetCustomAttributes(typeof(Microsoft.AspNetCore.Mvc.FromBodyAttribute), false).FirstOrDefault());
    }

    // ── spec 030 T028: poll by account (Authorization: Bearer) ───────────────

    private void UseBearer(string token)
    {
        var ctx = new DefaultHttpContext();
        ctx.Request.Headers.Authorization = $"Bearer {token}";
        _sut.ControllerContext = new ControllerContext { HttpContext = ctx };
    }

    [Fact]
    public async Task ByBearer_Linked_ReturnsLinkedForThatAccount_WithoutMintingAnotherSessionToken()
    {
        var accountId = Guid.NewGuid();
        _sessions.Setup(s => s.ResolveAccountAsync("bearer-1")).ReturnsAsync(accountId);
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);
        UseBearer("bearer-1");

        var result = await _sut.Poll(new LinkStatusController.PollRequest { DeviceId = "device-1" });

        var body = Linked(result);
        Assert.Equal("linked", body.Status);
        Assert.True(body.AlexaLinked);
        Assert.True(body.SignedIn);
        Assert.Null(body.SessionToken);
        _sessions.Verify(s => s.IssueAsync(It.IsAny<Guid>(), It.IsAny<string?>()), Times.Never);
        _google.Verify(g => g.ValidateIdTokenAsync(It.IsAny<string>()), Times.Never);
    }

    [Fact]
    public async Task ByBearer_NotLinked_ReturnsNotLinked()
    {
        var accountId = Guid.NewGuid();
        _sessions.Setup(s => s.ResolveAccountAsync("bearer-1")).ReturnsAsync(accountId);
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(false);
        UseBearer("bearer-1");

        var body = Linked(await _sut.Poll(new LinkStatusController.PollRequest()));

        Assert.Equal("not_linked", body.Status);
        Assert.False(body.AlexaLinked);
        Assert.True(body.SignedIn);
    }

    [Fact]
    public async Task ByBearer_NotLinked_SaysWhetherAlexaWasPreviouslyLinked()
    {
        var revoked = Guid.NewGuid();
        var never = Guid.NewGuid();
        _sessions.Setup(s => s.ResolveAccountAsync("bearer-revoked")).ReturnsAsync(revoked);
        _sessions.Setup(s => s.ResolveAccountAsync("bearer-never")).ReturnsAsync(never);
        _accounts.Setup(a => a.GetByIdAsync(revoked)).ReturnsAsync(Account(revoked));
        _accounts.Setup(a => a.GetByIdAsync(never)).ReturnsAsync(Account(never));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(It.IsAny<Guid>())).ReturnsAsync(false);
        _alexaTokens.Setup(t => t.WasEverLinkedAsync(revoked)).ReturnsAsync(true);
        _alexaTokens.Setup(t => t.WasEverLinkedAsync(never)).ReturnsAsync(false);

        UseBearer("bearer-revoked");
        Assert.True(Linked(await _sut.Poll(new LinkStatusController.PollRequest())).AlexaPreviouslyLinked);

        UseBearer("bearer-never");
        Assert.False(Linked(await _sut.Poll(new LinkStatusController.PollRequest())).AlexaPreviouslyLinked);
    }

    [Fact]
    public async Task ByBearer_WithOwnedOriginatingList_AppliesDesignationAsBefore()
    {
        var accountId = Guid.NewGuid();
        var listId = Guid.NewGuid();
        _sessions.Setup(s => s.ResolveAccountAsync("bearer-1")).ReturnsAsync(accountId);
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);
        _households.Setup(h => h.GetByIdAsync(listId)).ReturnsAsync(new Household { Id = listId, Name = "Groceries", OwnerDeviceId = "device-1" });
        UseBearer("bearer-1");

        var body = Linked(await _sut.Poll(new LinkStatusController.PollRequest { OriginatingListId = listId, DeviceId = "device-1" }));

        Assert.Equal("auto", body.VoiceListSet);
        _accounts.Verify(a => a.SetDesignatedHouseholdAsync(accountId, listId), Times.Once);
    }

    [Fact]
    public async Task ByBearer_OwnersDeviceIdWithoutItsSecret_DoesNotDesignate()
    {
        var accountId = Guid.NewGuid();
        var listId = Guid.NewGuid();
        _sessions.Setup(s => s.ResolveAccountAsync("bearer-1")).ReturnsAsync(accountId);
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);
        _households.Setup(h => h.GetByIdAsync(listId)).ReturnsAsync(new Household { Id = listId, Name = "Groceries", OwnerDeviceId = "device-1" });
        _devices.Setup(d => d.VerifyAsync("device-1")).ReturnsAsync(DeviceCheck.WrongSecret);
        UseBearer("bearer-1");

        var body = Linked(await _sut.Poll(new LinkStatusController.PollRequest { OriginatingListId = listId, DeviceId = "device-1" }));

        Assert.Equal("not_owner", body.DesignationSkipped);
        _accounts.Verify(a => a.SetDesignatedHouseholdAsync(It.IsAny<Guid>(), It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task ByBearer_InvalidOrRevokedToken_Returns401()
    {
        _sessions.Setup(s => s.ResolveAccountAsync("stale")).ReturnsAsync((Guid?)null);
        UseBearer("stale");

        var result = await _sut.Poll(new LinkStatusController.PollRequest());

        Assert.Equal(StatusCodes.Status401Unauthorized, Assert.IsType<ObjectResult>(result).StatusCode);
    }

    [Fact]
    public async Task ByBearer_AccountGone_Returns401()
    {
        var accountId = Guid.NewGuid();
        _sessions.Setup(s => s.ResolveAccountAsync("bearer-1")).ReturnsAsync(accountId);
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync((UserAccount?)null);
        UseBearer("bearer-1");

        var result = await _sut.Poll(new LinkStatusController.PollRequest());

        Assert.Equal(StatusCodes.Status401Unauthorized, Assert.IsType<ObjectResult>(result).StatusCode);
    }

    [Fact]
    public async Task ByBearer_WhenAGoogleIdTokenIsAlsoSent_TheGooglePathIsUnchanged()
    {
        var accountId = Guid.NewGuid();
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("sub-1", "alice@example.com", "Alice"));
        _accounts.Setup(a => a.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);
        UseBearer("whatever");

        var body = Linked(await _sut.Poll(new LinkStatusController.PollRequest { GoogleIdToken = "id-tok" }));

        Assert.Equal("session-token-abc", body.SessionToken);
        _sessions.Verify(s => s.ResolveAccountAsync(It.IsAny<string>()), Times.Never);
    }
}
