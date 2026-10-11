using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

public sealed class AddGoogleMethodRequest
{
    public string? IdToken { get; set; }
}

public sealed class AddEmailMethodRequest
{
    public string? Email { get; set; }
    public string? Code { get; set; }
}

public sealed class AddWebMethodRequest
{
    public string? Handoff { get; set; }
    public string? CodeVerifier { get; set; }
}

public sealed class MergeRequest
{
    public string? MergeTicket { get; set; }
}

/// <summary>The signed-in account's sign-in methods: list, add, remove, and merge another account
/// into this one (spec 030, contracts/auth-api.md). Every endpoint needs the app session token
/// (<c>Authorization: Bearer</c>); removing the method used on this device never signs the device
/// out because the session belongs to the account, not to the method.</summary>
[ApiController]
public class SignInMethodsController : ControllerBase
{
    private readonly IAppSessionTokenRepository _sessionTokens;
    private readonly IUserAccountRepository _userAccounts;
    private readonly ISignInMethodRepository _signInMethods;
    private readonly SignInMethodService _methodService;
    private readonly IMembershipRepository _memberships;
    private readonly EmailCodeService? _emailCodes;
    private readonly IGoogleIdentityService? _googleIdentity;
    private readonly IWebAuthRepository? _web;
    private readonly IAlexaOAuthTokenRepository? _alexaTokens;
    private readonly AccountMergeService? _merge;
    private readonly ILogger<SignInMethodsController> _logger;

    public SignInMethodsController(
        IAppSessionTokenRepository sessionTokens,
        IUserAccountRepository userAccounts,
        ISignInMethodRepository signInMethods,
        SignInMethodService methodService,
        IMembershipRepository memberships,
        ILogger<SignInMethodsController> logger,
        EmailCodeService? emailCodes = null,
        IGoogleIdentityService? googleIdentity = null,
        IWebAuthRepository? web = null,
        IAlexaOAuthTokenRepository? alexaTokens = null,
        AccountMergeService? merge = null)
    {
        _merge = merge;
        _googleIdentity = googleIdentity;
        _web = web;
        _alexaTokens = alexaTokens;
        _sessionTokens = sessionTokens;
        _userAccounts = userAccounts;
        _signInMethods = signInMethods;
        _methodService = methodService;
        _memberships = memberships;
        _emailCodes = emailCodes;
        _logger = logger;
    }

    [HttpGet("/users/me/sign-in-methods")]
    public async Task<IActionResult> List()
    {
        var (account, unauthorized) = await ResolveAccountAsync();
        if (unauthorized is not null) return unauthorized;

        var methods = await _methodService.ListAsync(account!);
        return Ok(new { methods = methods.Select(SignInMethodService.ToDto).ToList() });
    }

    // ── Add a method ─────────────────────────────────────────────────────────────
    //
    // Adding proves the new identity (a Google ID token, an emailed code, or a browser sign-in
    // handoff) while the caller is already signed in. A method that nobody holds is attached (201);
    // one already on this account is a no-op (200); one that belongs to ANOTHER account is never
    // moved or matched by email: the caller gets a merge ticket and the two accounts' summaries and
    // must confirm explicitly (409 -> POST /users/me/merge).

    [HttpPost("/users/me/sign-in-methods/google")]
    public async Task<IActionResult> AddGoogle([FromBody] AddGoogleMethodRequest request)
    {
        var (account, unauthorized) = await ResolveAccountAsync();
        if (unauthorized is not null) return unauthorized;
        if (string.IsNullOrWhiteSpace(request.IdToken) || _googleIdentity is null)
            return Problem(title: "idToken is required.", statusCode: StatusCodes.Status400BadRequest);

        (string Subject, string Email, string Name) identity;
        try
        {
            identity = await _googleIdentity.ValidateIdTokenAsync(request.IdToken);
        }
        catch (Exception ex)
        {
            _logger.LogWarning("Add Google method: ID token rejected ({ErrorType}).", ex.GetType().Name);
            return Problem(title: "Invalid or expired Google sign-in.", statusCode: StatusCodes.Status401Unauthorized);
        }
        return await AttachAsync(account!, SignInProviders.Google, identity.Subject, identity.Email);
    }

