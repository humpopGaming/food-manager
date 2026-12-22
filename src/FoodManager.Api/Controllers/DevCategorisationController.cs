using System.Text.Json;
using System.Text.Json.Nodes;
using FoodManager.Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

/// <summary>Development only (404 everywhere else): lets the device suite and
/// <c>categorisation-report.ps1 -Env local</c> read, seed and clear the categorisation quality data
/// (spec 033, contracts/shared-names-api.md).</summary>
[ApiController]
public class DevCategorisationController(
    IHostEnvironment environment,
    ICategorisationQualityRepository repository,
    CategorisationQualityOptions options,
    TimeProvider? clock = null) : ControllerBase
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    private readonly TimeProvider _clock = clock ?? TimeProvider.System;

    [HttpGet("/dev/categorisation/export")]
    public async Task<IActionResult> Export([FromQuery] int days = 90)
    {
        if (!environment.IsDevelopment()) return NotFound();

        var outcomes = new JsonArray();
        var sharedNames = new JsonArray();
        var today = DateOnly.FromDateTime(_clock.GetUtcNow().UtcDateTime);
        for (var back = Math.Clamp(days, 1, 366) - 1; back >= 0; back--)
        {
            var day = today.AddDays(-back);
            foreach (var o in await repository.ListOutcomesAsync(day))
                outcomes.Add(Flatten(o.Data, o.Day, senderHash: null));
            foreach (var n in await repository.ListSharedNamesAsync(day))
                sharedNames.Add(Flatten(n.Data, n.Day, n.SenderHash));
        }
        // Written here: MVC serialises with Newtonsoft, which can't read System.Text.Json nodes.
        return Content(new JsonObject { ["outcomes"] = outcomes, ["sharedNames"] = sharedNames }.ToJsonString(),
            "application/json");
    }

    /// <summary>Stores a shared name as if the given sender had sent it, so the suite can show two.</summary>
    [HttpPost("/dev/categorisation/seed")]
    public async Task<IActionResult> Seed()
    {
        if (!environment.IsDevelopment()) return NotFound();

        JsonObject? request;
        try
        {
            // Read as it is: MVC's Newtonsoft binder would reshape a name that looks like a date.
            request = await JsonNode.ParseAsync(Request.Body) as JsonObject;
        }
        catch (JsonException)
        {
            request = null;
        }
        var senderHash = request?["senderHash"]?.ToString();
        request?.Remove("senderHash");
        var data = request is null
            ? null
            : CategorisationRecordValidator.ParseSharedName(JsonSerializer.SerializeToElement(request));
        if (data is null || string.IsNullOrEmpty(senderHash))
            return Problem(title: "Invalid shared name.", statusCode: StatusCodes.Status400BadRequest);

        var now = _clock.GetUtcNow();
        await repository.AddSharedNameAsync(new StoredSharedName(Guid.NewGuid().ToString(), now,
            now.AddDays(options.SharedNameRetentionDays).ToUnixTimeSeconds(), senderHash, data));
        return StatusCode(StatusCodes.Status201Created);
    }

    [HttpPost("/dev/categorisation/reset")]
    public async Task<IActionResult> Reset()
    {
        if (!environment.IsDevelopment()) return NotFound();

        await repository.ResetAsync();
        return NoContent();
    }

    private static JsonObject Flatten<T>(T data, DateOnly day, string? senderHash)
    {
        var json = (JsonObject)JsonSerializer.SerializeToNode(data, Json)!;
        foreach (var absent in json.Where(p => p.Value is null).Select(p => p.Key).ToList())
            json.Remove(absent);
        json["day"] = day.ToString("yyyy-MM-dd");
        if (senderHash is not null) json["senderHash"] = senderHash;
        return json;
    }
}
