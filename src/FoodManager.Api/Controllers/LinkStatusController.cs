using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

/// <summary>The single success/status payload every <c>/link-status</c> mode returns
/// (contracts/link-status-api.md). Named (not anonymous) so controller tests can assert on it.</summary>
public sealed record LinkStatusResponse
{
    public string Status { get; init; } = "linked";
    public string? Email { get; init; }
    public string? Name { get; init; }
    public bool AlexaLinked { get; init; }
    public bool SignedIn { get; init; }

    /// <summary>Set on <c>not_linked</c>: this account had an Alexa link that was revoked (the app's
    /// Disconnect, or sign-out-and-disconnect). Alexa still shows the skill as enabled then, so the
    /// app tells the user to disable and re-enable the skill rather than just to enable it.</summary>
    public bool AlexaPreviouslyLinked { get; init; }

    /// <summary>Returned exactly once, at consumption. Null on idempotent re-reads and on
    /// not-linked responses.</summary>
    public string? SessionToken { get; init; }

    public Guid? DesignatedHouseholdId { get; init; }
    public string? DesignatedListName { get; init; }

    /// <summary><c>auto</c> | <c>prompt</c> | <c>pending_local</c> | null.</summary>
    public string? VoiceListSet { get; init; }

    /// <summary><c>not_owner</c> | null.</summary>
    public string? DesignationSkipped { get; init; }

    public bool IdentityChanged { get; init; }
    public string? PreviousGoogleSubject { get; init; }

    /// <summary>Always <c>identity_poll</c> — the redirect/resume-poll nonce-based modes were
    /// removed (spec 013 design doc decision 3; the client only ever used the by-identity poll,
    /// per CLAUDE.md's "Alexa Connect Experience" section). Kept on the response contract in case
    /// any client still checks this field, rather than treating a contract-shape change as free.</summary>
    public string Via { get; init; } = "identity_poll";
}

public sealed record LinkStatusSimpleResponse(string Status);

/// <summary>The app-facing endpoint that turns a completed Alexa link into
/// <em>identity + session + designation</em> (spec 012, contracts/link-status-api.md).
/// Deliberately separate from <see cref="OAuthController"/>, which serves Amazon's OAuth contract
/// and must not evolve casually — same audience-separation reasoning spec 007 used to split
/// <see cref="OAuthController"/> from <see cref="UserAccountsController"/>.
///
/// <para>The redirect-exchange / resume-poll nonce+PKCE mode (<c>POST /link-status</c>,
/// <c>GET /alexa/linked</c>, and the nonce branch of <c>POST /link-status/poll</c>) was removed
/// here — CLAUDE.md documented it as dead code the client no longer calls after the App-to-App
/// and <c>alexa://</c> web hand-offs were both removed (2026-09-01, 2026-09-04). Only the
/// by-identity poll (<c>googleIdToken</c>) remains, which is the app's actual current flow.</para></summary>
[ApiController]
public class LinkStatusController : ControllerBase
{
    private readonly IAppSessionTokenRepository _sessionTokens;
    private readonly IUserAccountRepository _userAccounts;
    private readonly IAlexaOAuthTokenRepository _alexaTokens;
    private readonly IHouseholdRepository _households;
    private readonly IGoogleIdentityService _googleIdentity;
    private readonly ILogger<LinkStatusController> _logger;
    private readonly IDeviceAuthenticator? _devices;

    public LinkStatusController(
        IAppSessionTokenRepository sessionTokens,
        IUserAccountRepository userAccounts,
        IAlexaOAuthTokenRepository alexaTokens,
        IHouseholdRepository households,
        IGoogleIdentityService googleIdentity,
        ILogger<LinkStatusController> logger,
        IDeviceAuthenticator? devices = null)
    {
        _devices = devices;
        _sessionTokens = sessionTokens;
        _userAccounts = userAccounts;
        _alexaTokens = alexaTokens;
        _households = households;
        _googleIdentity = googleIdentity;
        _logger = logger;
    }

    /// <summary>The status/poll body. <c>GoogleIdToken</c> is a secret and must travel in the
    /// request body, never the query string (F5).</summary>
    public sealed class PollRequest
    {
        public string? GoogleIdToken { get; set; }

        /// <summary>The originating device's local <c>deviceId</c> — identifies the list owner so
        /// the originating list can be auto-designated.</summary>
        public string? DeviceId { get; set; }

        /// <summary>The list the connect flow was started from. When the caller owns it, the
        /// server designates it as the voice list (FR-008).</summary>
        public Guid? OriginatingListId { get; set; }

        public string? OriginatingListName { get; set; }
    }

