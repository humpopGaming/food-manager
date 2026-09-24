using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Shared xUnit fixture standing up the errors table's schema
/// (contracts/error-table.md — PK/SK only, no GSIs) against DynamoDB Local, mirroring
/// <see cref="DynamoDbTestFixture"/>'s pattern for the core table.</summary>
public sealed class DynamoDbErrorsTestFixture : IAsyncLifetime
{
    private readonly string _tableName = $"foodmgr-errors-contract-tests-{Guid.NewGuid():N}";

    public DynamoDbClientProvider Provider { get; }

    public DynamoDbErrorsTestFixture()
    {
        var serviceUrl = Environment.GetEnvironmentVariable("DYNAMODB_LOCAL_URL") ?? "http://localhost:8000";
        Provider = new DynamoDbClientProvider(_tableName, serviceUrl);
    }

    public async Task InitializeAsync()
    {
        await Provider.Client.CreateTableAsync(new CreateTableRequest
        {
            TableName = _tableName,
            BillingMode = BillingMode.PAY_PER_REQUEST,
            AttributeDefinitions =
            [
                new AttributeDefinition("PK", ScalarAttributeType.S),
                new AttributeDefinition("SK", ScalarAttributeType.S),
            ],
            KeySchema =
            [
                new KeySchemaElement("PK", KeyType.HASH),
                new KeySchemaElement("SK", KeyType.RANGE),
            ],
        });
    }

    public async Task DisposeAsync()
    {
        try
        {
            await Provider.Client.DeleteTableAsync(_tableName);
        }
        catch (ResourceNotFoundException)
        {
            // Already gone — fine.
        }
        Provider.Client.Dispose();
    }
}
