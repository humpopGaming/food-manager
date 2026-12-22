using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

public sealed class GenerateInviteRequest
{
    public string? DeviceId { get; set; }
    public Guid? HouseholdId { get; set; }

    /// <summary>The shared list's display name — required (and used) only when creating a new
    /// household; ignored when re-inviting to an existing one (spec 006).</summary>
    public string? Name { get; set; }

    /// <summary>Owner-assigned name for whoever redeems this specific code — always required,
    /// on both the create and re-invite branches (spec 006, FR-029).</summary>
    public string? InviteeLabel { get; set; }

    public List<ShoppingItemDto>? Items { get; set; }
    public List<CategoryDto>? Categories { get; set; }

    /// <summary>The owner's current badge colour swatch ids, sent with every invite.</summary>
    public string? BadgeColor { get; set; }
    public string? BadgeTextColor { get; set; }
    public string? BadgeOutlineColor { get; set; }
}

public sealed record GenerateInviteResponse(Guid HouseholdId, string InviteCode, DateTimeOffset ExpiresAt);

public sealed class RedeemInviteRequest
{
    public string? DeviceId { get; set; }
}

public sealed record RedeemInviteResponse(
    Guid HouseholdId,
    string Name,
    string OwnerMemberId,
    IReadOnlyList<ShoppingItemDto> Items,
    IReadOnlyList<CategoryDto> Categories,
    string? BadgeColor = null,
    string? BadgeTextColor = null,
    string? BadgeOutlineColor = null);

public sealed class RenameHouseholdRequest
{
    public string? DeviceId { get; set; }
    public string? Name { get; set; }
}

public sealed record RenameHouseholdResponse(string Name);

/// <summary>List-level household endpoints (contracts/household-list-sync.md): the two a device
/// calls before it has an established householdId, plus rename/delete/membership management for
/// an already-shared list.</summary>
[ApiController]
public class HouseholdsController : ControllerBase
{
    private readonly IHouseholdRepository _households;
    private readonly IMembershipRepository _memberships;
    private readonly IInviteRepository _invites;
    private readonly IHouseholdShoppingDataFactory _dataFactory;
    private readonly IDeviceAuthenticator _devices;
    private readonly SharingLimiter _limiter;

    public HouseholdsController(
        IHouseholdRepository households,
        IMembershipRepository memberships,
        IInviteRepository invites,
        IHouseholdShoppingDataFactory dataFactory,
        IDeviceAuthenticator devices,
        SharingLimiter limiter)
    {
        _households = households;
        _memberships = memberships;
        _invites = invites;
        _dataFactory = dataFactory;
        _devices = devices;
        _limiter = limiter;
    }

    private string? ClientIp => RequestClientIp.From(HttpContext);

    [HttpPost("/households/invites")]
    public async Task<IActionResult> GenerateInvite([FromBody] GenerateInviteRequest request)
    {
        var check = await _devices.VerifyAsync(request.DeviceId);
        if (check != DeviceCheck.Ok) return SharingInput.DeviceProblem(this, check);
        if (string.IsNullOrWhiteSpace(request.InviteeLabel))
            return Problem(title: "inviteeLabel is required.", statusCode: StatusCodes.Status400BadRequest);

        Guid householdId;
        if (request.HouseholdId is Guid existingHouseholdId)
        {
            var existingHousehold = await _households.GetByIdAsync(existingHouseholdId);
            // The app's list can point at a household this server no longer has
            // (deleted, or created against another environment). 404 tells the
            // app to share the list afresh instead of failing every time.
            if (existingHousehold is null)
                return Problem(title: "Household not found.", statusCode: StatusCodes.Status404NotFound);
            if (existingHousehold.OwnerDeviceId != request.DeviceId)
                return Problem(
                    title: "Only the list's owner can generate an invite.",
                    statusCode: StatusCodes.Status403Forbidden);

            var isMember = await _memberships.ExistsAsync(existingHouseholdId, request.DeviceId!);
            if (!isMember)
                return Problem(
                    title: "Device is not a member of the specified household.",
                    statusCode: StatusCodes.Status400BadRequest);

            householdId = existingHouseholdId;
        }
        else
        {
            if (string.IsNullOrWhiteSpace(request.Name))
                return Problem(title: "name is required.", statusCode: StatusCodes.Status400BadRequest);
            var seed = SharingInput.Seed(request.Items, request.Categories);
            if (seed is null)
                return Problem(title: "This list has too many items to share.", statusCode: StatusCodes.Status400BadRequest);
            if (!await _limiter.TryTakeListCreationAsync(request.DeviceId!, ClientIp))
                return SharingInput.TooMany(this, "Too many lists shared from this device. Try again in an hour.");

            var household = await _households.CreateAsync(SharingInput.Cut(request.Name.Trim(), SharingInput.MaxListName), request.DeviceId!);
            householdId = household.Id;
            await _memberships.CreateAsync(householdId, request.DeviceId!, string.Empty);
            await _dataFactory.SeedAsync(householdId, seed.Value.Items, seed.Value.Categories);
        }

        if (SwatchId(request.BadgeColor) is string badgeColor)
            await _households.UpdateBadgeAsync(
                householdId, badgeColor, SwatchId(request.BadgeTextColor), SwatchId(request.BadgeOutlineColor));

        var invite = await _invites.GenerateAsync(householdId, SharingInput.Cut(request.InviteeLabel.Trim(), SharingInput.MaxLabel));
        return Created(string.Empty, new GenerateInviteResponse(householdId, invite.Code, invite.ExpiresAt));
    }

