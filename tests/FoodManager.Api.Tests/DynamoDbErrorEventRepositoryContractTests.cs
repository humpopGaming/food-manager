using Amazon.DynamoDBv2.Model;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public sealed class DynamoDbErrorEventRepositoryContractTests : IClassFixture<DynamoDbErrorsTestFixture>
{
    private readonly DynamoDbErrorsTestFixture _fixture;

    public DynamoDbErrorEventRepositoryContractTests(DynamoDbErrorsTestFixture fixture) => _fixture = fixture;

    private DynamoDbErrorEventRepository CreateRepository() => new(_fixture.Provider);

    [Fact]
    public async Task PutRawEventAsync_WritesRetrievableItem()
    {
        var repo = CreateRepository();
        var hash = Guid.NewGuid().ToString("N");
        var id = Guid.NewGuid();
        var occurredAt = DateTimeOffset.UtcNow;

        await repo.PutRawEventAsync(hash, id, "server", "System.Exception", "boom", ["at Foo.Bar()"], "1.0.0", "android", occurredAt);

        var response = await _fixture.Provider.Client.GetItemAsync(new GetItemRequest
        {
            TableName = _fixture.Provider.TableName,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue($"SIG#{hash}"),
                ["SK"] = new AttributeValue($"EVT#{occurredAt:O}#{id}"),
            },
        });

        Assert.True(response.IsItemSet);
        Assert.Equal("boom", response.Item["Message"].S);
        Assert.Equal("server", response.Item["Source"].S);
        Assert.True(response.Item.ContainsKey("ExpiresAtEpoch"));
    }

    [Fact]
    public async Task IncrementSignatureAsync_CalledTwice_AccumulatesCountAndKeepsFirstSeenAt()
    {
        var repo = CreateRepository();
        var hash = Guid.NewGuid().ToString("N");
        var first = DateTimeOffset.UtcNow;
        var second = first.AddMinutes(5);

        await repo.IncrementSignatureAsync(hash, "System.Exception", "at Foo.Bar()", first);
        await repo.IncrementSignatureAsync(hash, "System.Exception", "at Foo.Bar()", second);

        var response = await _fixture.Provider.Client.GetItemAsync(new GetItemRequest
        {
            TableName = _fixture.Provider.TableName,
            Key = new Dictionary<string, AttributeValue>
            {
                ["PK"] = new AttributeValue($"SIG#{hash}"),
                ["SK"] = new AttributeValue("META"),
            },
        });

        Assert.Equal("2", response.Item["OccurrenceCount"].N);
        Assert.Equal(first.ToString("O"), response.Item["FirstSeenAt"].S);
        Assert.Equal(second.ToString("O"), response.Item["LastSeenAt"].S);
        Assert.True(response.Item.ContainsKey("ExpiresAtEpoch"));
    }
}
