using System.Text.Json;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.AspNetCoreServer;
using FoodManager.Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

/// <summary>Item names from users who turned "Help improve categorisation" on (spec 033,
/// contracts/shared-names-api.md). Unauthenticated and identifier-free. The name is stored as it
/// arrived and never logged; the address only ever becomes a daily hash.</summary>
[ApiController]
public class CategorisationSharedNamesController(
    ICategorisationQualityRepository repository,
    CategorisationQualityOptions options,
    TimeProvider? clock = null) : ControllerBase
{
    private const string Path = "/categorisation/shared-names";
    private const int MaxBodyBytes = 2 * 1024;

    private readonly TimeProvider _clock = clock ?? TimeProvider.System;

    [HttpPost(Path)]
    public async Task<IActionResult> Post()
    {
        // API Gateway throttles this exact route key (infra/lambda.tf). ASP.NET also matches other
        // cases and a trailing slash, which arrive through the unthrottled $default route.
        if (HttpContext.Items[AbstractAspNetCoreFunction.LAMBDA_REQUEST_OBJECT] is APIGatewayHttpApiV2ProxyRequest gateway
            && gateway.RouteKey != $"POST {Path}")
            return NotFound();

        // Read by hand: the size limit applies before parsing, and MVC's Newtonsoft binder would
        // reshape a name that looks like a date.
        var buffer = new byte[MaxBodyBytes + 1];
        var length = await Request.Body.ReadAtLeastAsync(buffer, buffer.Length, throwOnEndOfStream: false);
        if (length > MaxBodyBytes)
            return Problem(title: "Too large.", statusCode: StatusCodes.Status413PayloadTooLarge);

        var data = Parse(buffer.AsMemory(0, length));
        if (data is null)
            return Problem(title: "Invalid shared name.", statusCode: StatusCodes.Status400BadRequest);

        var now = _clock.GetUtcNow();
        var day = DateOnly.FromDateTime(now.UtcDateTime);
        var sender = await new SenderHasher(repository).HashAsync(RequestClientIp.From(HttpContext), day);
        if (!await repository.TryIncrementSenderAsync(day, sender, options.SharedNamesPerSenderPerDay))
        {
            return new ContentResult
            {
                Content = """{"error":"sender_daily_cap"}""",
                ContentType = "application/json",
                StatusCode = StatusCodes.Status429TooManyRequests,
            };
        }

        await repository.AddSharedNameAsync(StoredSharedName.On(now, options.SharedNameRetentionDays, sender, data));
        return StatusCode(StatusCodes.Status201Created);
    }

    private static SharedNameData? Parse(ReadOnlyMemory<byte> body)
    {
        try
        {
            using var document = JsonDocument.Parse(body);
            return CategorisationRecordValidator.ParseSharedName(document.RootElement);
        }
        catch (JsonException)
        {
            return null;
        }
    }
}
