using System.Security.Cryptography;
using System.Text;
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

    /// <summary>Returned exactly once, at consumption. Null on idempotent re-reads and on
    /// by-identity/not-linked responses.</summary>
    public string? SessionToken { get; init; }

    public Guid? DesignatedHouseholdId { get; init; }
    public string? DesignatedListName { get; init; }

    /// <summary><c>auto</c> | <c>prompt</c> | <c>pending_local</c> | null.</summary>
    public string? VoiceListSet { get; init; }

    /// <summary><c>not_owner</c> | null.</summary>
    public string? DesignationSkipped { get; init; }

    public bool IdentityChanged { get; init; }
    public string? PreviousGoogleSubject { get; init; }

    /// <summary><c>redirect</c> | <c>resume_poll</c> | <c>identity_poll</c>.</summary>
    public string Via { get; init; } = "redirect";
}

public sealed record LinkStatusSimpleResponse(string Status);

public sealed record LinkStatusGrantErrorResponse(string Error);

/// <summary>Returned <c>409</c> when the account that completed the linking flow differs from the
/// account the attempt was initiated as (F012-3). No session token is minted; the client turns
/// this into the reconciliation card.
///
/// <para>Deliberately discloses <em>nothing</em> about the completing account. Reaching this
/// response only proves possession of the nonce and the PKCE verifier, which is not entitlement to
/// a third party's email or name; the card reads "a different account". <c>PreviousGoogleSubject</c>
/// is safe because it is the caller's own initiating identity, echoed back from the attempt it
/// created.</para></summary>
public sealed record LinkStatusIdentityMismatchResponse(string Error, string? Email, string? PreviousGoogleSubject);

/// <summary>The app-facing endpoint that turns a completed Alexa link into
/// <em>identity + session + designation</em> (spec 012, contracts/link-status-api.md).
/// Deliberately separate from <see cref="OAuthController"/>, which serves Amazon's OAuth contract
/// and must not evolve casually — same audience-separation reasoning spec 007 used to split
/// <see cref="OAuthController"/> from <see cref="UserAccountsController"/>.</summary>
[ApiController]
public class LinkStatusController : ControllerBase
{
    private readonly IConnectAttemptRepository _connectAttempts;
    private readonly IAppSessionTokenRepository _sessionTokens;
    private readonly IUserAccountRepository _userAccounts;
    private readonly IAlexaOAuthTokenRepository _alexaTokens;
    private readonly IHouseholdRepository _households;
    private readonly IMembershipRepository _memberships;
    private readonly IGoogleIdentityService _googleIdentity;
    private readonly ILogger<LinkStatusController> _logger;

    public LinkStatusController(
        IConnectAttemptRepository connectAttempts,
        IAppSessionTokenRepository sessionTokens,
        IUserAccountRepository userAccounts,
        IAlexaOAuthTokenRepository alexaTokens,
        IHouseholdRepository households,
        IMembershipRepository memberships,
        IGoogleIdentityService googleIdentity,
        ILogger<LinkStatusController> logger)
    {
        _connectAttempts = connectAttempts;
        _sessionTokens = sessionTokens;
        _userAccounts = userAccounts;
        _alexaTokens = alexaTokens;
        _households = households;
        _memberships = memberships;
        _googleIdentity = googleIdentity;
        _logger = logger;
    }

    public sealed class CreateConnectAttemptRequest
    {
        public string? Nonce { get; set; }
        public string? CodeChallenge { get; set; }
        public Guid? OriginatingListId { get; set; }
        public string? OriginatingListName { get; set; }
        public string? DeviceId { get; set; }
        public string? InitiatingGoogleSubject { get; set; }
    }

