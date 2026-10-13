using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Real SQLite stores end to end: a merge is correct when the stores hold the right thing
/// afterwards, and when running it a second time (after a partial failure) finishes the job.</summary>
public sealed class AccountMergeServiceTests : IDisposable
{
    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-merge-{Guid.NewGuid()}.db");
    private readonly SqliteUserAccountRepository _accounts;
    private readonly SqliteSignInMethodRepository _methods;
    private readonly SqliteAppSessionTokenRepository _sessions;
    private readonly SqliteAlexaOAuthTokenRepository _alexa;
    private readonly SqliteMembershipRepository _memberships;
    private readonly AccountMergeService _sut;

    public AccountMergeServiceTests()
    {
        _accounts = new SqliteUserAccountRepository(_dbPath);
        _methods = new SqliteSignInMethodRepository(_dbPath);
        _sessions = new SqliteAppSessionTokenRepository(_dbPath);
        _alexa = new SqliteAlexaOAuthTokenRepository(_dbPath);
        _memberships = new SqliteMembershipRepository(_dbPath);
        _sut = new AccountMergeService(_accounts, _methods, _sessions, _alexa, _memberships);
    }

    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }

    private Task<UserAccount> Account(string provider, string subject, string email) =>
        _accounts.GetOrCreateBySignInAsync(provider, subject, email, null);

    [Fact]
    public async Task Merge_MovesEverySignInMethod_SoEitherMethodNowReachesTheTarget()
    {
        var target = await Account("email", SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var source = await Account("amazon", "amzn-y", "y@example.com");
        await _methods.TryAddAsync(new SignInMethod { Id = Guid.NewGuid(), Provider = "microsoft", Subject = "ms-y", UserAccountId = source.Id, AddedAt = DateTimeOffset.UtcNow });

        await _sut.MergeAsync(target.Id, source.Id);

        Assert.Equal(3, (await _methods.ListForAccountAsync(target.Id)).Count);
        Assert.Empty(await _methods.ListForAccountAsync(source.Id));
        Assert.Equal(target.Id, (await _accounts.GetOrCreateBySignInAsync("amazon", "amzn-y", null, null)).Id);
        Assert.Equal(target.Id, (await _accounts.GetOrCreateBySignInAsync("microsoft", "ms-y", null, null)).Id);
    }

    [Fact]
    public async Task Merge_ASourceThatOnlyHoldsItsGoogleIdentityAsTheLegacySubject_StillBringsThatIdentityToTheTarget()
    {
        var target = await Account("email", SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var db = new SQLite.SQLiteAsyncConnection(_dbPath);
        await db.CreateTableAsync<UserAccount>();
        var legacy = new UserAccount { Id = Guid.NewGuid(), GoogleSubject = "legacy-sub", Email = "old@example.com", Name = "Old", CreatedAt = DateTimeOffset.UtcNow };
        await db.InsertAsync(legacy);
        Assert.Null(await _methods.FindAsync("google", "legacy-sub")); // no method row yet

        await _sut.MergeAsync(target.Id, legacy.Id);

        Assert.Equal(target.Id, (await _methods.FindAsync("google", "legacy-sub"))!.UserAccountId);
        Assert.Equal(target.Id, (await _accounts.GetOrCreateBySignInAsync("google", "legacy-sub", null, null)).Id);
    }

    [Fact]
    public async Task Merge_MovesSessionTokens_SoTheOtherDeviceStaysSignedIn_NowAsTheTarget()
    {
        var target = await Account("email", SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var source = await Account("amazon", "amzn-y", "y@example.com");
        var sourceToken = await _sessions.IssueAsync(source.Id, "other-phone");
        var targetToken = await _sessions.IssueAsync(target.Id, "this-phone");

        await _sut.MergeAsync(target.Id, source.Id);

        Assert.Equal(target.Id, await _sessions.ResolveAccountAsync(sourceToken));
        Assert.Equal(target.Id, await _sessions.ResolveAccountAsync(targetToken));
    }

    [Fact]
    public async Task Merge_DeletesTheSourceAccount()
    {
        var target = await Account("email", SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var source = await Account("amazon", "amzn-y", "y@example.com");

        await _sut.MergeAsync(target.Id, source.Id);

        Assert.Null(await _accounts.GetByIdAsync(source.Id));
        Assert.NotNull(await _accounts.GetByIdAsync(target.Id));
    }

    [Fact]
    public async Task Merge_AlexaLink_MovesToTheTargetWhenTheTargetHasNone()
    {
        var target = await Account("email", SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var source = await Account("amazon", "amzn-y", "y@example.com");
        var (access, _, _) = await _alexa.IssueAsync(source.Id);

        await _sut.MergeAsync(target.Id, source.Id);

        Assert.True(await _alexa.HasActiveTokenAsync(target.Id));
        Assert.Equal(target.Id, (await _alexa.FindByAccessTokenAsync(access))!.UserAccountId);
    }

    [Fact]
    public async Task Merge_AlexaLink_TheTargetsIsKeptAndTheSourcesIsDeleted_WhenBothHaveOne()
    {
        var target = await Account("email", SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var source = await Account("amazon", "amzn-y", "y@example.com");
        var (targetAccess, _, _) = await _alexa.IssueAsync(target.Id);
        var (sourceAccess, _, _) = await _alexa.IssueAsync(source.Id);

        await _sut.MergeAsync(target.Id, source.Id);

        Assert.NotNull(await _alexa.FindByAccessTokenAsync(targetAccess));
        Assert.Null(await _alexa.FindByAccessTokenAsync(sourceAccess));
        Assert.True(await _alexa.HasActiveTokenAsync(target.Id));
    }

    [Fact]
    public async Task Merge_VoiceList_IsTakenFromTheSourceOnlyWhenTheTargetHasNone_AndItsMembershipFollows()
    {
        var target = await Account("email", SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var source = await Account("google", "g-y", "y@example.com");
        var household = Guid.NewGuid();
        await _accounts.SetDesignatedHouseholdAsync(source.Id, household);
        await _memberships.CreateAsync(household, "google:g-y", "Y");

        var result = await _sut.MergeAsync(target.Id, source.Id);

        Assert.Equal(household, (await _accounts.GetByIdAsync(target.Id))!.DesignatedHouseholdId);
        Assert.Equal(household, result.DesignatedHouseholdId);
        Assert.False(await _memberships.ExistsAsync(household, "google:g-y"));
        Assert.True(await _memberships.ExistsAsync(household, $"account:{target.Id}"));
    }

    [Fact]
    public async Task Merge_VoiceList_TheTargetsIsKept_WhenBothHaveOne_AndTheSourcesMembershipIsDropped()
    {
        var target = await Account("email", SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var source = await Account("google", "g-y", "y@example.com");
        var mine = Guid.NewGuid();
        var theirs = Guid.NewGuid();
        await _accounts.SetDesignatedHouseholdAsync(target.Id, mine);
        await _memberships.CreateAsync(mine, $"account:{target.Id}", "X");
        await _accounts.SetDesignatedHouseholdAsync(source.Id, theirs);
        await _memberships.CreateAsync(theirs, "google:g-y", "Y");

        var result = await _sut.MergeAsync(target.Id, source.Id);

        Assert.Equal(mine, result.DesignatedHouseholdId);
        Assert.Equal(mine, (await _accounts.GetByIdAsync(target.Id))!.DesignatedHouseholdId);
        Assert.True(await _memberships.ExistsAsync(mine, $"account:{target.Id}"));
        Assert.False(await _memberships.ExistsAsync(theirs, "google:g-y"));
    }

    [Fact]
    public async Task Merge_FillsAnEmptyDisplayAddressFromTheSource()
    {
        var target = await Account("amazon", "amzn-x", "");
        var source = await Account("email", SignInMethod.SubjectForEmail("y@example.com"), "y@example.com");

        await _sut.MergeAsync(target.Id, source.Id);

        Assert.Equal("y@example.com", (await _accounts.GetByIdAsync(target.Id))!.Email);
    }

    [Fact]
    public async Task Merge_ReturnsTheMergedSummary()
    {
        var target = await Account("email", SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var source = await Account("amazon", "amzn-y", "y@example.com");
        await _alexa.IssueAsync(source.Id);

        var result = await _sut.MergeAsync(target.Id, source.Id);

        Assert.True(result.AlexaLinked);
        Assert.Equal(new[] { "email", "amazon" }, result.Methods.Select(m => m.Provider).ToArray());
    }

    [Fact]
    public async Task Merge_RunAgain_IsHarmless()
    {
        var target = await Account("email", SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var source = await Account("amazon", "amzn-y", "y@example.com");
        await _alexa.IssueAsync(source.Id);
        var household = Guid.NewGuid();
        await _accounts.SetDesignatedHouseholdAsync(source.Id, household);
        await _memberships.CreateAsync(household, $"account:{source.Id}", "Y");

        await _sut.MergeAsync(target.Id, source.Id);
        var again = await _sut.MergeAsync(target.Id, source.Id);

        Assert.Equal(2, (await _methods.ListForAccountAsync(target.Id)).Count);
        Assert.True(again.AlexaLinked);
        Assert.Equal(household, again.DesignatedHouseholdId);
        Assert.True(await _memberships.ExistsAsync(household, $"account:{target.Id}"));
    }

    /// <summary>A step fails part way (here: re-pointing session tokens). A retry completes the merge
    /// and nothing is lost or duplicated.</summary>
    [Fact]
    public async Task Merge_AfterAFailurePartWay_ARetryCompletesIt()
    {
        var target = await Account("email", SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");
        var source = await Account("amazon", "amzn-y", "y@example.com");
        var sourceToken = await _sessions.IssueAsync(source.Id, "other-phone");
        await _alexa.IssueAsync(source.Id);
        var flaky = new Mock<IAppSessionTokenRepository>();
        flaky.Setup(s => s.ReassignAccountAsync(It.IsAny<Guid>(), It.IsAny<Guid>())).ThrowsAsync(new InvalidOperationException("simulated outage"));
        var failing = new AccountMergeService(_accounts, _methods, flaky.Object, _alexa, _memberships);

        await Assert.ThrowsAsync<InvalidOperationException>(() => failing.MergeAsync(target.Id, source.Id));
        Assert.NotNull(await _accounts.GetByIdAsync(source.Id)); // not deleted: the merge is not finished

        var result = await _sut.MergeAsync(target.Id, source.Id);

        Assert.Null(await _accounts.GetByIdAsync(source.Id));
        Assert.Equal(target.Id, await _sessions.ResolveAccountAsync(sourceToken));
        Assert.True(await _alexa.HasActiveTokenAsync(target.Id));
        Assert.Equal(2, result.Methods.Count);
    }

    [Fact]
    public async Task Merge_WithItself_OrAnUnknownTarget_Throws_AndChangesNothing()
    {
        var target = await Account("email", SignInMethod.SubjectForEmail("x@example.com"), "x@example.com");

        await Assert.ThrowsAsync<ArgumentException>(() => _sut.MergeAsync(target.Id, target.Id));
        await Assert.ThrowsAsync<InvalidOperationException>(() => _sut.MergeAsync(Guid.NewGuid(), target.Id));
        Assert.NotNull(await _accounts.GetByIdAsync(target.Id));
    }
}
