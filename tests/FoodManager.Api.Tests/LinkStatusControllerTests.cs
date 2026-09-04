using System.Security.Cryptography;
using System.Text;
using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

public class LinkStatusControllerTests
{
    private const string Verifier = "connect-verifier-0123456789-abcdefghijklmnopqrstuvwxyz";

    private readonly Mock<IConnectAttemptRepository> _attempts = new();
    private readonly Mock<IAppSessionTokenRepository> _sessions = new();
    private readonly Mock<IUserAccountRepository> _accounts = new();
    private readonly Mock<IAlexaOAuthTokenRepository> _alexaTokens = new();
    private readonly Mock<IHouseholdRepository> _households = new();
    private readonly Mock<IMembershipRepository> _memberships = new();
    private readonly Mock<IGoogleIdentityService> _google = new();
    private readonly LinkStatusController _sut;

    public LinkStatusControllerTests()
    {
        _sut = new LinkStatusController(
            _attempts.Object, _sessions.Object, _accounts.Object, _alexaTokens.Object,
            _households.Object, _memberships.Object, _google.Object,
            NullLogger<LinkStatusController>.Instance);
        _sessions.Setup(s => s.IssueAsync(It.IsAny<Guid>(), It.IsAny<string?>())).ReturnsAsync("session-token-abc");
    }

    private static string S256(string v)
    {
        var hash = SHA256.HashData(Encoding.ASCII.GetBytes(v));
        return Convert.ToBase64String(hash).TrimEnd('=').Replace('+', '-').Replace('/', '_');
    }

    private ConnectAttempt Attempt(
        string nonce = "n1",
        Guid? userAccountId = null,
        Guid? originatingListId = null,
        string? originatingListName = null,
        string deviceId = "device-1",
        string? initiatingSubject = null,
        DateTimeOffset? expiresAt = null,
        DateTimeOffset? consumedAt = null) => new()
    {
        Nonce = nonce,
        CodeChallenge = S256(Verifier),
        UserAccountId = userAccountId,
        OriginatingListId = originatingListId,
        OriginatingListName = originatingListName,
        OriginatingDeviceId = deviceId,
        InitiatingGoogleSubject = initiatingSubject,
        CreatedAt = DateTimeOffset.UtcNow.AddMinutes(-1),
        ExpiresAt = expiresAt ?? DateTimeOffset.UtcNow.AddMinutes(14),
        ConsumedAt = consumedAt
    };

    private UserAccount Account(Guid? id = null, Guid? designated = null, string subject = "sub-1") => new()
    {
        Id = id ?? Guid.NewGuid(),
        GoogleSubject = subject,
        Email = "alice@example.com",
        Name = "Alice",
        DesignatedHouseholdId = designated
    };

    private Task<IActionResult> Poll(string? nonce, string? code = null, string? codeVerifier = null, string? googleIdToken = null) =>
        _sut.Poll(new LinkStatusController.PollRequest { Nonce = nonce, Code = code, CodeVerifier = codeVerifier, GoogleIdToken = googleIdToken });

    private static LinkStatusResponse Linked(IActionResult result) => Assert.IsType<LinkStatusResponse>(Assert.IsType<OkObjectResult>(result).Value);
    private static LinkStatusSimpleResponse Simple(IActionResult result) => Assert.IsType<LinkStatusSimpleResponse>(Assert.IsType<OkObjectResult>(result).Value);

    // ── redirect-exchange ────────────────────────────────────────────────────

