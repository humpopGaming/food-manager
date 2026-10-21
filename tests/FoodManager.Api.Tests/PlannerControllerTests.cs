using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
using Newtonsoft.Json.Linq;
using Xunit;

namespace FoodManager.Api.Tests;

public sealed class PlannerControllerTests : IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-planner-{Guid.NewGuid()}.db");
    private readonly SqlitePlannerRepository _planner;
    private readonly SqliteUserAccountRepository _accounts;
    private readonly SqliteAppSessionTokenRepository _sessions;
    private readonly PlannerController _sut;

    public PlannerControllerTests()
    {
        _planner = new SqlitePlannerRepository(_dbPath);
        _accounts = new SqliteUserAccountRepository(_dbPath);
        _sessions = new SqliteAppSessionTokenRepository(_dbPath);
        _sut = new PlannerController(_planner, _sessions, _accounts)
        {
            ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() },
        };
    }

    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }

    private async Task<(Guid Id, string Token)> SignIn(string subject)
    {
        var account = await _accounts.GetOrCreateBySignInAsync("email", subject, subject + "@example.com", null);
        return (account.Id, await _sessions.IssueAsync(account.Id));
    }

    private void Bearer(string? token) =>
        _sut.ControllerContext.HttpContext!.Request.Headers.Authorization = token is null ? default : $"Bearer {token}";

    private static int Status(IActionResult r) => r switch
    {
        ObjectResult o => o.StatusCode ?? 200,
        StatusCodeResult s => s.StatusCode,
        _ => 200,
    };

    private static PlannerSaveRequest Doc(string json, long baseRevision = 0) =>
        new() { Document = JObject.Parse(json), BaseRevision = baseRevision };

    [Fact]
    public async Task WithoutOrWithABadToken_Is401()
    {
        var (_, token) = await SignIn("a");
        await _sessions.RevokeAsync(token);

        foreach (var t in new string?[] { null, token, "unknown" })
        {
            Bearer(t);
            Assert.Equal(401, Status(await _sut.Get()));
            Assert.Equal(401, Status(await _sut.Save(Doc("{}"))));
        }
    }

    [Fact]
    public async Task Get_WhenNothingIsSaved_IsAnEmptyRevision0()
    {
        var (_, token) = await SignIn("a");
        Bearer(token);

        var response = Assert.IsType<PlannerResponse>(Assert.IsType<OkObjectResult>(await _sut.Get()).Value);

        Assert.Null(response.Document);
        Assert.Equal(0, response.Revision);
    }

    [Fact]
    public async Task Save_ThenGet_ReturnsTheDocument_AndEachSaveBumpsTheRevision()
    {
        var (_, token) = await SignIn("a");
        Bearer(token);

        var first = Assert.IsType<PlannerResponse>(Assert.IsType<OkObjectResult>(await _sut.Save(Doc("{\"entries\":[]}", 0))).Value);
        var second = Assert.IsType<PlannerResponse>(Assert.IsType<OkObjectResult>(await _sut.Save(Doc("{\"entries\":[1]}", 1))).Value);
        var got = Assert.IsType<PlannerResponse>(Assert.IsType<OkObjectResult>(await _sut.Get()).Value);

        Assert.Equal(1, first.Revision);
        Assert.Equal(2, second.Revision);
        Assert.Equal(2, got.Revision);
        Assert.Single(got.Document!["entries"]!);
    }

    [Fact]
    public async Task Save_FromAStaleRevision_Is409_WithTheCurrentRevision_AndChangesNothing()
    {
        var (_, token) = await SignIn("a");
        Bearer(token);
        await _sut.Save(Doc("{\"v\":1}", 0));
        await _sut.Save(Doc("{\"v\":2}", 1));

        var result = await _sut.Save(Doc("{\"v\":3}", 1));

        var conflict = Assert.IsType<ConflictObjectResult>(result);
        Assert.Equal(2, Assert.IsType<PlannerConflictResponse>(conflict.Value).CurrentRevision);
        var got = Assert.IsType<PlannerResponse>(Assert.IsType<OkObjectResult>(await _sut.Get()).Value);
        Assert.Equal(2, (int)got.Document!["v"]!);
    }

    [Fact]
    public async Task Save_BadRequests_Are400()
    {
        var (_, token) = await SignIn("a");
        Bearer(token);

        Assert.Equal(400, Status(await _sut.Save(null)));
        Assert.Equal(400, Status(await _sut.Save(new PlannerSaveRequest { Document = null })));
        Assert.Equal(400, Status(await _sut.Save(Doc("{}", -1))));
        var huge = new JObject { ["x"] = new string('a', PlannerController.MaxDocumentChars) };
        Assert.Equal(400, Status(await _sut.Save(new PlannerSaveRequest { Document = huge })));
        Assert.Null(await _planner.GetAsync((await SignIn("a")).Id));
    }

    [Fact]
    public async Task OneAccountNeverSeesAnothers()
    {
        var (_, a) = await SignIn("a");
        var (_, b) = await SignIn("b");
        Bearer(a);
        await _sut.Save(Doc("{\"who\":\"a\"}"));

        Bearer(b);
        var got = Assert.IsType<PlannerResponse>(Assert.IsType<OkObjectResult>(await _sut.Get()).Value);

        Assert.Null(got.Document);
    }

    [Fact]
    public async Task DeletingTheAccount_RemovesTheirPlanner()
    {
        var (id, token) = await SignIn("a");
        await _planner.SaveAsync(id, "{}", 0);
        var controller = new UserAccountsController(
            _accounts, new Mock<IHouseholdRepository>().Object, new Mock<IMembershipRepository>().Object,
            new Mock<IHouseholdShoppingDataFactory>().Object, new Mock<IGoogleIdentityService>().Object,
            new Mock<IAlexaOAuthTokenRepository>().Object, NullLogger<UserAccountsController>.Instance,
            _sessions, null, null, null, _planner);
        var ctx = new DefaultHttpContext();
        ctx.Request.Headers.Authorization = $"Bearer {token}";
        controller.ControllerContext = new ControllerContext { HttpContext = ctx };

        Assert.IsType<NoContentResult>(await controller.DeleteAccount());

        Assert.Null(await _planner.GetAsync(id));
    }

    [Fact]
    public async Task MergingAccounts_KeepsTheTargetsPlanner_OrMovesTheSourcesWhenTheTargetHasNone()
    {
        var (target, _) = await SignIn("target");
        var (source, _) = await SignIn("source");
        var (target2, _) = await SignIn("target2");
        var (source2, _) = await SignIn("source2");
        await _planner.SaveAsync(target, "{\"t\":1}", 0);
        await _planner.SaveAsync(source, "{\"s\":1}", 0);
        await _planner.SaveAsync(source2, "{\"s2\":1}", 0);
        var merge = new AccountMergeService(
            _accounts, new SqliteSignInMethodRepository(_dbPath), _sessions,
            new SqliteAlexaOAuthTokenRepository(_dbPath), new SqliteMembershipRepository(_dbPath), null, _planner);

        await merge.MergeAsync(target, source);
        await merge.MergeAsync(target2, source2);

        Assert.Equal("{\"t\":1}", (await _planner.GetAsync(target))!.Json);
        Assert.Equal("{\"s2\":1}", (await _planner.GetAsync(target2))!.Json);
    }
}
