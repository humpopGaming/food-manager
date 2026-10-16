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
    private readonly IEmailCodeRepository? _repository;

    public DevEmailCodesController(IHostEnvironment environment, DevCodeSink? sink = null, IEmailCodeRepository? repository = null)
    {
        _environment = environment;
        _sink = sink;
        _repository = repository;
    }

    /// <summary>Clears every pending code, resend cooldown and rate counter (and the sink), so a
    /// device-suite run starts from a clean slate however many times it ran in the last hour.
    /// Same guards as <see cref="Latest"/>; only the local store supports it.</summary>
    [HttpPost("/dev/email-codes/reset")]
    public async Task<IActionResult> Reset()
    {
        if (!_environment.IsDevelopment() || _sink is null || _repository is not IResettableEmailCodeStore store)
            return NotFound();

        await store.ResetAsync();
        _sink.Clear();
        return NoContent();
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