    [HttpPost("/users/me/sign-in-methods/email/verify")]
    public async Task<IActionResult> AddEmail([FromBody] AddEmailMethodRequest request)
    {
        var (account, unauthorized) = await ResolveAccountAsync();
        if (unauthorized is not null) return unauthorized;
        if (_emailCodes is null)
            return StatusCode(StatusCodes.Status503ServiceUnavailable, new { error = "provider_unavailable" });

        var verified = await _emailCodes.VerifyAsync(request.Email ?? string.Empty, request.Code, RequestClientIp.From(HttpContext));
        switch (verified.Outcome)
        {
            case VerifyOutcome.Success:
                break;
            case VerifyOutcome.Mismatch:
                return BadRequest(new { error = "code_mismatch", attemptsLeft = verified.AttemptsLeft });
            case VerifyOutcome.Expired:
                return BadRequest(new { error = "code_expired" });
            case VerifyOutcome.RateLimited:
                return StatusCode(StatusCodes.Status429TooManyRequests,
                    new { error = "rate_limited", retryAfterSeconds = verified.RetryAfterSeconds });
            default:
                return StatusCode(StatusCodes.Status503ServiceUnavailable, new { error = "provider_unavailable" });
        }

        var address = SignInMethod.NormaliseEmail(request.Email!);
        return await AttachAsync(account!, SignInProviders.Email, SignInMethod.SubjectForEmail(address), address);
    }

    [HttpPost("/users/me/sign-in-methods/web")]
    public async Task<IActionResult> AddWeb([FromBody] AddWebMethodRequest request)
    {
        var (account, unauthorized) = await ResolveAccountAsync();
        if (unauthorized is not null) return unauthorized;

        var handoff = _web is null || string.IsNullOrWhiteSpace(request.Handoff) ? null : await _web.ConsumeHandoffAsync(request.Handoff);
        if (handoff is null || string.IsNullOrWhiteSpace(request.CodeVerifier)
            || !WebAuthController.VerifierMatches(request.CodeVerifier, handoff.CodeChallenge))
            return BadRequest(new { error = "handoff_invalid" });

        return await AttachAsync(account!, handoff.Provider, handoff.Subject, handoff.Email);
    }

    private async Task<IActionResult> AttachAsync(UserAccount account, string provider, string subject, string? email)
    {
        var method = new SignInMethod
        {
            Id = Guid.NewGuid(),
            Provider = provider,
            Subject = subject,
            UserAccountId = account.Id,
            Email = string.IsNullOrEmpty(email) ? null : email,
            AddedAt = DateTimeOffset.UtcNow,
        };

        var result = await _signInMethods.TryAddAsync(method);
        if (result.Outcome == AddSignInMethodOutcome.BelongsToOther && result.OtherAccountId is Guid otherId
            && await _userAccounts.GetByIdAsync(otherId) is null)
        {
            // The method points at an account that no longer exists: drop the stale row and attach.
            var stale = await _signInMethods.FindAsync(provider, subject);
            if (stale is not null) await _signInMethods.DeleteAsync(stale.UserAccountId, stale.Id);
            result = await _signInMethods.TryAddAsync(method);
        }

        switch (result.Outcome)
        {
            case AddSignInMethodOutcome.Added:
                if (string.IsNullOrEmpty(account.Email) && !string.IsNullOrEmpty(method.Email))
                    await _userAccounts.SetEmailAsync(account.Id, method.Email);
                return StatusCode(StatusCodes.Status201Created, await MethodsBodyAsync(account.Id));
            case AddSignInMethodOutcome.AlreadyOnThisAccount:
                return Ok(await MethodsBodyAsync(account.Id));
            default:
                return await MergeOfferAsync(account, result.OtherAccountId!.Value);
        }
    }

    private async Task<object> MethodsBodyAsync(Guid accountId)
    {
        var account = await _userAccounts.GetByIdAsync(accountId);
        var methods = account is null ? [] : await _methodService.ListAsync(account);
        return new { methods = methods.Select(SignInMethodService.ToDto).ToList() };
    }

    private async Task<IActionResult> MergeOfferAsync(UserAccount current, Guid otherId)
    {
        var other = await _userAccounts.GetByIdAsync(otherId);
        if (other is null || _web is null)
            return Problem(title: "That sign-in method can't be added right now.", statusCode: StatusCodes.Status409Conflict);

        var ticket = await _web.SaveMergeTicketAsync(new MergeTicket(current.Id, other.Id));
        var otherMethods = await _methodService.ListAsync(other);
        return Conflict(new
        {
            error = "belongs_to_other_account",
            mergeTicket = ticket,
            otherAccount = new
            {
                email = string.IsNullOrEmpty(other.Email) ? null : other.Email,
                providers = otherMethods.Select(m => m.Provider).Distinct().ToList(),
                alexaLinked = _alexaTokens is not null && await _alexaTokens.HasActiveTokenAsync(other.Id),
                hasVoiceList = other.DesignatedHouseholdId is not null,
            },
            currentAccount = new
            {
                alexaLinked = _alexaTokens is not null && await _alexaTokens.HasActiveTokenAsync(current.Id),
                hasVoiceList = current.DesignatedHouseholdId is not null,
            },
        });
    }

