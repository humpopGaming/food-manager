using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>Shared xUnit fixture standing up the single-table schema (data-model.md) against
/// DynamoDB Local (<c>http://localhost:8000</c> by default — override with the
/// <c>DYNAMODB_LOCAL_URL</c> environment variable, e.g. for the CI service container). One table
/// per test run, a fresh <see cref="DynamoDbClientProvider"/> per fixture instance; each contract
/// test class gets its own fixture instance (xUnit's default, no <c>ICollectionFixture</c>) so
/// tests can run without cross-test data interference as long as each test uses distinct
/// household/user ids (which they do, via <c>Guid.NewGuid()</c>).</summary>
public sealed class DynamoDbTestFixture : IAsyncLifetime
{
    // Unique per fixture instance (one per test class, xUnit's IClassFixture default) — xUnit
    // runs different test classes in parallel by default, so a shared fixed table name causes
    // one class's CreateTable/DeleteTable to race another's (observed: ResourceNotFoundException
    // under full-suite runs). Each class gets its own table, dropped in DisposeAsync.
    private readonly string _tableName = $"foodmgr-contract-tests-{Guid.NewGuid():N}";

    public DynamoDbClientProvider Provider { get; }

    public DynamoDbTestFixture()
    {
        var serviceUrl = Environment.GetEnvironmentVariable("DYNAMODB_LOCAL_URL") ?? "http://localhost:8000";
        Provider = new DynamoDbClientProvider(_tableName, serviceUrl);
    }

    public async Task InitializeAsync()
    {
        var client = Provider.Client;

        await client.CreateTableAsync(new CreateTableRequest
        {
            TableName = _tableName,
            BillingMode = BillingMode.PAY_PER_REQUEST,
            AttributeDefinitions =
            [
                new AttributeDefinition("PK", ScalarAttributeType.S),
                new AttributeDefinition("SK", ScalarAttributeType.S),
                new AttributeDefinition("GSI2PK", ScalarAttributeType.S),
                new AttributeDefinition("GSI3PK", ScalarAttributeType.S),
                new AttributeDefinition("GSI_AccessTokenHashPK", ScalarAttributeType.S),
                new AttributeDefinition("GSI_RefreshTokenHashPK", ScalarAttributeType.S),
                new AttributeDefinition("GSI_TokenHashPK", ScalarAttributeType.S),
            ],
            KeySchema =
            [
                new KeySchemaElement("PK", KeyType.HASH),
                new KeySchemaElement("SK", KeyType.RANGE),
            ],
            GlobalSecondaryIndexes =
            [
                Gsi("GSI2", "GSI2PK"),
                Gsi("GSI3", "GSI3PK"),
                Gsi("GSI_AccessTokenHash", "GSI_AccessTokenHashPK"),
                Gsi("GSI_RefreshTokenHash", "GSI_RefreshTokenHashPK"),
                Gsi("GSI_TokenHash", "GSI_TokenHashPK"),
            ],
        });
    }

    private static GlobalSecondaryIndex Gsi(string name, string pkAttribute) => new()
    {
        IndexName = name,
        KeySchema = [new KeySchemaElement(pkAttribute, KeyType.HASH)],
        Projection = new Projection { ProjectionType = ProjectionType.ALL },
    };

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
