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
    private readonly IEventRepository _repository;

    public EventsController(IEventRepository repository)
    {
        _repository = repository;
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

        var payload = JsonSerializer.Deserialize<JsonElement>(request.Payload.ToString(Newtonsoft.Json.Formatting.None));
        var logged = await _repository.AppendAsync(request.Type, "client", payload);

        return Created(string.Empty, new { id = logged.Id });
    }
}