    /// <summary>The app registers a connect attempt here (nonce + PKCE challenge + originating
    /// context) immediately before launching Amazon's authorize URL. The verifier itself never
    /// leaves the device until the exchange (research.md §4).</summary>
    [HttpPost("/link-status")]
    public async Task<IActionResult> CreateAttempt([FromBody] CreateConnectAttemptRequest request)
    {
        if (string.IsNullOrWhiteSpace(request.Nonce)
            || string.IsNullOrWhiteSpace(request.CodeChallenge)
            || string.IsNullOrWhiteSpace(request.DeviceId))
        {
            return Problem(title: "nonce, codeChallenge and deviceId are required.", statusCode: StatusCodes.Status400BadRequest);
        }

        await _connectAttempts.CreateAsync(
            request.Nonce,
            request.CodeChallenge,
            request.OriginatingListId,
            request.OriginatingListName,
            request.DeviceId,
            string.IsNullOrWhiteSpace(request.InitiatingGoogleSubject) ? null : request.InitiatingGoogleSubject);

        return Ok(new LinkStatusSimpleResponse("created"));
    }

    /// <summary>The status/poll body. The PKCE verifier and the Google ID token are secrets and
    /// must travel in the request body, never the query string (RFC 7636 §4.5; F5) — a leaked
    /// access-log line carrying <c>nonce</c> + <c>codeVerifier</c> together would be enough to
    /// complete the exchange.</summary>
    public sealed class PollRequest
    {
        public string? Nonce { get; set; }
        public string? Code { get; set; }
        public string? CodeVerifier { get; set; }
        public string? GoogleIdToken { get; set; }

        /// <summary>The originating device's local <c>deviceId</c>. Bound on consumption (F012-1
        /// partial mitigation of the confused-deputy risk) so a nonce leaked to another device
        /// can't be redeemed there. See contracts/link-status-api.md. On the by-identity path it
        /// identifies the list owner so the originating list can be auto-designated.</summary>
        public string? DeviceId { get; set; }

        /// <summary>By-identity path only: the list the connect flow was started from. When the
        /// caller owns it, the server designates it as the voice list (FR-008).</summary>
        public Guid? OriginatingListId { get; set; }

        public string? OriginatingListName { get; set; }
    }

