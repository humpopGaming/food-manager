using FoodManager.Api.Services;
using Microsoft.AspNetCore.Mvc;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

namespace FoodManager.Api.Controllers;

public sealed class PlannerSaveRequest
{
    public JObject? Document { get; set; }

    /// <summary>The revision this edit was made from (0 for the first save).</summary>
    public long BaseRevision { get; set; }
}

public sealed record PlannerResponse(JObject? Document, long Revision);

public sealed record PlannerConflictResponse(string Error, long CurrentRevision);

/// <summary>The caller's meal planner (#75), kept on their account so it comes back on a new phone: one
/// JSON document (filters, planned meals, weekly menus, excluded recipes) the app owns the shape of.
/// A save carries the revision it was made from; if another device saved first the answer is 409 and
/// nothing is changed, so one device never silently overwrites another. Nothing in the document is
/// ever logged.</summary>
[ApiController]
public class PlannerController : ControllerBase
{
    public const int MaxDocumentChars = 131072;

    private readonly IPlannerRepository _planner;
    private readonly IAppSessionTokenRepository _sessionTokens;
    private readonly IUserAccountRepository _userAccounts;

    public PlannerController(IPlannerRepository planner, IAppSessionTokenRepository sessionTokens, IUserAccountRepository userAccounts)
    {
        _planner = planner;
        _sessionTokens = sessionTokens;
        _userAccounts = userAccounts;
    }

    [HttpGet("/users/me/planner")]
    public async Task<IActionResult> Get()
    {
        var (accountId, unauthorized) = await ResolveAccountIdAsync();
        if (unauthorized is not null) return unauthorized;

        var record = await _planner.GetAsync(accountId);
        return Ok(record is null
            ? new PlannerResponse(null, 0)
            : new PlannerResponse(JObject.Parse(record.Json), record.Revision));
    }

    [HttpPut("/users/me/planner")]
    public async Task<IActionResult> Save([FromBody] PlannerSaveRequest? request)
    {
        var (accountId, unauthorized) = await ResolveAccountIdAsync();
        if (unauthorized is not null) return unauthorized;
        if (request?.Document is null || request.BaseRevision < 0)
            return Problem(title: "A planner document is required.", statusCode: StatusCodes.Status400BadRequest);

        var json = request.Document.ToString(Formatting.None);
        if (json.Length > MaxDocumentChars)
            return Problem(title: "The planner is too large.", statusCode: StatusCodes.Status400BadRequest);

        try
        {
            var saved = await _planner.SaveAsync(accountId, json, request.BaseRevision);
            return Ok(new PlannerResponse(request.Document, saved.Revision));
        }
        catch (PlannerConflictException conflict)
        {
            return Conflict(new PlannerConflictResponse("planner_conflict", conflict.CurrentRevision));
        }
    }

    private async Task<(Guid AccountId, IActionResult? Unauthorized)> ResolveAccountIdAsync()
    {
        var header = ControllerContext.HttpContext is null ? string.Empty : Request.Headers.Authorization.ToString();
        var bearer = header.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase) ? header["Bearer ".Length..].Trim() : null;
        if (string.IsNullOrEmpty(bearer))
            return (Guid.Empty, Problem(title: "A session token is required.", statusCode: StatusCodes.Status401Unauthorized));

        var accountId = await _sessionTokens.ResolveAccountAsync(bearer);
        var account = accountId is null ? null : await _userAccounts.GetByIdAsync(accountId.Value);
        return account is null
            ? (Guid.Empty, Problem(title: "Invalid or revoked session token.", statusCode: StatusCodes.Status401Unauthorized))
            : (account.Id, null);
    }
}
