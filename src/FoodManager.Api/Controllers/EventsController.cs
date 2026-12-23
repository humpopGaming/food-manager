using System.Text.Json;
using FoodManager.Api.Services;
using Microsoft.AspNetCore.Mvc;
using Newtonsoft.Json.Linq;

namespace FoodManager.Api.Controllers;

public sealed class EventSubmissionRequest
{
    public string? Type { get; set; }
    public JToken? Payload { get; set; }
}

[ApiController]
[Route("events")]
public class EventsController : ControllerBase
{
    /// Upper bound on the serialized payload (characters). Client error reports are a few KB; this
    /// stops the unauthenticated endpoint being used to write arbitrarily large log lines.
    public const int MaxPayloadChars = 32 * 1024;

    // Lowercase kebab-case only. The type is written into a log line, so it must not be able to
    // carry whitespace/newlines (log injection) or an unbounded string.
    private static readonly System.Text.RegularExpressions.Regex TypePattern =
        new("^[a-z0-9][a-z0-9-]{0,63}$", System.Text.RegularExpressions.RegexOptions.Compiled);

    private readonly ITelemetryEventSink _sink;

    /// Phase 1 Categorisation outcomes (spec 033): data for the maintainer's report, not errors.
    public const string CategorisationOutcomeType = "categorisation-outcome";

    private readonly ICategorisationQualityRepository? _quality;
    private readonly CategorisationQualityOptions _options;
    private readonly TimeProvider _clock;

    public EventsController(ITelemetryEventSink sink, ICategorisationQualityRepository? quality = null,
        CategorisationQualityOptions? options = null, TimeProvider? clock = null)
    {
        _sink = sink;
        _quality = quality;
        _options = options ?? new CategorisationQualityOptions();
        _clock = clock ?? TimeProvider.System;
    }

    [HttpPost]
    public async Task<IActionResult> Post([FromBody] EventSubmissionRequest request)
    {
        if (string.IsNullOrWhiteSpace(request.Type) || request.Payload is null)
        {
            return Problem(
                title: "type and payload are required.",
                statusCode: StatusCodes.Status400BadRequest);
        }

        if (!TypePattern.IsMatch(request.Type))
        {
            return Problem(
                title: "type must be lowercase letters, digits and hyphens (max 64 characters).",
                statusCode: StatusCodes.Status400BadRequest);
        }

        var raw = request.Payload.ToString(Newtonsoft.Json.Formatting.None);
        if (raw.Length > MaxPayloadChars)
        {
            return Problem(
                title: $"payload exceeds {MaxPayloadChars} characters.",
                statusCode: StatusCodes.Status413PayloadTooLarge);
        }

        var payload = JsonSerializer.Deserialize<JsonElement>(raw);
        var id = Guid.NewGuid();

        // Never to the sinks: they log an error line, fill the error table and page the maintainer.
        if (request.Type == CategorisationOutcomeType && _quality is not null)
        {
            var data = CategorisationRecordValidator.ParseOutcome(payload);
            if (data is null)
            {
                return Problem(title: "Invalid categorisation outcome.", statusCode: StatusCodes.Status400BadRequest);
            }
            var now = _clock.GetUtcNow();
            await _quality.AddOutcomeAsync(new StoredOutcome(
                id.ToString(), now, now.AddDays(_options.OutcomeRetentionDays).ToUnixTimeSeconds(), data));
            return Created(string.Empty, new { id });
        }

        await _sink.TrackAsync(request.Type, "client", payload);

        return Created(string.Empty, new { id });
    }
}