    [HttpPost("/invites/{code}/redeem")]
    public async Task<IActionResult> RedeemInvite(string code, [FromBody] RedeemInviteRequest request)
    {
        var check = await _devices.VerifyAsync(request.DeviceId);
        if (check != DeviceCheck.Ok) return SharingInput.DeviceProblem(this, check);
        var deviceId = request.DeviceId!;

        // Not a five-digit code: can't match any invite, so it is not counted as a guess.
        if (code is not { Length: 5 } || !code.All(char.IsAsciiDigit))
            return Problem(title: "Invite code not found.", statusCode: StatusCodes.Status404NotFound);

        // Codes are five digits, so every try takes an attempt first (per device and per IP) and a
        // successful redeem gives it back: only wrong guesses use up the hour's allowance.
        var slot = await _limiter.TryTakeRedeemAttemptAsync(deviceId, ClientIp);
        if (slot is null)
            return SharingInput.TooMany(this, "Too many invite codes tried. Try again in an hour.");

        // Redeems the invite AND creates the resulting Membership (labeled from the owner-assigned
        // name at invite-generation time, spec 006 FR-029/FR-030) as one atomic operation — spec 013
        // data-model.md. Previously these were two separate repository calls with no shared
        // transaction; that gap (a crash between them could leave a consumed invite with no
        // membership) is what this single call closes.
        var result = await _invites.RedeemAndCreateMembershipAsync(code, deviceId);
        if (result.Outcome == InviteRedemptionOutcome.Success) await _limiter.ReleaseAsync(slot);

        switch (result.Outcome)
        {
            case InviteRedemptionOutcome.NotFound:
                return Problem(title: "Invite code not found.", statusCode: StatusCodes.Status404NotFound);
            case InviteRedemptionOutcome.AlreadyRedeemed:
                return Problem(
                    title: "Invite code has already been used.",
                    statusCode: StatusCodes.Status409Conflict,
                    extensions: new Dictionary<string, object?> { ["reason"] = "already-redeemed" });
            case InviteRedemptionOutcome.Expired:
                return Problem(
                    title: "Invite code has expired.",
                    statusCode: StatusCodes.Status409Conflict,
                    extensions: new Dictionary<string, object?> { ["reason"] = "expired" });
        }

        var householdId = result.Invite!.HouseholdId;

        var household = await _households.GetByIdAsync(householdId);
        var shoppingListRepository = _dataFactory.CreateShoppingListRepository(householdId);
        var categoryRepository = _dataFactory.CreateCategoryRepository(householdId);
        var items = await shoppingListRepository.GetAllAsync();
        var categories = await categoryRepository.GetAllAsync();
        var categoryNamesById = categories.ToDictionary(c => c.Id, c => c.Name);

        var itemDtos = items
            .Select(i => new ShoppingItemDto(
                i.Id, i.Name, i.Quantity, i.Unit, i.CategoryId,
                categoryNamesById.GetValueOrDefault(i.CategoryId, string.Empty),
                i.Source.ToString(), i.IsPurchased, i.CreatedAt, i.UpdatedAt))
            .ToList();
        var categoryDtos = categories
            .Select(c => new CategoryDto(c.Id, c.Name, c.DisplayOrder, c.IsSystemDefault))
            .ToList();

        var members = await _memberships.GetAllForHouseholdAsync(householdId);
        var ownerMemberId = members.FirstOrDefault(m => m.DeviceId == household?.OwnerDeviceId)?.Id.ToString() ?? string.Empty;

        return Ok(new RedeemInviteResponse(
            householdId, household?.Name ?? string.Empty, ownerMemberId, itemDtos, categoryDtos,
            household?.BadgeColor, household?.BadgeTextColor, household?.BadgeOutlineColor));
    }

    /// <summary>A swatch id as stored, or null for anything missing or implausibly long.</summary>
    private static string? SwatchId(string? id) => string.IsNullOrWhiteSpace(id) || id.Length > 32 ? null : id;