    /// <summary>Reads the outcome of a connect attempt — redirect-exchange / resume-poll (by
    /// <c>nonce</c> + <c>codeVerifier</c>) or by-identity (<c>googleIdToken</c> only). Separate route
    /// from the attempt-creation <c>POST /link-status</c>; both take a JSON body so no secret is ever
    /// captured in a request log, <c>Referer</c>, or browser history (contracts/link-status-api.md, F5).</summary>
    [HttpPost("/link-status/poll")]
    public async Task<IActionResult> Poll([FromBody] PollRequest request)
    {
        var nonce = request.Nonce;
        var code = request.Code;
        var code_verifier = request.CodeVerifier;
        var googleIdToken = request.GoogleIdToken;

        if (!string.IsNullOrWhiteSpace(googleIdToken) && string.IsNullOrWhiteSpace(nonce))
            return await ByIdentityAsync(googleIdToken, request.OriginatingListId,
                string.IsNullOrWhiteSpace(request.DeviceId) ? null : request.DeviceId);

        if (string.IsNullOrWhiteSpace(nonce))
            return Problem(title: "nonce or googleIdToken is required.", statusCode: StatusCodes.Status400BadRequest);

        var attempt = await _connectAttempts.GetByNonceAsync(nonce);
        if (attempt is null)
            return NotFound(new LinkStatusSimpleResponse("unknown"));

        if (attempt.UserAccountId is null && attempt.ExpiresAt <= DateTimeOffset.UtcNow)
            return StatusCode(StatusCodes.Status410Gone, new LinkStatusSimpleResponse("expired"));

        // PKCE is mandatory on EVERY nonce-based call — redirect-exchange AND resume-poll (F1).
        // The nonce travels as the OAuth `state` in redirect URLs and access logs, so it is not
        // secret enough to be the sole factor. Only the originating device persists the verifier
        // (SessionTokenStore), so requiring it stops an attacker holding just the nonce without
        // breaking the resume-poll guarantee (SC-003). Checked BEFORE TryConsume / before `pending`.
        if (string.IsNullOrWhiteSpace(code_verifier)
            || !FixedTimeEquals(S256(code_verifier), attempt.CodeChallenge))
        {
            _logger.LogWarning("link-status: missing or mismatched code_verifier for nonce (security event).");
            return BadRequest(new LinkStatusGrantErrorResponse("invalid_grant"));
        }
        // `code` is not validated (the attempt never stored it); it is retained only as a
        // non-authoritative hint for labelling `via` (redirect vs resume_poll) in telemetry.

        if (attempt.UserAccountId is null)
            return Ok(new LinkStatusSimpleResponse("pending"));

        // F012-3: when the attempt recorded an initiating identity and the *server-bound* completing
        // account differs, refuse to mint a session token — return 409 so the client shows the
        // reconciliation card / a hard stop, rather than silently issuing a session for whichever
        // account completed the flow. Never gated on a client-supplied field (an attacker would
        // just omit it); the client-side local compare is the backstop when there is no initiating
        // identity on the attempt.
        if (attempt.InitiatingGoogleSubject is { Length: > 0 } initiatingSub)
        {
            var boundAcc = await _userAccounts.GetByIdAsync(attempt.UserAccountId.Value);
            if (boundAcc is not null
                && !string.Equals(initiatingSub, boundAcc.GoogleSubject, StringComparison.Ordinal)
                && !string.Equals(initiatingSub, boundAcc.Email, StringComparison.OrdinalIgnoreCase))
            {
                _logger.LogWarning("link-status: completing identity differs from the initiating identity — token issuance rejected (F012-3).");
                // Email/Name of `boundAcc` are deliberately NOT returned — see the record's remarks.
                return Conflict(new LinkStatusIdentityMismatchResponse("identity_mismatch", null, initiatingSub));
            }
        }

        var consumed = await _connectAttempts.TryConsumeAsync(nonce, string.IsNullOrWhiteSpace(request.DeviceId) ? null : request.DeviceId);
        switch (consumed.Outcome)
        {
            case ConnectAttemptConsumeOutcome.NotFound:
                return NotFound(new LinkStatusSimpleResponse("unknown"));
            case ConnectAttemptConsumeOutcome.Expired:
                return StatusCode(StatusCodes.Status410Gone, new LinkStatusSimpleResponse("expired"));
            case ConnectAttemptConsumeOutcome.NotBound:
                return Ok(new LinkStatusSimpleResponse("pending"));
            case ConnectAttemptConsumeOutcome.AlreadyConsumed:
            {
                var acc = await _userAccounts.GetByIdAsync(consumed.Attempt!.UserAccountId!.Value);
                if (acc is null) return NotFound(new LinkStatusSimpleResponse("unknown"));
                // Idempotent re-read: no new session token, designation not re-applied.
                return Ok(await BuildLinkedResponseAsync(acc, consumed.Attempt, sessionToken: null, applyDesignation: false));
            }
            case ConnectAttemptConsumeOutcome.Consumed:
            default:
            {
                var acc = await _userAccounts.GetByIdAsync(consumed.Attempt!.UserAccountId!.Value);
                if (acc is null) return NotFound(new LinkStatusSimpleResponse("unknown"));
                var sessionToken = await _sessionTokens.IssueAsync(acc.Id);
                return Ok(await BuildLinkedResponseAsync(acc, consumed.Attempt, sessionToken, applyDesignation: true, via: string.IsNullOrWhiteSpace(code) ? "resume_poll" : "redirect"));
            }
        }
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
            return Ok(new LinkStatusResponse { Status = "not_linked", Email = account.Email, Name = account.Name, SignedIn = true, AlexaLinked = false, Via = "identity_poll" });

        var sessionToken = await _sessionTokens.IssueAsync(account.Id, originatingDeviceId);
        return Ok(await BuildLinkedResponseAsync(account, originatingListId, originatingDeviceId, initiatingGoogleSubject: null,
            sessionToken, applyDesignation: originatingListId is not null, via: "identity_poll"));
    }

