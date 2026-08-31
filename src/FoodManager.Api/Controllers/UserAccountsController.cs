using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

public sealed class DesignateVoiceListRequest
{
    public string? GoogleIdToken { get; set; }
    public Guid? HouseholdId { get; set; }
    public string? ListName { get; set; }
    public string? DeviceId { get; set; }
    public List<ShoppingItemDto>? Items { get; set; }
    public List<CategoryDto>? Categories { get; set; }
}

public sealed record DesignateVoiceListResponse(Guid HouseholdId, string Name);

public sealed class DisconnectAlexaRequest
{
    public string? GoogleIdToken { get; set; }
}

public sealed record UserStatusResponse(
    string Email,
    string Name,
    Guid? DesignatedHouseholdId,
    string? DesignatedListName,
    bool AlexaLinked,
    Guid? DesignatedListId = null,
    bool SignedIn = false);

/// <summary>App-facing endpoints (contracts/user-voice-list-api.md), authenticated per-request by
/// a fresh Google ID token the app obtains from google_sign_in — no separate app-session token is
/// issued (spec 007).</summary>
[ApiController]
public class UserAccountsController : ControllerBase
{
    private readonly IUserAccountRepository _userAccounts;
    private readonly IHouseholdRepository _households;
    private readonly IMembershipRepository _memberships;
    private readonly IHouseholdShoppingDataFactory _dataFactory;
    private readonly IGoogleIdentityService _googleIdentity;
    private readonly IAlexaOAuthTokenRepository _alexaTokens;
    private readonly IAppSessionTokenRepository? _sessionTokens;
    private readonly ILogger<UserAccountsController> _logger;

    public UserAccountsController(
        IUserAccountRepository userAccounts,
        IHouseholdRepository households,
        IMembershipRepository memberships,
        IHouseholdShoppingDataFactory dataFactory,
        IGoogleIdentityService googleIdentity,
        IAlexaOAuthTokenRepository alexaTokens,
        ILogger<UserAccountsController> logger,
        IAppSessionTokenRepository? sessionTokens = null)
    {
        _userAccounts = userAccounts;
        _households = households;
        _memberships = memberships;
        _dataFactory = dataFactory;
        _googleIdentity = googleIdentity;
        _alexaTokens = alexaTokens;
        _sessionTokens = sessionTokens;
        _logger = logger;
    }

    /// <summary>True when this request authenticated with an app session token (bearer) rather
    /// than a Google ID token — surfaced as <c>signedIn</c> in the status payload.</summary>
    private bool _authenticatedViaSessionToken;

    [HttpPost("/users/me/voice-list")]
    public async Task<IActionResult> DesignateVoiceList([FromBody] DesignateVoiceListRequest request)
    {
        var (account, unauthorized) = await ResolveAccountAsync(request.GoogleIdToken);
        if (unauthorized is not null) return unauthorized;

        if (string.IsNullOrWhiteSpace(request.DeviceId))
            return Problem(title: "deviceId is required.", statusCode: StatusCodes.Status400BadRequest);

        FoodManager.Shared.Models.Household household;
        if (request.HouseholdId is Guid existingHouseholdId)
        {
            var existing = await _households.GetByIdAsync(existingHouseholdId);
            if (existing is null)
                return Problem(title: "Household not found.", statusCode: StatusCodes.Status404NotFound);
            if (existing.OwnerDeviceId != request.DeviceId)
                return Problem(
                    title: "Only the list's owner can designate it as their voice list.",
                    statusCode: StatusCodes.Status403Forbidden);

            household = existing;
        }
        else
        {
            if (string.IsNullOrWhiteSpace(request.ListName))
                return Problem(title: "listName is required when householdId is absent.", statusCode: StatusCodes.Status400BadRequest);

            household = await _households.CreateAsync(request.ListName, request.DeviceId);
            await _memberships.CreateAsync(household.Id, request.DeviceId, string.Empty);
            await _dataFactory.SeedAsync(
                household.Id,
                (IReadOnlyList<ShoppingItemDto>?)request.Items ?? [],
                (IReadOnlyList<CategoryDto>?)request.Categories ?? []);
        }

        await EnsureGoogleMembershipAsync(household.Id, account!);
        await _userAccounts.SetDesignatedHouseholdAsync(account!.Id, household.Id);

        return Ok(new DesignateVoiceListResponse(household.Id, household.Name));
    }

