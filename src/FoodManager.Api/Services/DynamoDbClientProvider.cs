using Amazon.DynamoDBv2;

namespace FoodManager.Api.Services;

/// <summary>Shared singleton <see cref="IAmazonDynamoDB"/> client + table name for every
/// DynamoDb*Repository — one client (connection pool) reused across all repositories, matching
/// AWS's own guidance to avoid creating a new SDK client per call. <paramref name="serviceUrl"/>
/// is set to DynamoDB Local's endpoint (e.g. "http://localhost:8000") in dev/test; left null in
/// production so the SDK resolves the real regional endpoint + IAM credentials from the Lambda
/// execution environment.</summary>
public sealed class DynamoDbClientProvider
{
    public IAmazonDynamoDB Client { get; }
    public string TableName { get; }

    public DynamoDbClientProvider(string tableName, string? serviceUrl = null)
    {
        TableName = tableName;
        var config = new AmazonDynamoDBConfig();
        if (!string.IsNullOrWhiteSpace(serviceUrl))
        {
            config.ServiceURL = serviceUrl;
        }
        Client = new AmazonDynamoDBClient(config);
    }
}