    /// <summary>Reads the outcome of a connect attempt by Google identity (<c>googleIdToken</c>).
    /// Takes a JSON body so the token is never captured in a request log, <c>Referer</c>, or
    /// browser history (contracts/link-status-api.md, F5).</summary>
    [HttpPost("/link-status/poll")]
    public async Task<IActionResult> Poll([FromBody] PollRequest request)
    {
        if (string.IsNullOrWhiteSpace(request.GoogleIdToken))
        {
            // Poll by account (spec 030): a signed-in caller of any sign-in method authenticates with
            // its app session token, so the check no longer needs a Google identity.
            var bearer = TryGetBearerToken();
            if (bearer is not null)
                return await ByBearerAsync(bearer, request.OriginatingListId,
                    string.IsNullOrWhiteSpace(request.DeviceId) ? null : request.DeviceId);

            return Problem(title: "googleIdToken is required.", statusCode: StatusCodes.Status400BadRequest);
        }

        return await ByIdentityAsync(request.GoogleIdToken, request.OriginatingListId,
            string.IsNullOrWhiteSpace(request.DeviceId) ? null : request.DeviceId);
    }

    private async Task<IActionResult> ByBearerAsync(string bearer, Guid? originatingListId, string? originatingDeviceId)
    {
        var accountId = await _sessionTokens.ResolveAccountAsync(bearer);
        var account = accountId is null ? null : await _userAccounts.GetByIdAsync(accountId.Value);
        if (account is null)
            return Problem(title: "Invalid or revoked session token.", statusCode: StatusCodes.Status401Unauthorized);

        if (!await _alexaTokens.HasActiveTokenAsync(account.Id))
            return Ok(await NotLinkedAsync(account));

        // The caller already holds a session token, so none is minted here.
        return Ok(await BuildLinkedResponseAsync(account, originatingListId, originatingDeviceId, sessionToken: null,
            applyDesignation: originatingListId is not null));
    }

    private string? TryGetBearerToken()
    {
        if (ControllerContext.HttpContext is null) return null;
        var header = Request.Headers.Authorization.ToString();
        return header.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase)
            ? header["Bearer ".Length..].Trim()
            : null;
    }

    private async Task<IActionResult> ByIdentityAsync(string googleIdToken, Guid? originatingListId, string? originatingDeviceId)
    {
        UserAccount account;
        try
        {
            var (subject, email, name) = await _googleIdentity.ValidateIdTokenAsync(googleIdToken);
            account = await _userAccounts.GetOrCreateByGoogleSubjectAsync(subject, email, name);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "link-status by-identity: invalid googleIdToken.");
            return Problem(title: "Invalid or expired googleIdToken.", statusCode: StatusCodes.Status401Unauthorized);
        }

        var alexaLinked = await _alexaTokens.HasActiveTokenAsync(account.Id);
        if (!alexaLinked)
            return Ok(await NotLinkedAsync(account));

        var sessionToken = await _sessionTokens.IssueAsync(account.Id, originatingDeviceId);
        return Ok(await BuildLinkedResponseAsync(account, originatingListId, originatingDeviceId, sessionToken,
            applyDesignation: originatingListId is not null));
    }

    private async Task<LinkStatusResponse> NotLinkedAsync(UserAccount account) => new()
    {
        Status = "not_linked",
        Email = account.Email,
        Name = account.Name,
        SignedIn = true,
        AlexaLinked = false,
        AlexaPreviouslyLinked = await _alexaTokens.WasEverLinkedAsync(account.Id),
        Via = "identity_poll",
    };

    private async Task<LinkStatusResponse> BuildLinkedResponseAsync(
        UserAccount account,
        Guid? originatingListId,
        string? originatingDeviceId,
        string? sessionToken,
        bool applyDesignation)
    {
        string? voiceListSet = null;
        string? designationSkipped = null;

        if (applyDesignation)
        {
            if (originatingListId is Guid listId)
            {
                var household = await _households.GetByIdAsync(listId);
                if (household is null)
                {
                    // Local-only originating list. The server MUST NOT create the household here —
                    // the client completes it through POST /users/me/voice-list (same seeding path
                    // as UserAccountsController.DesignateVoiceList).
                    voiceListSet = "pending_local";
                }
                // The owner's device id alone is not proof (other members could learn it), so the
                // request must also carry that device's secret. Fails closed without an authenticator.
                else if (household.OwnerDeviceId == originatingDeviceId
                    && _devices is not null
                    && await _devices.VerifyAsync(originatingDeviceId) == DeviceCheck.Ok)
                {
                    await _userAccounts.SetDesignatedHouseholdAsync(account.Id, household.Id);
                    voiceListSet = "auto";
                }
                else
                {
                    designationSkipped = "not_owner";
                }
            }
            else
            {
                voiceListSet = "prompt";
            }

            account = await _userAccounts.GetByIdAsync(account.Id) ?? account;
        }

        string? designatedListName = null;
        if (account.DesignatedHouseholdId is Guid designatedId)
            designatedListName = (await _households.GetByIdAsync(designatedId))?.Name;

        return new LinkStatusResponse
        {
            Status = "linked",
            Email = account.Email,
            Name = account.Name,
            AlexaLinked = true,
            SignedIn = true,
            SessionToken = sessionToken,
            DesignatedHouseholdId = account.DesignatedHouseholdId,
            DesignatedListName = designatedListName,
            VoiceListSet = voiceListSet,
            DesignationSkipped = designationSkipped,
            IdentityChanged = false,
            PreviousGoogleSubject = null,
            Via = "identity_poll",
        };
    }
}
