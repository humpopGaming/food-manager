namespace FoodManager.Api.Services;

/// <summary>Writes to the dedicated error-events DynamoDB table (spec 018,
/// contracts/error-table.md) — a raw occurrence row plus an atomically-incremented
/// deduplicated signature row, both keyed off the same signature hash.</summary>
public interface IDynamoDbErrorEventRepository
{
    Task PutRawEventAsync(
        string signatureHash,
        Guid id,
        string source,
        string type,
        string message,
        IReadOnlyList<string> stackFrames,
        string? appVersion,
        string? platform,
        DateTimeOffset occurredAt);

    Task IncrementSignatureAsync(
        string signatureHash,
        string type,
        string topFrames,
        DateTimeOffset occurredAt);
}
