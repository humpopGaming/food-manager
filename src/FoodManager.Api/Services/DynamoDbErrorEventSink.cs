using System.Text.Json;

namespace FoodManager.Api.Services;

/// <summary>Writes every logged event to the dedicated DynamoDB error table (spec 018 FR-001/002)
/// — a raw occurrence row plus an atomically-incremented signature row, deduplicated by
/// <see cref="SignatureHasher"/>. Never throws — a telemetry write failure must not break the
/// request/exception-handling pipeline (FR-004), and must not suppress the composite's other
/// inner sink (research.md §1).</summary>
public class DynamoDbErrorEventSink : ITelemetryEventSink
{
    private readonly IDynamoDbErrorEventRepository _repository;

    public DynamoDbErrorEventSink(IDynamoDbErrorEventRepository repository)
    {
        _repository = repository;
    }

    public async Task TrackAsync(string type, string source, JsonElement payload)
    {
        try
        {
            var signatureHash = SignatureHasher.ComputeFromPayload(payload);
            var stackTrace = ReadString(payload, "stackTrace") ?? string.Empty;
            var message = ReadString(payload, "message") ?? string.Empty;
            var exceptionType = ReadString(payload, "exceptionType") ?? ReadString(payload, "errorType") ?? type;
            // The client outbox nests device details (error_reporting_service.dart's
            // _deviceDetails()); the server payload has neither field at all — both optional.
            var device = payload.ValueKind == JsonValueKind.Object && payload.TryGetProperty("device", out var deviceEl)
                ? deviceEl
                : (JsonElement?)null;
            var appVersion = ReadString(payload, "appVersion") ?? (device is { } d1 ? ReadString(d1, "appVersion") : null);
            var platform = ReadString(payload, "platform") ?? ReadString(payload, "deviceModel")
                ?? (device is { } d2 ? ReadString(d2, "model") : null);
            var occurredAt = DateTimeOffset.UtcNow;
            var id = Guid.NewGuid();

            var stackFrames = string.IsNullOrWhiteSpace(stackTrace)
                ? Array.Empty<string>()
                : stackTrace.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

            await _repository.PutRawEventAsync(
                signatureHash, id, source, exceptionType, message, stackFrames, appVersion, platform, occurredAt);

            var topFrames = SignatureHasher.NormaliseTopFrames(stackTrace);
            await _repository.IncrementSignatureAsync(signatureHash, exceptionType, topFrames, occurredAt);
        }
        catch
        {
            // Nothing further to fall back to — the composite's other inner sink already ran (or
            // will run) independently.
        }
    }

    private static string? ReadString(JsonElement payload, string propertyName) =>
        payload.ValueKind == JsonValueKind.Object && payload.TryGetProperty(propertyName, out var value) && value.ValueKind == JsonValueKind.String
            ? value.GetString()
            : null;
}
