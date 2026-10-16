using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>How <see cref="DynamoDbSignInMethodRepository.TryRemoveKeepingOneAsync"/> reacts to a
/// cancelled transaction (spec 030 review): a failed condition means the account changed (re-read and
/// decide again); a conflict or throttling is transient (back off, then retry); running out of tries
/// is a retryable outcome, never an unhandled exception. No DynamoDB needed: the client is a fake.</summary>
public class DynamoDbSignInMethodRemoveTests
{
    private readonly Guid _account = Guid.NewGuid();
    private readonly Mock<IAmazonDynamoDB> _db = new();
    private readonly List<TimeSpan> _delays = [];
    private readonly DynamoDbSignInMethodRepository _sut;

    private readonly SignInMethod _first = new() { Id = Guid.NewGuid(), Provider = "email", Subject = "s1", AddedAt = DateTimeOffset.UtcNow };
    private readonly SignInMethod _second = new() { Id = Guid.NewGuid(), Provider = "amazon", Subject = "s2", AddedAt = DateTimeOffset.UtcNow };

    public DynamoDbSignInMethodRemoveTests()
    {
        _first.UserAccountId = _account;
        _second.UserAccountId = _account;
        _sut = new DynamoDbSignInMethodRepository(_db.Object, "table", delay =>
        {
            _delays.Add(delay);
            return Task.CompletedTask;
        });
    }

    private static Dictionary<string, AttributeValue> Item(SignInMethod m) => new()
    {
        ["PK"] = new AttributeValue($"USER#{m.UserAccountId}"),
        ["SK"] = new AttributeValue($"SIGNIN#{m.Provider}#{m.Subject}"),
        ["Id"] = new AttributeValue(m.Id.ToString()),
        ["Provider"] = new AttributeValue(m.Provider),
        ["Subject"] = new AttributeValue(m.Subject),
        ["UserAccountId"] = new AttributeValue(m.UserAccountId.ToString()),
        ["AddedAt"] = new AttributeValue(m.AddedAt.ToString("O")),
    };

    private void ListingReturns(params SignInMethod[][] sequence)
    {
        var calls = 0;
        _db.Setup(d => d.QueryAsync(It.IsAny<QueryRequest>(), It.IsAny<CancellationToken>()))
            .ReturnsAsync(() =>
            {
                var methods = sequence[Math.Min(calls++, sequence.Length - 1)];
                return new QueryResponse { Items = methods.Select(Item).ToList() };
            });
    }

    private static TransactionCanceledException Cancelled(params string[] codes) =>
        new("cancelled") { CancellationReasons = codes.Select(c => new CancellationReason { Code = c }).ToList() };

    private void TransactionsBehave(params Func<TransactWriteItemsResponse>[] outcomes)
    {
        var calls = 0;
        _db.Setup(d => d.TransactWriteItemsAsync(It.IsAny<TransactWriteItemsRequest>(), It.IsAny<CancellationToken>()))
            .ReturnsAsync(() => outcomes[Math.Min(calls++, outcomes.Length - 1)]());
    }

    private static Func<TransactWriteItemsResponse> Throws(Exception ex) => () => throw ex;
    private static Func<TransactWriteItemsResponse> Succeeds() => () => new TransactWriteItemsResponse();

    private void TransactionCalls(int expected) =>
        _db.Verify(d => d.TransactWriteItemsAsync(It.IsAny<TransactWriteItemsRequest>(), It.IsAny<CancellationToken>()), Times.Exactly(expected));

    [Fact]
    public async Task ATransientConflict_IsRetriedAfterABackoff_ThenSucceeds()
    {
        ListingReturns([_first, _second]);
        TransactionsBehave(Throws(Cancelled("None", "None", "TransactionConflict")), Throws(Cancelled("ThrottlingError")), Succeeds());

        var outcome = await _sut.TryRemoveKeepingOneAsync(_account, _first.Id);

        Assert.Equal(RemoveSignInMethodOutcome.Removed, outcome);
        TransactionCalls(3);
        Assert.Equal(2, _delays.Count);
        Assert.All(_delays, d => Assert.True(d > TimeSpan.Zero));
        Assert.True(_delays[1] > _delays[0], "the backoff grows");
    }

    [Fact]
    public async Task EndlessThrottling_EndsInARetryableOutcome_NotAnException()
    {
        ListingReturns([_first, _second]);
        TransactionsBehave(Throws(Cancelled("ThrottlingError")));

        var outcome = await _sut.TryRemoveKeepingOneAsync(_account, _first.Id);

        Assert.Equal(RemoveSignInMethodOutcome.TryAgain, outcome);
        TransactionCalls(5);
        Assert.Equal(4, _delays.Count); // between attempts, not after the last
    }

    [Fact]
    public async Task AFailedCondition_MeansTheAccountChanged_SoItRereadsWithoutBackingOff()
    {
        ListingReturns([_first, _second], [_second]); // the other removal landed in between
        TransactionsBehave(Throws(Cancelled("None", "None", "ConditionalCheckFailed")), Succeeds());

        var outcome = await _sut.TryRemoveKeepingOneAsync(_account, _second.Id);

        Assert.Equal(RemoveSignInMethodOutcome.LastMethod, outcome);
        TransactionCalls(1); // the re-read found it is now the last method: nothing more to attempt
        Assert.Empty(_delays);
    }

    [Fact]
    public async Task AccountThatKeepsChanging_EndsInARetryableOutcome_NotAnException()
    {
        ListingReturns([_first, _second]);
        TransactionsBehave(Throws(Cancelled("None", "None", "ConditionalCheckFailed")));

        var outcome = await _sut.TryRemoveKeepingOneAsync(_account, _first.Id);

        Assert.Equal(RemoveSignInMethodOutcome.TryAgain, outcome);
        TransactionCalls(5);
        Assert.Empty(_delays);
    }

    [Theory]
    [MemberData(nameof(TransientExceptions))]
    public async Task OtherTransientErrors_AreBackedOffAndRetried_LikeAConflict(Exception transient)
    {
        ListingReturns([_first, _second]);
        TransactionsBehave(Throws(transient), Succeeds());

        var outcome = await _sut.TryRemoveKeepingOneAsync(_account, _first.Id);

        Assert.Equal(RemoveSignInMethodOutcome.Removed, outcome);
        Assert.Single(_delays);
    }

    public static IEnumerable<object[]> TransientExceptions() =>
    [
        [new TransactionInProgressException("in progress")],
        [new ProvisionedThroughputExceededException("slow down")],
        [new RequestLimitExceededException("limit")],
    ];

    [Fact]
    public async Task ACancellationWithNoReasons_IsTreatedAsTheAccountHavingChanged()
    {
        ListingReturns([_first, _second]);
        TransactionsBehave(Throws(new TransactionCanceledException("no detail")), Succeeds());

        var outcome = await _sut.TryRemoveKeepingOneAsync(_account, _first.Id);

        Assert.Equal(RemoveSignInMethodOutcome.Removed, outcome);
        Assert.Empty(_delays);
    }

    [Fact]
    public async Task AnUnrelatedFailure_StillPropagates()
    {
        ListingReturns([_first, _second]);
        TransactionsBehave(Throws(new AmazonDynamoDBException("boom")));

        await Assert.ThrowsAsync<AmazonDynamoDBException>(() => _sut.TryRemoveKeepingOneAsync(_account, _first.Id));
    }
}