    [Fact]
    public async Task RedirectExchange_BoundAttempt_ReturnsLinkedWithSessionTokenAndEmail()
    {
        var accountId = Guid.NewGuid();
        var listId = Guid.NewGuid();
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", accountId, listId, "Groceries"));
        _attempts.Setup(a => a.TryConsumeAsync("n1")).ReturnsAsync(
            new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.Consumed, Attempt("n1", accountId, listId, "Groceries")));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));
        _households.Setup(h => h.GetByIdAsync(listId)).ReturnsAsync(new Household { Id = listId, Name = "Groceries", OwnerDeviceId = "device-1" });

        var result = await Poll("n1", "the-code", Verifier, null);

        var body = Linked(result);
        Assert.Equal("linked", body.Status);
        Assert.Equal("session-token-abc", body.SessionToken);
        Assert.Equal("alice@example.com", body.Email);
        Assert.Equal("auto", body.VoiceListSet);
        _sessions.Verify(s => s.IssueAsync(accountId), Times.Once);
    }

    // ── resume-poll ──────────────────────────────────────────────────────────

    [Fact]
    public async Task ResumePoll_UnboundAttempt_ReturnsPending()
    {
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", userAccountId: null));

        var result = await Poll("n1", null, Verifier, null);

        Assert.Equal("pending", Simple(result).Status);
    }

    [Fact]
    public async Task ResumePoll_WithoutCodeVerifier_Returns400InvalidGrant_AndNeverConsumes()
    {
        // F1: a caller holding only the nonce (the OAuth `state`, not secret) must never be minted
        // a write-capable session token for the victim's account.
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", Guid.NewGuid()));

        var result = await Poll("n1", null, null, null);

        var bad = Assert.IsType<BadRequestObjectResult>(result);
        Assert.Equal("invalid_grant", Assert.IsType<LinkStatusGrantErrorResponse>(bad.Value).Error);
        _attempts.Verify(a => a.TryConsumeAsync(It.IsAny<string>()), Times.Never);
        _sessions.Verify(s => s.IssueAsync(It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task ResumePoll_WithMismatchedCodeVerifier_Returns400InvalidGrant()
    {
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", Guid.NewGuid()));

        var result = await Poll("n1", null, "not-the-verifier", null);

        var bad = Assert.IsType<BadRequestObjectResult>(result);
        Assert.Equal("invalid_grant", Assert.IsType<LinkStatusGrantErrorResponse>(bad.Value).Error);
    }

    [Fact]
    public async Task ResumePoll_AfterBinding_ReturnsLinkedWithoutAnyCode()
    {
        var accountId = Guid.NewGuid();
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", accountId));
        _attempts.Setup(a => a.TryConsumeAsync("n1")).ReturnsAsync(
            new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.Consumed, Attempt("n1", accountId)));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));

        var result = await Poll("n1", null, Verifier, null);

        var body = Linked(result);
        Assert.Equal("linked", body.Status);
        Assert.Equal("session-token-abc", body.SessionToken);
        Assert.Equal("prompt", body.VoiceListSet);
    }

    // ── by-identity ──────────────────────────────────────────────────────────

    [Fact]
    public async Task ByIdentity_ExistingLink_ReturnsLinkedWithSessionToken()
    {
        var accountId = Guid.NewGuid();
        _google.Setup(g => g.ValidateIdTokenAsync("id-tok")).ReturnsAsync(("sub-1", "alice@example.com", "Alice"));
        _accounts.Setup(a => a.GetOrCreateByGoogleSubjectAsync("sub-1", "alice@example.com", "Alice")).ReturnsAsync(Account(accountId));
        _alexaTokens.Setup(t => t.HasActiveTokenAsync(accountId)).ReturnsAsync(true);

        var result = await Poll(null, null, null, "id-tok");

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

        var result = await Poll(null, null, null, "id-tok");

        Assert.Equal("not_linked", Assert.IsType<LinkStatusResponse>(Assert.IsType<OkObjectResult>(result).Value).Status);
    }

    [Fact]
    public async Task ByIdentity_InvalidToken_Returns401()
    {
        _google.Setup(g => g.ValidateIdTokenAsync("bad")).ThrowsAsync(new InvalidOperationException("nope"));

        var result = await Poll(null, null, null, "bad");

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status401Unauthorized, problem.StatusCode);
    }

    // ── failure matrix ───────────────────────────────────────────────────────

    [Fact]
    public async Task UnknownNonce_Returns404Unknown()
    {
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync((ConnectAttempt?)null);

        var result = await Poll("n1", null, null, null);

        var nf = Assert.IsType<NotFoundObjectResult>(result);
        Assert.Equal("unknown", Assert.IsType<LinkStatusSimpleResponse>(nf.Value).Status);
    }

    [Fact]
    public async Task ExpiredUnboundNonce_Returns410_AndNeverConsumes()
    {
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(
            Attempt("n1", userAccountId: null, expiresAt: DateTimeOffset.UtcNow.AddSeconds(-1)));

        var result = await Poll("n1", "code", Verifier, null);

        var gone = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status410Gone, gone.StatusCode);
        _attempts.Verify(a => a.TryConsumeAsync(It.IsAny<string>()), Times.Never);
        _sessions.Verify(s => s.IssueAsync(It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task PkceMismatch_Returns400InvalidGrant()
    {
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", Guid.NewGuid()));

        var result = await Poll("n1", "code", "the-wrong-verifier", null);

        var bad = Assert.IsType<BadRequestObjectResult>(result);
        Assert.Equal("invalid_grant", Assert.IsType<LinkStatusGrantErrorResponse>(bad.Value).Error);
    }

    [Fact]
    public async Task ConsumedNonce_SecondCall_ReturnsLinkedIdempotentlyWithoutNewToken()
    {
        var accountId = Guid.NewGuid();
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", accountId, consumedAt: DateTimeOffset.UtcNow));
        _attempts.Setup(a => a.TryConsumeAsync("n1")).ReturnsAsync(
            new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.AlreadyConsumed, Attempt("n1", accountId, consumedAt: DateTimeOffset.UtcNow)));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));

        var result = await Poll("n1", null, Verifier, null);

        var body = Linked(result);
        Assert.Equal("linked", body.Status);
        Assert.Null(body.SessionToken);
        _sessions.Verify(s => s.IssueAsync(It.IsAny<Guid>()), Times.Never);
    }

    // ── designation rules ────────────────────────────────────────────────────

    [Fact]
    public async Task Designation_NonOwnedList_LinksButSkipsDesignation()
    {
        var accountId = Guid.NewGuid();
        var listId = Guid.NewGuid();
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", accountId, listId, "Groceries"));
        _attempts.Setup(a => a.TryConsumeAsync("n1")).ReturnsAsync(
            new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.Consumed, Attempt("n1", accountId, listId, "Groceries")));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));
        _households.Setup(h => h.GetByIdAsync(listId)).ReturnsAsync(new Household { Id = listId, Name = "Groceries", OwnerDeviceId = "someone-else" });

        var result = await Poll("n1", "code", Verifier, null);

        var body = Linked(result);
        Assert.Equal("not_owner", body.DesignationSkipped);
        Assert.Null(body.VoiceListSet);
        _accounts.Verify(a => a.SetDesignatedHouseholdAsync(It.IsAny<Guid>(), It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task Designation_NoOriginatingList_ReturnsPromptMode()
    {
        var accountId = Guid.NewGuid();
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", accountId));
        _attempts.Setup(a => a.TryConsumeAsync("n1")).ReturnsAsync(
            new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.Consumed, Attempt("n1", accountId)));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));

        var result = await Poll("n1", null, Verifier, null);

        Assert.Equal("prompt", Linked(result).VoiceListSet);
    }

    // PART 3 blocker. The old behaviour created a household here and designated it — but a
    // ConnectAttempt carries no Items or Categories, so the household was created EMPTY, and the
    // client was never told its id, so the local list never recorded a householdId either. The
    // result: Alexa's voice-adds landed in an invisible empty list while the drawer rendered the
    // user's own list as "Alexa is using <name>" (a different list). The server now declines to
    // guess and hands designation back to the client's seeding path.
    [Fact]
    public async Task Designation_LocalOnlyOriginatingList_DefersToClientSeedingPath()
    {
        var accountId = Guid.NewGuid();
        var localListId = Guid.NewGuid();
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", accountId, localListId, "My List"));
        _attempts.Setup(a => a.TryConsumeAsync("n1")).ReturnsAsync(
            new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.Consumed, Attempt("n1", accountId, localListId, "My List")));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));
        _households.Setup(h => h.GetByIdAsync(localListId)).ReturnsAsync((Household?)null);

        var result = await Poll("n1", "code", Verifier, null);

        var body = Linked(result);
        Assert.Equal("linked", body.Status);
        Assert.Equal("pending_local", body.VoiceListSet);
        Assert.Null(body.DesignationSkipped);
        // No empty household, no membership, no designation to an id the client never learns.
        _households.Verify(h => h.CreateAsync(It.IsAny<string>(), It.IsAny<string>()), Times.Never);
        _memberships.Verify(m => m.CreateAsync(It.IsAny<Guid>(), It.IsAny<string>(), It.IsAny<string>()), Times.Never);
        _accounts.Verify(a => a.SetDesignatedHouseholdAsync(It.IsAny<Guid>(), It.IsAny<Guid>()), Times.Never);
    }

    [Fact]
    public async Task Designation_AlreadySharedOriginatingList_StillAutoDesignatesServerSide()
    {
        var accountId = Guid.NewGuid();
        var householdId = Guid.NewGuid();
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", accountId, householdId, "Groceries"));
        _attempts.Setup(a => a.TryConsumeAsync("n1")).ReturnsAsync(
            new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.Consumed, Attempt("n1", accountId, householdId, "Groceries")));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));
        _households.Setup(h => h.GetByIdAsync(householdId))
            .ReturnsAsync(new Household { Id = householdId, Name = "Groceries", OwnerDeviceId = "device-1" });

        var result = await Poll("n1", "code", Verifier, null);

        Assert.Equal("auto", Linked(result).VoiceListSet);
        _accounts.Verify(a => a.SetDesignatedHouseholdAsync(accountId, householdId), Times.Once);
    }

    [Fact]
    public async Task IdentityMismatch_RejectsTokenIssuance_WithoutConsuming_F012_3()
    {
        var accountId = Guid.NewGuid();
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", accountId, initiatingSubject: "sub-OLD"));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId, subject: "sub-1"));

        var result = await Poll("n1", null, Verifier, null);

        var conflict = Assert.IsType<ConflictObjectResult>(result);
        var body = Assert.IsType<LinkStatusIdentityMismatchResponse>(conflict.Value);
        Assert.Equal("identity_mismatch", body.Error);
        // Echoes back only what the caller itself supplied when it created the attempt.
        Assert.Equal("sub-OLD", body.PreviousGoogleSubject);
        // ...and nothing about the *other* account. The caller proved possession of the nonce and
        // the PKCE verifier, which says nothing about being entitled to a third party's email or
        // name; the reconciliation card says "a different account" instead. Gating the email on an
        // initiating-identity match would be vacuous here — this response exists precisely because
        // they do not match.
        Assert.Null(body.Email);
        // No token minted, attempt never consumed.
        _sessions.Verify(s => s.IssueAsync(It.IsAny<Guid>()), Times.Never);
        _attempts.Verify(a => a.TryConsumeAsync(It.IsAny<string>(), It.IsAny<string?>()), Times.Never);
    }

    [Fact]
    public async Task IdentityMatches_CaseInsensitiveEmail_StillIssuesToken_F012_3()
    {
        var accountId = Guid.NewGuid();
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", accountId, initiatingSubject: "ALICE@example.com"));
        _attempts.Setup(a => a.TryConsumeAsync("n1", null)).ReturnsAsync(
            new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.Consumed, Attempt("n1", accountId, initiatingSubject: "ALICE@example.com")));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId, subject: "sub-1"));

        var result = await Poll("n1", null, Verifier, null);

        Assert.IsType<OkObjectResult>(result);
    }

    [Fact]
    public async Task Poll_PassesDeviceIdToConsume_F012_1()
    {
        var accountId = Guid.NewGuid();
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", accountId));
        _attempts.Setup(a => a.TryConsumeAsync("n1", "device-42")).ReturnsAsync(
            new ConnectAttemptConsumeResult(ConnectAttemptConsumeOutcome.Consumed, Attempt("n1", accountId)));
        _accounts.Setup(a => a.GetByIdAsync(accountId)).ReturnsAsync(Account(accountId));

        var result = await _sut.Poll(new LinkStatusController.PollRequest
        {
            Nonce = "n1", CodeVerifier = Verifier, DeviceId = "device-42"
        });

        Assert.IsType<OkObjectResult>(result);
        _attempts.Verify(a => a.TryConsumeAsync("n1", "device-42"), Times.Once);
    }

    // ── POST /link-status (attempt registration) ─────────────────────────────

    [Fact]
    public async Task CreateAttempt_PersistsAttempt()
    {
        var result = await _sut.CreateAttempt(new LinkStatusController.CreateConnectAttemptRequest
        {
            Nonce = "n1", CodeChallenge = "chal", DeviceId = "device-1", OriginatingListId = Guid.NewGuid(), OriginatingListName = "Groceries"
        });

        Assert.IsType<OkObjectResult>(result);
        _attempts.Verify(a => a.CreateAsync("n1", "chal", It.IsAny<Guid?>(), "Groceries", "device-1", null, null), Times.Once);
    }

    [Fact]
    public async Task CreateAttempt_MissingFields_Returns400()
    {
        var result = await _sut.CreateAttempt(new LinkStatusController.CreateConnectAttemptRequest { Nonce = "n1" });

        var problem = Assert.IsType<ObjectResult>(result);
        Assert.Equal(StatusCodes.Status400BadRequest, problem.StatusCode);
    }

    // ── F5: secrets must not be accepted from the query string ───────────────

    [Fact]
    public void Poll_BindsFromBodyOnly_AndIsNotReachableByGet()
    {
        var method = typeof(LinkStatusController).GetMethod(nameof(LinkStatusController.Poll))!;

        // Routed as POST /link-status/poll — never GET, so nothing lands in the access log.
        Assert.Null(method.GetCustomAttributes(typeof(Microsoft.AspNetCore.Mvc.HttpGetAttribute), false).Cast<Microsoft.AspNetCore.Mvc.HttpGetAttribute>().FirstOrDefault());
        var post = Assert.Single(method.GetCustomAttributes(typeof(Microsoft.AspNetCore.Mvc.HttpPostAttribute), false).Cast<Microsoft.AspNetCore.Mvc.HttpPostAttribute>());
        Assert.Equal("/link-status/poll", post.Template);

        // The single parameter is [FromBody] — the framework will not populate it from the query
        // string, so `code_verifier`/`googleIdToken` in the URL are ignored entirely.
        var param = Assert.Single(method.GetParameters());
        Assert.NotNull(param.GetCustomAttributes(typeof(Microsoft.AspNetCore.Mvc.FromBodyAttribute), false).FirstOrDefault());
        Assert.DoesNotContain(typeof(LinkStatusController).GetMethods()
            .SelectMany(m => m.GetCustomAttributes(typeof(Microsoft.AspNetCore.Mvc.HttpGetAttribute), false)
                .Cast<Microsoft.AspNetCore.Mvc.HttpGetAttribute>()),
            a => a.Template == "/link-status");
    }

    [Fact]
    public async Task Poll_IgnoresEverythingExceptTheBody_QueryOnlyCallCannotAuthenticate()
    {
        // A caller that put the verifier in the query string (and nothing in the body) reaches the
        // action with an empty request → treated as missing verifier → 400 invalid_grant.
        _attempts.Setup(a => a.GetByNonceAsync("n1")).ReturnsAsync(Attempt("n1", Guid.NewGuid()));

        var result = await _sut.Poll(new LinkStatusController.PollRequest { Nonce = "n1" });

        var bad = Assert.IsType<BadRequestObjectResult>(result);
        Assert.Equal("invalid_grant", Assert.IsType<LinkStatusGrantErrorResponse>(bad.Value).Error);
    }

    // ── GET /alexa/linked landing ────────────────────────────────────────────

    [Fact]
    public void Landing_NeverFourOhFours_ServesHtml()
    {
        var result = _sut.Landing();

        Assert.Equal("text/html", result.ContentType);
        Assert.Contains("Reopen Food Manager", result.Content);
    }
}
