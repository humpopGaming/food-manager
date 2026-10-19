using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;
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

/// <summary>Claim the caller's own voice list for this device (spec 031). There is deliberately no
/// household id: the list is whatever the authenticated account has designated.</summary>
public sealed class ClaimVoiceListRequest
{
    public string? GoogleIdToken { get; set; }
    public string? DeviceId { get; set; }
}

public sealed class DisconnectAlexaRequest
{
    public string? GoogleIdToken { get; set; }
}

/// <summary>Returned by <c>POST /users/me/sign-out</c> when the account still has an active Alexa
/// link and <c>?disconnectAlexa=true</c> was not passed (FR-030). Named (not anonymous) so
/// controller tests can assert on it across the assembly boundary.</summary>
public sealed record SignOutConflictResponse(string Error = "alexa_connected");

public sealed record UserStatusResponse(
    string Email,
    string Name,
    Guid? DesignatedHouseholdId,
    string? DesignatedListName,
    bool AlexaLinked,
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
    private readonly IAppSessionTokenRepository _sessionTokens;
    private readonly ISignInMethodRepository? _signInMethods;
    private readonly EmailCodeService? _emailCodes;
    private readonly ILogger<UserAccountsController> _logger;

    public UserAccountsController(
        IUserAccountRepository userAccounts,
        IHouseholdRepository households,
        IMembershipRepository memberships,
        IHouseholdShoppingDataFactory dataFactory,
        IGoogleIdentityService googleIdentity,
        IAlexaOAuthTokenRepository alexaTokens,
        ILogger<UserAccountsController> logger,
        IAppSessionTokenRepository sessionTokens,
        ISignInMethodRepository? signInMethods = null,
        EmailCodeService? emailCodes = null)
    {
        _userAccounts = userAccounts;
        _households = households;
        _memberships = memberships;
        _dataFactory = dataFactory;
        _googleIdentity = googleIdentity;
        _alexaTokens = alexaTokens;
        _sessionTokens = sessionTokens;
        _signInMethods = signInMethods;
        _emailCodes = emailCodes;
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

        await EnsureAccountMembershipAsync(household.Id, account!);
        await _userAccounts.SetDesignatedHouseholdAsync(account!.Id, household.Id);

        return Ok(new DesignateVoiceListResponse(household.Id, household.Name));
    }

    /// <summary>A new or reinstalled phone of an account that already has a voice list gets access to
    /// it: the device becomes a member and the owner (the account is the identity, the old device is
    /// gone), and receives the list's items and categories. Safe to repeat; changes neither the
    /// designation nor any Alexa link. See specs/031-guided-alexa-connection-help/contracts.</summary>
    [HttpPost("/users/me/voice-list/claim")]
    public async Task<IActionResult> ClaimVoiceList([FromBody] ClaimVoiceListRequest request)
    {
        var (account, unauthorized) = await ResolveAccountAsync(request.GoogleIdToken);
        if (unauthorized is not null) return unauthorized;

        if (string.IsNullOrWhiteSpace(request.DeviceId))
            return Problem(title: "deviceId is required.", statusCode: StatusCodes.Status400BadRequest);

        if (account!.DesignatedHouseholdId is not Guid householdId)
            return Problem(
                title: "This account has no voice list.",
                statusCode: StatusCodes.Status404NotFound,
                extensions: new Dictionary<string, object?> { ["reason"] = "no_voice_list" });

        var household = await _households.GetByIdAsync(householdId);
        if (household is null)
            return Problem(title: "Household not found.", statusCode: StatusCodes.Status404NotFound);

        var deviceId = request.DeviceId.Trim();
        if (!await _memberships.ExistsAsync(householdId, deviceId))
            await _memberships.CreateAsync(householdId, deviceId, string.Empty);
        if (household.OwnerDeviceId != deviceId)
            await _households.SetOwnerAsync(householdId, deviceId);
        await EnsureAccountMembershipAsync(householdId, account);

        return Ok(await HouseholdSnapshot.BuildAsync(_dataFactory, householdId, household.Name, deviceId));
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

    /// <summary>Revokes the calling device's session token (only that row). Refused with
    /// <c>409 alexa_connected</c> while the account has an active Alexa link unless
    /// <paramref name="disconnectAlexa"/> is true, in which case the link is revoked and the
    /// voice-list designation cleared in the same operation — the combined "Disconnect Alexa &amp;
    /// sign out" (FR-030). The <see cref="FoodManager.Shared.Models.UserAccount"/> and its
    /// preferences are retained (FR-031).</summary>
    [HttpPost("/users/me/sign-out")]
    public async Task<IActionResult> SignOut(
        [FromQuery] bool disconnectAlexa = false,
        [FromBody] DisconnectAlexaRequest? request = null)
    {
        var (account, unauthorized) = await ResolveAccountAsync(request?.GoogleIdToken);
        if (unauthorized is not null) return unauthorized;

        var hasAlexaLink = await _alexaTokens.HasActiveTokenAsync(account!.Id);
        if (hasAlexaLink && !disconnectAlexa)
            return Conflict(new SignOutConflictResponse());

        if (hasAlexaLink && disconnectAlexa)
        {
            await _alexaTokens.RevokeAllForAccountAsync(account.Id);
            await _userAccounts.ClearDesignatedHouseholdAsync(account.Id);
        }

        var bearer = TryGetBearerToken();
        if (bearer is not null)
            await _sessionTokens.RevokeAsync(bearer);

        return NoContent();
    }

    /// <summary>Permanently deletes the caller's account (spec 020 — Play's in-app account-deletion
    /// requirement): the Alexa link, the Google-identity membership in the designated voice-list
    /// household, the account record, then every session token. Session tokens go last so that if an
    /// earlier step fails the same credential can retry. A repeat call after success is a 401 (the
    /// account and token no longer exist) — the client treats that as "already deleted". Shared
    /// households the user owns are deleted by the client beforehand through the existing owner-only
    /// endpoint; there is no account-to-household index to do it here.</summary>
    [HttpDelete("/users/me")]
    public async Task<IActionResult> DeleteAccount([FromBody] DisconnectAlexaRequest? request = null)
    {
        var (account, unauthorized) = await ResolveAccountAsync(request?.GoogleIdToken);
        if (unauthorized is not null) return unauthorized;

        await _alexaTokens.DeleteAllForAccountAsync(account!.Id);
        if (account.DesignatedHouseholdId is Guid householdId)
            await _memberships.DeleteAsync(householdId, MembershipKeys.ForAccount(account));
        // Sign-in methods go with the account (spec 030, FR-020): the same method signs in to a
        // fresh account afterwards. Before the session tokens so a failure here can retry with the
        // same credential.
        if (_signInMethods is not null)
        {
            // A live email code outlives its method otherwise: drop it with the account.
            if (_emailCodes is not null)
            {
                foreach (var method in await _signInMethods.ListForAccountAsync(account.Id))
                    if (method.Provider == SignInProviders.Email && !string.IsNullOrEmpty(method.Email))
                        await _emailCodes.DeleteForAddressAsync(method.Email);
            }
            await _signInMethods.DeleteAllForAccountAsync(account.Id);
        }
        await _userAccounts.DeleteAsync(account.Id);
        await _sessionTokens.DeleteAllForAccountAsync(account.Id);

        return NoContent();
    }

    private async Task<(FoodManager.Shared.Models.UserAccount? Account, IActionResult? Unauthorized)> ResolveAccountAsync(string? googleIdToken)
    {
        // Auth precedence (contracts/session-token-auth.md): bearer app session token first, then
        // the spec 007 googleIdToken path (which the fallback wizard and future in-app sign-in
        // still need). Purely additive — no existing request shape changes.
        var bearer = TryGetBearerToken();
        if (bearer is not null)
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

    private async Task EnsureAccountMembershipAsync(Guid householdId, FoodManager.Shared.Models.UserAccount account)
    {
        var membershipKey = MembershipKeys.ForAccount(account);
        var alreadyMember = await _memberships.ExistsAsync(householdId, membershipKey);
        if (alreadyMember) return;

        var label = string.IsNullOrWhiteSpace(account.Name) ? account.Email : account.Name;
        await _memberships.CreateAsync(householdId, membershipKey, label);
    }
}