    /// <summary>Renames a shared list. Any member may call this — unlike delete, rename is not
    /// owner-restricted (spec 006, FR-021). Concurrent renames resolve last-write-wins by whichever
    /// reaches the server last, matching the existing item-conflict precedent.</summary>
    [HttpPatch("/households/{householdId:guid}")]
    public async Task<IActionResult> RenameHousehold(Guid householdId, [FromBody] RenameHouseholdRequest request)
    {
        var check = await _devices.VerifyAsync(request.DeviceId);
        if (check != DeviceCheck.Ok) return SharingInput.DeviceProblem(this, check);
        if (string.IsNullOrWhiteSpace(request.Name))
            return Problem(title: "name is required.", statusCode: StatusCodes.Status400BadRequest);

        var isMember = await _memberships.ExistsAsync(householdId, request.DeviceId!);
        if (!isMember)
            return Problem(
                title: "Device is not a member of this household.",
                statusCode: StatusCodes.Status403Forbidden);

        var name = SharingInput.Cut(request.Name.Trim(), SharingInput.MaxListName);
        await _households.UpdateNameAsync(householdId, name);
        return Ok(new RenameHouseholdResponse(name));
    }

    /// <summary>Deletes a shared list — owner-only, enforced server-side regardless of what the
    /// client UI offers, since FR-020 is a security boundary (spec 006). Idempotent.</summary>
    [HttpDelete("/households/{householdId:guid}")]
    public async Task<IActionResult> DeleteHousehold(Guid householdId, [FromQuery] string? deviceId)
    {
        var check = await _devices.VerifyAsync(deviceId);
        if (check != DeviceCheck.Ok) return SharingInput.DeviceProblem(this, check);

        var household = await _households.GetByIdAsync(householdId);
        if (household is null)
        {
            return NoContent();
        }
        if (household.OwnerDeviceId != deviceId)
            return Problem(
                title: "Only the list's owner can delete it.",
                statusCode: StatusCodes.Status403Forbidden);

        await _dataFactory.DeleteDataAsync(householdId);
        var members = await _memberships.GetAllForHouseholdAsync(householdId);
        foreach (var member in members)
        {
            await _memberships.DeleteAsync(householdId, member.DeviceId);
        }
        await _households.DeleteAsync(householdId);
        return NoContent();
    }

    /// <summary>Lists a shared list's members — powers the collaborators sheet (spec 016, FR-002).
    /// Any existing member may call this; there is no owner-only restriction on reading.</summary>
    [HttpGet("/households/{householdId:guid}/members")]
    public async Task<IActionResult> GetMembers(Guid householdId, [FromQuery] string? deviceId)
    {
        var household = await _households.GetByIdAsync(householdId);
        if (household is null)
        {
            return Problem(title: "Household not found.", statusCode: StatusCodes.Status404NotFound);
        }

        var check = await _devices.VerifyAsync(deviceId);
        if (check != DeviceCheck.Ok) return SharingInput.DeviceProblem(this, check);
        if (!await _memberships.ExistsAsync(householdId, deviceId!))
            return Problem(
                title: "Not a member of this household.",
                statusCode: StatusCodes.Status403Forbidden);

        var members = await _memberships.GetAllForHouseholdAsync(householdId);
        var dtos = members
            .OrderBy(m => m.JoinedAt)
            .Select(m => new MemberDto(
                m.Id.ToString(), m.Label, m.DeviceId == household.OwnerDeviceId, m.JoinedAt, IsYou: m.DeviceId == deviceId))
            .ToList();
        return Ok(dtos);
    }

    /// <summary>Removes one member — the owner may remove anyone else, and any member may remove
    /// themselves (leave). The owner cannot leave while other members remain (spec 016, FR-004/
    /// FR-005). <paramref name="memberId"/> is a member id from <see cref="GetMembers"/>, or
    /// <c>me</c> for the caller. Idempotent: an unknown member id is already gone.</summary>
    [HttpDelete("/households/{householdId:guid}/members/{memberId}")]
    public async Task<IActionResult> RemoveMember(Guid householdId, string memberId, [FromQuery] string? callerDeviceId)
    {
        var check = await _devices.VerifyAsync(callerDeviceId);
        if (check != DeviceCheck.Ok) return SharingInput.DeviceProblem(this, check);

        var household = await _households.GetByIdAsync(householdId);
        if (household is null)
        {
            return Problem(title: "Household not found.", statusCode: StatusCodes.Status404NotFound);
        }

        var members = await _memberships.GetAllForHouseholdAsync(householdId);
        var target = memberId == "me"
            ? members.FirstOrDefault(m => m.DeviceId == callerDeviceId)
            : members.FirstOrDefault(m => m.Id.ToString().Equals(memberId, StringComparison.OrdinalIgnoreCase));

        var isSelfLeave = memberId == "me" || target?.DeviceId == callerDeviceId;
        var isOwnerActing = callerDeviceId == household.OwnerDeviceId;
        if (!isSelfLeave && !isOwnerActing)
            return Problem(
                title: "Only the owner can remove another member.",
                statusCode: StatusCodes.Status403Forbidden);

        if (target is null) return NoContent();

        if (isSelfLeave && target.DeviceId == household.OwnerDeviceId
            && members.Any(m => m.DeviceId != household.OwnerDeviceId))
            return Problem(
                title: "The owner can't leave while other members are on this list. Delete the list instead.",
                statusCode: StatusCodes.Status409Conflict);

        await _memberships.DeleteAsync(householdId, target.DeviceId);
        return NoContent();
    }
}