    private Task<LinkStatusResponse> BuildLinkedResponseAsync(
        UserAccount account,
        ConnectAttempt? connectAttempt,
        string? sessionToken,
        bool applyDesignation,
        string via = "redirect")
        => BuildLinkedResponseAsync(account, connectAttempt?.OriginatingListId, connectAttempt?.OriginatingDeviceId,
            connectAttempt?.InitiatingGoogleSubject, sessionToken, applyDesignation, via);

    private async Task<LinkStatusResponse> BuildLinkedResponseAsync(
        UserAccount account,
        Guid? originatingListId,
        string? originatingDeviceId,
        string? initiatingGoogleSubject,
        string? sessionToken,
        bool applyDesignation,
        string via = "redirect")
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
                    // Local-only originating list. The server MUST NOT create the household here:
                    // a ConnectAttempt carries no Items or Categories, so anything it created would
                    // be an empty household, and the client would never learn its id — leaving the
                    // local list unpromoted, its items un-uploaded, and Alexa writing into a list
                    // the user cannot see (while the drawer showed their own list as "Alexa is
                    // using <name>", i.e. a different list).
                    //
                    // Instead: report that designation is still owed for a local list. The client
                    // completes it through POST /users/me/voice-list — the same path
                    // UserAccountsController.DesignateVoiceList serves — which seeds the new
                    // household from the list's Items/Categories via IHouseholdShoppingDataFactory
                    // and returns the household id the client records on the local list
                    // (ListRepository.setHouseholdId). One seeding path, not two.
                    voiceListSet = "pending_local";
                }
                else if (household.OwnerDeviceId == originatingDeviceId)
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

        // The app records the initiating identity as the Google subject when it has one, else the
        // signed-in email (the client never sees the peer's Google subject) — so compare against
        // both (FR-033, F3).
        var identityChanged =
            initiatingGoogleSubject is { Length: > 0 } initiating
            && !string.Equals(initiating, account.GoogleSubject, StringComparison.Ordinal)
            && !string.Equals(initiating, account.Email, StringComparison.OrdinalIgnoreCase);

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
            IdentityChanged = identityChanged,
            PreviousGoogleSubject = identityChanged ? initiatingGoogleSubject : null,
            Via = via
        };
    }

    /// <summary>The <c>redirect_uri</c> registered with Amazon. Android intercepts it as a verified
    /// App Link when Food Manager is installed; otherwise this minimal page tells the user to reopen
    /// the app, whose next foreground poll picks the link up. Must never 404, and neither the
    /// <c>code</c> nor the <c>state</c> (nonce) query string is written to the request log — the
    /// nonce is a PKCE-paired factor and must not leak (contracts/link-status-api.md, F1).</summary>
    [HttpGet("/alexa/linked")]
    public ContentResult Landing()
    {
        const string html =
            "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\">" +
            "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">" +
            "<title>Food Manager</title></head><body style=\"font-family:sans-serif;max-width:32rem;margin:3rem auto;padding:0 1rem\">" +
            "<h1>Almost done</h1><p>Reopen Food Manager to finish connecting Alexa. " +
            "It will pick up where you left off automatically.</p></body></html>";
        return Content(html, "text/html");
    }

    private static string S256(string codeVerifier)
    {
        var hash = SHA256.HashData(Encoding.ASCII.GetBytes(codeVerifier));
        return Convert.ToBase64String(hash).TrimEnd('=').Replace('+', '-').Replace('/', '_');
    }

    private static bool FixedTimeEquals(string a, string b) =>
        CryptographicOperations.FixedTimeEquals(Encoding.ASCII.GetBytes(a), Encoding.ASCII.GetBytes(b));
}
