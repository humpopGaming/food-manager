using FoodManager.Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

/// <summary>Development only: returns the latest email sign-in code for an address from the
/// in-memory <see cref="DevCodeSink"/>, so the device suite can sign in with no real inbox. The
/// sink is registered only in Development with a non-SES sender, so everywhere else this answers
/// 404 exactly like an unmapped route (it is also checked against the host environment here, as a
/// second guard, never relying on the sink's absence alone).</summary>
[ApiController]
public class DevEmailCodesController : ControllerBase
{
    private readonly DevCodeSink? _sink;
    private readonly IHostEnvironment _environment;

    public DevEmailCodesController(IHostEnvironment environment, DevCodeSink? sink = null)
    {
        _environment = environment;
        _sink = sink;
    }

    [HttpGet("/dev/email-codes/latest")]
    public IActionResult Latest([FromQuery] string? email)
    {
        if (!_environment.IsDevelopment() || _sink is null || string.IsNullOrWhiteSpace(email))
            return NotFound();

        var code = _sink.Latest(email);
        return code is null ? NotFound() : Ok(new { code });
    }
}
