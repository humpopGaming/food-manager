using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

public sealed class EmailStartRequest
{
    public string? Email { get; set; }
    public string? RequestId { get; set; }
}

public sealed class GoogleSignInRequest
{
    public string? IdToken { get; set; }
    public string? DeviceId { get; set; }
}

public sealed class EmailVerifyRequest
{
    public string? Email { get; set; }
    public string? Code { get; set; }
    public string? DeviceId { get; set; }
}

/// <summary>Sign-in endpoints for every method (spec 030, contracts/auth-api.md). Every success
/// returns the same <see cref="SignInResponse"/> carrying the existing app session token, so the
/// rest of the API sees one kind of caller whichever method was used. No endpoint here logs or
/// echoes an address, a code, a handoff or a token (FR-022).</summary>
[ApiController]
public class AuthController : ControllerBase
{
    private readonly IUserAccountRepository _userAccounts;
    private readonly ISignInMethodRepository _signInMethods;
    private readonly IAppSessionTokenRepository _sessionTokens;
    private readonly EmailCodeService _emailCodes;
    private readonly SignInMethodService _methodService;
    private readonly IGoogleIdentityService _googleIdentity;
    private readonly ILogger<AuthController> _logger;

    public AuthController(
        IUserAccountRepository userAccounts,
        ISignInMethodRepository signInMethods,
        IAppSessionTokenRepository sessionTokens,
        EmailCodeService emailCodes,
        SignInMethodService methodService,
        IGoogleIdentityService googleIdentity,
        ILogger<AuthController> logger)
    {
        _userAccounts = userAccounts;
        _signInMethods = signInMethods;
        _sessionTokens = sessionTokens;
        _emailCodes = emailCodes;
        _methodService = methodService;
        _googleIdentity = googleIdentity;
        _logger = logger;
    }

    /// <summary>Exchanges a Google ID token (from the app's native Google sign-in) for the app's
    /// session token. A pre-feature Google account is found through its legacy subject, so existing
    /// users keep their account, Alexa link and voice list.</summary>
    [HttpPost("/auth/google")]
    public async Task<IActionResult> Google([FromBody] GoogleSignInRequest request)
    {
        if (string.IsNullOrWhiteSpace(request.IdToken))
            return Problem(title: "idToken is required.", statusCode: StatusCodes.Status400BadRequest);

        (string Subject, string Email, string Name) identity;
        try
        {
            identity = await _googleIdentity.ValidateIdTokenAsync(request.IdToken);
        }
        catch (Exception ex)
        {
            _logger.LogWarning("Google sign-in: ID token rejected ({ErrorType}).", ex.GetType().Name);
            return Problem(title: "Invalid or expired Google sign-in.", statusCode: StatusCodes.Status401Unauthorized);
        }

        return Ok(await SignInAsync(SignInProviders.Google, identity.Subject, identity.Email, identity.Name, request.DeviceId));
    }

    /// <summary>Starts email sign-in. The response is identical whether or not the address already
    /// has an account, so it cannot be used to find out who is registered.</summary>
    [HttpPost("/auth/email/start")]
    public async Task<IActionResult> EmailStart([FromBody] EmailStartRequest request)
    {
        StartResult result;
        try
        {
            result = await _emailCodes.StartAsync(request.Email ?? string.Empty, request.RequestId, ClientIp());
        }
        catch (Exception ex)
        {
            _logger.LogError("Email start failed to send ({ErrorType}).", ex.GetType().Name);
            return StatusCode(StatusCodes.Status503ServiceUnavailable, new { error = "send_failed" });
        }

        return result.Outcome switch
        {
            StartOutcome.Sent or StartOutcome.AlreadySent => Accepted(new { resendAfterSeconds = 60 }),
            StartOutcome.InvalidAddress => Problem(title: "That does not look like an email address.", statusCode: StatusCodes.Status400BadRequest),
            StartOutcome.RateLimited => StatusCode(StatusCodes.Status429TooManyRequests,
                new { error = "rate_limited", retryAfterSeconds = result.RetryAfterSeconds }),
            _ => StatusCode(StatusCodes.Status503ServiceUnavailable, new { error = "provider_unavailable" }),
        };
    }

    [HttpPost("/auth/email/verify")]
    public async Task<IActionResult> EmailVerify([FromBody] EmailVerifyRequest request)
    {
        var verified = await _emailCodes.VerifyAsync(request.Email ?? string.Empty, request.Code);
        switch (verified.Outcome)
        {
            case VerifyOutcome.Success:
                break;
            case VerifyOutcome.Mismatch:
                return BadRequest(new { error = "code_mismatch", attemptsLeft = verified.AttemptsLeft });
            case VerifyOutcome.Expired:
                return BadRequest(new { error = "code_expired" });
            default:
                return StatusCode(StatusCodes.Status503ServiceUnavailable, new { error = "provider_unavailable" });
        }

        var address = SignInMethod.NormaliseEmail(request.Email!);
        return Ok(await SignInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail(address), address, null, request.DeviceId));
    }

    /// <summary>Resolves (or creates) the account for a proven identity and mints this device's session token.</summary>
    internal async Task<SignInResponse> SignInAsync(string provider, string subject, string? email, string? name, string? deviceId)
    {
        var startedAt = DateTimeOffset.UtcNow;
        var account = await _userAccounts.GetOrCreateBySignInAsync(provider, subject, email, name);
        // Informational only: true when this very call made the account.
        var created = account.CreatedAt >= startedAt;
        var token = await _sessionTokens.IssueAsync(account.Id, string.IsNullOrWhiteSpace(deviceId) ? null : deviceId);
        return await _methodService.BuildResponseAsync(account, token, created);
    }

    /// <summary>The caller's address for rate limiting. Behind API Gateway the last
    /// <c>X-Forwarded-For</c> entry is the one the gateway itself appended (earlier entries are
    /// client-supplied and could be forged to dodge the limit).</summary>
    private string? ClientIp()
    {
        var forwarded = Request.Headers["X-Forwarded-For"].ToString();
        if (!string.IsNullOrWhiteSpace(forwarded))
        {
            var last = forwarded.Split(',', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries).LastOrDefault();
            if (!string.IsNullOrEmpty(last)) return last;
        }
        return HttpContext.Connection.RemoteIpAddress?.ToString();
    }
}
