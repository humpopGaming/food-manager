using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

public sealed class GenerateInviteRequest
{
    public string? DeviceId { get; set; }
    public Guid? HouseholdId { get; set; }
    public List<ShoppingItemDto>? Items { get; set; }
    public List<CategoryDto>? Categories { get; set; }
}

public sealed record GenerateInviteResponse(Guid HouseholdId, string InviteCode, DateTimeOffset ExpiresAt);

public sealed class RedeemInviteRequest
{
    public string? DeviceId { get; set; }
}

public sealed record RedeemInviteResponse(Guid HouseholdId, IReadOnlyList<ShoppingItemDto> Items, IReadOnlyList<CategoryDto> Categories);

/// <summary>The only two endpoints a device calls before it has an established
/// householdId (contracts/household-invites-api.md).</summary>
[ApiController]
public class HouseholdsController : ControllerBase
{
    private readonly IHouseholdRepository _households;
    private readonly IMembershipRepository _memberships;
    private readonly IInviteRepository _invites;
    private readonly IHouseholdShoppingDataFactory _dataFactory;

    public HouseholdsController(
        IHouseholdRepository households,
        IMembershipRepository memberships,
        IInviteRepository invites,
        IHouseholdShoppingDataFactory dataFactory)
    {
        _households = households;
        _memberships = memberships;
        _invites = invites;
        _dataFactory = dataFactory;
    }

    [HttpPost("/households/invites")]
    public async Task<IActionResult> GenerateInvite([FromBody] GenerateInviteRequest request)
    {
        if (string.IsNullOrWhiteSpace(request.DeviceId))
            return Problem(title: "deviceId is required.", statusCode: StatusCodes.Status400BadRequest);

        Guid householdId;
        if (request.HouseholdId is Guid existingHouseholdId)
        {
            var isMember = await _memberships.ExistsAsync(existingHouseholdId, request.DeviceId);
            if (!isMember)
                return Problem(
                    title: "Device is not a member of the specified household.",
                    statusCode: StatusCodes.Status400BadRequest);

            householdId = existingHouseholdId;
        }
        else
        {
            var household = await _households.CreateAsync();
            householdId = household.Id;
            await _memberships.CreateAsync(householdId, request.DeviceId);
            await _dataFactory.SeedAsync(
                householdId,
                (IReadOnlyList<ShoppingItemDto>?)request.Items ?? [],
                (IReadOnlyList<CategoryDto>?)request.Categories ?? []);
        }

        var invite = await _invites.GenerateAsync(householdId);
        return Created(string.Empty, new GenerateInviteResponse(householdId, invite.Code, invite.ExpiresAt));
    }

    [HttpPost("/invites/{code}/redeem")]
    public async Task<IActionResult> RedeemInvite(string code, [FromBody] RedeemInviteRequest request)
    {
        if (string.IsNullOrWhiteSpace(request.DeviceId))
            return Problem(title: "deviceId is required.", statusCode: StatusCodes.Status400BadRequest);

        var result = await _invites.RedeemAsync(code, request.DeviceId);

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
        await _memberships.CreateAsync(householdId, request.DeviceId);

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

        return Ok(new RedeemInviteResponse(householdId, itemDtos, categoryDtos));
    }
}
