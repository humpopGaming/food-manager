using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace FoodManager.Api.Services;

/// <summary>Computes the DynamoDB error table's dedup key: SHA-256 of the exception type plus its
/// normalised top-5 stack frames (spec 018 FR-002). Server-side only — both sources' payloads
/// already carry the fields this needs by the time <see cref="ITelemetryEventSink.TrackAsync"/>
/// runs (research.md §2), so hashing doesn't need to happen on the client.</summary>
public static class SignatureHasher
{
    private const int MaxFrames = 5;

    // Strips line:column offsets, memory addresses and absolute file paths, keeping only the
    // method/class-name portion of each frame so the same logical fault site hashes identically
    // across occurrences that differ only in exact source position.
    private static readonly System.Text.RegularExpressions.Regex FrameNoisePattern = new(
        @"(:\d+(:\d+)?\)?)|(\sat\s.*[\\/][^\\/]+\.[a-z]+:\d+)|(0x[0-9a-fA-F]+)|([A-Za-z]:\\[^\r\n]*)|(/[^\s()]+/[^\s()]*)",
        System.Text.RegularExpressions.RegexOptions.Compiled);

    /// <summary>Extracts the exception type and stack trace from a captured-error payload,
    /// accepting either field-name shape in use today: the server's own
    /// (<c>exceptionType</c>/<c>stackTrace</c>, from <see cref="ServerErrorEventLogger"/>) and the
    /// client outbox's (<c>errorType</c>/<c>stackTrace</c>, from
    /// <c>error_reporting_service.dart</c>'s <c>captureError</c>).</summary>
    public static string ComputeFromPayload(JsonElement payload)
    {
        var exceptionType = ReadString(payload, "exceptionType") ?? ReadString(payload, "errorType") ?? "UnknownError";
        var stackTrace = ReadString(payload, "stackTrace") ?? string.Empty;
        return Compute(exceptionType, stackTrace);
    }

    public static string Compute(string exceptionType, string stackTrace)
    {
        var topFrames = NormaliseTopFrames(stackTrace);
        var bytes = SHA256.HashData(Encoding.UTF8.GetBytes(exceptionType + "|" + topFrames));
        return Convert.ToHexString(bytes);
    }

    public static string NormaliseTopFrames(string stackTrace)
    {
        if (string.IsNullOrWhiteSpace(stackTrace))
        {
            return string.Empty;
        }

        var frames = stackTrace
            .Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Take(MaxFrames)
            .Select(frame => FrameNoisePattern.Replace(frame, string.Empty).Trim());

        return string.Join('\n', frames);
    }

    private static string? ReadString(JsonElement payload, string propertyName) =>
        payload.ValueKind == JsonValueKind.Object && payload.TryGetProperty(propertyName, out var value) && value.ValueKind == JsonValueKind.String
            ? value.GetString()
            : null;
}