    [HttpGet("/users/me")]
    public async Task<IActionResult> GetStatus([FromQuery] string? googleIdToken)
    {
        var (account, unauthorized) = await ResolveAccountAsync(googleIdToken);
        if (unauthorized is not null) return unauthorized;

        string? designatedListName = null;
        if (account!.DesignatedHouseholdId is Guid householdId)
        {
            var household = await _households.GetByIdAsync(householdId);
            designatedListName = household?.Name;
        }

        var alexaLinked = await _alexaTokens.HasActiveTokenAsync(account.Id);

        return Ok(new UserStatusResponse(
            account.Email, account.Name, account.DesignatedHouseholdId, designatedListName, alexaLinked,
            DesignatedListId: account.DesignatedHouseholdId,
            SignedIn: _authenticatedViaSessionToken));
    }

    [HttpDelete("/users/me/alexa-link")]
    public async Task<IActionResult> DisconnectAlexa([FromBody] DisconnectAlexaRequest request)
    {
        var (account, unauthorized) = await ResolveAccountAsync(request.GoogleIdToken);
        if (unauthorized is not null) return unauthorized;

        await _alexaTokens.RevokeAllForAccountAsync(account!.Id);
        return NoContent();
    }

    /// <summary>Unlinks whichever list is currently designated as the Alexa voice list, without
    /// disconnecting the Alexa OAuth link itself (that's <see cref="DisconnectAlexa"/>) — lets the
    /// user go back to "linked, no list yet" (FR-016) rather than forcing a full reconnect.</summary>
    [HttpDelete("/users/me/voice-list")]
    public async Task<IActionResult> UnlinkVoiceList([FromBody] DisconnectAlexaRequest request)
    {
        var (account, unauthorized) = await ResolveAccountAsync(request.GoogleIdToken);
        if (unauthorized is not null) return unauthorized;

        await _userAccounts.ClearDesignatedHouseholdAsync(account!.Id);
        return NoContent();
    }

    private async Task<(FoodManager.Shared.Models.UserAccount? Account, IActionResult? Unauthorized)> ResolveAccountAsync(string? googleIdToken)
    {
        // Auth precedence (contracts/session-token-auth.md): bearer app session token first, then
        // the spec 007 googleIdToken path (which the fallback wizard and future in-app sign-in
        // still need). Purely additive — no existing request shape changes.
        var bearer = TryGetBearerToken();
        if (_sessionTokens is not null && bearer is not null)
        {
            var accountId = await _sessionTokens.ResolveAccountAsync(bearer);
            if (accountId is null)
                return (null, Problem(title: "Invalid or revoked session token.", statusCode: StatusCodes.Status401Unauthorized));

            var bearerAccount = await _userAccounts.GetByIdAsync(accountId.Value);
            if (bearerAccount is null)
                return (null, Problem(title: "Invalid or revoked session token.", statusCode: StatusCodes.Status401Unauthorized));

            _authenticatedViaSessionToken = true;
            return (bearerAccount, null);
        }

        if (string.IsNullOrWhiteSpace(googleIdToken))
        {
            return (null, Problem(title: "googleIdToken is required.", statusCode: StatusCodes.Status401Unauthorized));
        }

        try
        {
            var (subject, email, name) = await _googleIdentity.ValidateIdTokenAsync(googleIdToken);
            var account = await _userAccounts.GetOrCreateByGoogleSubjectAsync(subject, email, name);
            return (account, null);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Google ID token validation failed.");
            return (null, Problem(title: "Invalid or expired googleIdToken.", statusCode: StatusCodes.Status401Unauthorized));
        }
    }

    private string? TryGetBearerToken()
    {
        if (ControllerContext.HttpContext is null) return null;
        var header = Request.Headers.Authorization.ToString();
        return header.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase)
            ? header["Bearer ".Length..].Trim()
            : null;
    }

    private async Task EnsureGoogleMembershipAsync(Guid householdId, FoodManager.Shared.Models.UserAccount account)
    {
        var googleDeviceId = $"google:{account.GoogleSubject}";
        var alreadyMember = await _memberships.ExistsAsync(householdId, googleDeviceId);
        if (alreadyMember) return;

        var label = string.IsNullOrWhiteSpace(account.Name) ? account.Email : account.Name;
        await _memberships.CreateAsync(householdId, googleDeviceId, label);
    }
}