    /// <summary>Confirms a merge the user agreed to. The ticket proves both identities: it was issued
    /// to <em>this</em> (signed-in) account when a method of another account was proved, is single
    /// use and expires after 10 minutes. A ticket issued to a different account, used, or expired is
    /// refused (400 <c>ticket_invalid</c>) and nothing changes.</summary>
    [HttpPost("/users/me/merge")]
    public async Task<IActionResult> Merge([FromBody] MergeRequest request)
    {
        var (account, unauthorized) = await ResolveAccountAsync();
        if (unauthorized is not null) return unauthorized;

        var ticket = _web is null || string.IsNullOrWhiteSpace(request.MergeTicket)
            ? null
            : await _web.ConsumeMergeTicketAsync(request.MergeTicket);
        if (ticket is null || ticket.TargetAccountId != account!.Id || _merge is null)
            return BadRequest(new { error = "ticket_invalid" });

        var result = await _merge.MergeAsync(ticket.TargetAccountId, ticket.SourceAccountId);
        return Ok(new
        {
            methods = result.Methods.Select(SignInMethodService.ToDto).ToList(),
            alexaLinked = result.AlexaLinked,
            designatedHouseholdId = result.DesignatedHouseholdId,
        });
    }

    /// <summary>Removes one method. The last one is refused (409 <c>last_method</c>): an account
    /// always keeps a way to sign in; deleting the account is how everything is removed.</summary>
    [HttpDelete("/users/me/sign-in-methods/{provider}/{methodId}")]
    public async Task<IActionResult> Remove(string provider, string methodId)
    {
        var (account, unauthorized) = await ResolveAccountAsync();
        if (unauthorized is not null) return unauthorized;

        var methods = await _methodService.ListAsync(account!);
        var target = Guid.TryParse(methodId, out var id)
            ? methods.FirstOrDefault(m => m.Id == id && m.Provider == provider)
            : null;
        if (target is null)
            return Problem(title: "Unknown sign-in method.", statusCode: StatusCodes.Status404NotFound);

        if (methods.Count <= 1)
            return Conflict(new { error = "last_method" });

        if (!await _signInMethods.DeleteAsync(account!.Id, target.Id))
            return Problem(title: "Unknown sign-in method.", statusCode: StatusCodes.Status404NotFound);

        if (target.Provider == SignInProviders.Google && target.Subject == account.GoogleSubject)
            await ForgetLegacyGoogleSubjectAsync(account);

        if (target.Provider == SignInProviders.Email && !string.IsNullOrEmpty(target.Email) && _emailCodes is not null)
            await _emailCodes.DeleteForAddressAsync(target.Email);

        // The display address follows the methods: if it came from the one just removed, show
        // another method's address, or none.
        if (!string.IsNullOrEmpty(target.Email) && string.Equals(account.Email, target.Email, StringComparison.OrdinalIgnoreCase))
        {
            var replacement = methods.Where(m => m.Id != target.Id).Select(m => m.Email).FirstOrDefault(e => !string.IsNullOrEmpty(e));
            await _userAccounts.SetEmailAsync(account.Id, replacement ?? string.Empty);
        }

        return NoContent();
    }

    /// <summary>After the Google method is removed the account must not be found by that Google
    /// identity any more, so the legacy subject goes too; its voice-list membership (keyed
    /// <c>google:{subject}</c>) moves to the account key so the voice list keeps working.</summary>
    private async Task ForgetLegacyGoogleSubjectAsync(UserAccount account)
    {
        var oldKey = MembershipKeys.ForAccount(account);
        await _userAccounts.ClearGoogleSubjectAsync(account.Id);
        if (account.DesignatedHouseholdId is Guid householdId)
        {
            account.GoogleSubject = null;
            await _memberships.RekeyAsync(householdId, oldKey, MembershipKeys.ForAccount(account));
        }
    }

    private async Task<(UserAccount? Account, IActionResult? Unauthorized)> ResolveAccountAsync()
    {
        var header = ControllerContext.HttpContext is null ? string.Empty : Request.Headers.Authorization.ToString();
        var bearer = header.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase) ? header["Bearer ".Length..].Trim() : null;
        if (string.IsNullOrEmpty(bearer))
            return (null, Problem(title: "A session token is required.", statusCode: StatusCodes.Status401Unauthorized));

        var accountId = await _sessionTokens.ResolveAccountAsync(bearer);
        var account = accountId is null ? null : await _userAccounts.GetByIdAsync(accountId.Value);
        return account is null
            ? (null, Problem(title: "Invalid or revoked session token.", statusCode: StatusCodes.Status401Unauthorized))
            : (account, null);
    }
}
