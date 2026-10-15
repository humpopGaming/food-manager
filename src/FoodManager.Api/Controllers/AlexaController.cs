using Alexa.NET;
using Alexa.NET.Request;
using Alexa.NET.Request.Type;
using Alexa.NET.Response;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Controllers;

[ApiController]
[Route("api/alexa")]
public class AlexaController : ControllerBase
{
    private static readonly Guid UncategorizedId =
        Guid.Parse("00000000-0009-0009-0009-000000000000");

    private readonly IHouseholdShoppingDataFactory _dataFactory;
    private readonly IAiCategorizationService _categorizationService;
    private readonly IUserAccountRepository _userAccounts;
    private readonly IAlexaOAuthTokenRepository _alexaTokens;

    public AlexaController(
        IHouseholdShoppingDataFactory dataFactory,
        IAiCategorizationService categorizationService,
        IUserAccountRepository userAccounts,
        IAlexaOAuthTokenRepository alexaTokens)
    {
        _dataFactory = dataFactory;
        _categorizationService = categorizationService;
        _userAccounts = userAccounts;
        _alexaTokens = alexaTokens;
    }

    [HttpPost]
    public async Task<IActionResult> Post([FromBody] SkillRequest skillRequest)
    {
        // Skill events (manifest `events.subscriptions`) keep the server's idea of which account
        // Alexa is linked to true: Alexa keeps one link per Alexa user.
        switch (skillRequest?.Request)
        {
            case AccountLinkSkillEventRequest linked:
                await TieLinkToAlexaUserAsync(linked.Body?.AccessToken, AlexaUserId(skillRequest));
                return Ok(ResponseBuilder.Empty());
            case SkillEnablementSkillEventRequest { Type: "AlexaSkillEvent.SkillDisabled" }:
                if (AlexaUserId(skillRequest) is { } disabledBy)
                    await _alexaTokens.RevokeForAlexaUserAsync(disabledBy);
                return Ok(ResponseBuilder.Empty());
        }

        if (skillRequest?.Request is not IntentRequest intentRequest)
            return Ok(BuildSpeechResponse("Welcome to your shopping list."));

        if (!AlexaRequestValidator.IsTimestampValid(intentRequest.Timestamp))
            return Ok(BuildSpeechResponse("Sorry, this request has expired. Please try again."));

        // Every add/edit/delete intent resolves to the calling Alexa account's linked household
        // (contracts/alexa-intents-v2.md) — the two rejection branches (unlinked; linked-but-no-list)
        // are handled once here, before any repository is touched.
        var userAccount = await ResolveLinkedUserAccountAsync(skillRequest);
        if (userAccount is null)
            return Ok(BuildLinkAccountResponse("You'll need to link your Food Manager account in the Alexa app before I can help with your shopping list."));

        if (userAccount.DesignatedHouseholdId is not Guid householdId)
            return Ok(BuildSpeechResponse("You're linked, but you haven't chosen a voice list yet. Open the Food Manager app and set one from a list's menu."));

        var repository = _dataFactory.CreateShoppingListRepository(householdId);
        var categoryRepository = _dataFactory.CreateCategoryRepository(householdId);

        return intentRequest.Intent.Name switch
        {
            "AddItemIntent" => await HandleAddItemAsync(intentRequest, repository, categoryRepository),
            "EditItemIntent" => await HandleEditItemAsync(intentRequest, repository, categoryRepository),
            "DeleteItemIntent" => await HandleDeleteItemAsync(intentRequest, repository),
            "ListQueryIntent" => await HandleListQueryAsync(repository),
            _ => Ok(BuildSpeechResponse("Sorry, I didn't understand that. You can say add, change, or remove an item."))
        };
    }

    private static string? AlexaUserId(SkillRequest skillRequest)
    {
        var id = skillRequest.Session?.User?.UserId ?? skillRequest.Context?.System?.User?.UserId;
        return string.IsNullOrWhiteSpace(id) ? null : id;
    }

    private async Task TieLinkToAlexaUserAsync(string? accessToken, string? alexaUserId)
    {
        if (string.IsNullOrWhiteSpace(accessToken) || alexaUserId is null) return;
        var token = await _alexaTokens.FindByAccessTokenAsync(accessToken);
        if (token is not null)
            await _alexaTokens.BindAlexaUserAsync(token.Id, token.UserAccountId, alexaUserId);
    }

    private async Task<UserAccount?> ResolveLinkedUserAccountAsync(SkillRequest skillRequest)
    {
        var accessToken = skillRequest.Session?.User?.AccessToken;
        if (string.IsNullOrWhiteSpace(accessToken))
            return null;

        var token = await _alexaTokens.FindByAccessTokenAsync(accessToken);
        if (token is null)
            return null;

        // Links made before the skill subscribed to AccountLinked events, and any event Alexa did not
        // deliver, are tied to their Alexa user on first use.
        if (AlexaUserId(skillRequest) is { } alexaUserId && token.AlexaUserId != alexaUserId)
            await _alexaTokens.BindAlexaUserAsync(token.Id, token.UserAccountId, alexaUserId);

        return await _userAccounts.GetByIdAsync(token.UserAccountId);
    }

    private async Task<IActionResult> HandleAddItemAsync(
        IntentRequest intentRequest, IShoppingListRepository repository, ICategoryRepository categoryRepository)
    {
        var itemName = GetSlotValue(intentRequest, "item");
        if (string.IsNullOrWhiteSpace(itemName))
            return Ok(BuildSpeechResponse("I didn't catch the item name. Please try again."));

        var (item, categoryName) = await CreateItemAsync(itemName, intentRequest, categoryRepository);
        var added = await repository.AddAsync(item);

        var quantityPrefix = added.Quantity.HasValue ? $"{added.Quantity.Value} " : "";
        return Ok(BuildSpeechResponse($"Added {quantityPrefix}{itemName}."));
    }

    private async Task<IActionResult> HandleEditItemAsync(
        IntentRequest intentRequest, IShoppingListRepository repository, ICategoryRepository categoryRepository)
    {
        var oldName = GetSlotValue(intentRequest, "item");
        var newName = GetSlotValue(intentRequest, "newItem") ?? oldName;

        if (string.IsNullOrWhiteSpace(oldName))
            return Ok(BuildSpeechResponse("I didn't catch which item to change. Please try again."));

        var all = await repository.GetAllAsync();
        var existing = all.FirstOrDefault(i => i.Name.Equals(oldName, StringComparison.OrdinalIgnoreCase));
        if (existing is null)
            return Ok(BuildSpeechResponse($"I couldn't find {oldName} on your shopping list."));

        var categoryName = await _categorizationService.SuggestCategoryAsync(newName ?? oldName);
        var category = await categoryRepository.GetByNameAsync(categoryName);

        var quantityStr = GetSlotValue(intentRequest, "quantity");
        var unit = GetSlotValue(intentRequest, "unit");
        var quantityGiven = decimal.TryParse(quantityStr, out var newQuantity);
        decimal? quantity = quantityGiven ? newQuantity : existing.Quantity;

        var updated = existing with
        {
            Name = newName ?? oldName,
            Quantity = quantity,
            Unit = string.IsNullOrWhiteSpace(unit) ? existing.Unit : unit,
            CategoryId = category?.Id ?? UncategorizedId,
            UpdatedAt = DateTimeOffset.UtcNow
        };

        var saved = await repository.UpdateAsync(updated);

        var resolvedName = newName ?? oldName;
        var namePart = resolvedName.Equals(oldName, StringComparison.OrdinalIgnoreCase) ? oldName : $"{oldName} to {resolvedName}";
        var quantityPart = quantityGiven
            ? $" to {newQuantity}{(string.IsNullOrWhiteSpace(unit) ? "" : " " + unit)}"
            : "";
        return Ok(BuildSpeechResponse($"Updated {namePart}{quantityPart}."));
    }

    private async Task<IActionResult> HandleDeleteItemAsync(
        IntentRequest intentRequest, IShoppingListRepository repository)
    {
        var itemName = GetSlotValue(intentRequest, "item");
        if (string.IsNullOrWhiteSpace(itemName))
            return Ok(BuildSpeechResponse("I didn't catch which item to remove. Please try again."));

        var all = await repository.GetAllAsync();
        var existing = all.FirstOrDefault(i => i.Name.Equals(itemName, StringComparison.OrdinalIgnoreCase));
        if (existing is null)
            return Ok(BuildSpeechResponse($"I couldn't find {itemName} on your shopping list."));

        await repository.DeleteAsync(existing.Id);

        return Ok(BuildSpeechResponse($"Removed {itemName}."));
    }

    private const int ListQuerySpeechCap = 10;

    private async Task<IActionResult> HandleListQueryAsync(IShoppingListRepository repository)
    {
        var all = await repository.GetAllAsync();
        if (all.Count == 0)
            return Ok(BuildSpeechResponse("Your shopping list is empty."));

        var spoken = all.Take(ListQuerySpeechCap)
            .Select(i => i.Quantity.HasValue ? $"{i.Quantity.Value} {i.Name}" : i.Name);
        var remaining = all.Count - ListQuerySpeechCap;
        var suffix = remaining > 0 ? $", ...and {remaining} more." : ".";

        return Ok(BuildSpeechResponse($"On your list: {string.Join(", ", spoken)}{suffix}"));
    }

    private async Task<(ShoppingItem Item, string CategoryName)> CreateItemAsync(
        string itemName, IntentRequest intentRequest, ICategoryRepository categoryRepository)
    {
        var categoryName = await _categorizationService.SuggestCategoryAsync(itemName);
        var category = await categoryRepository.GetByNameAsync(categoryName);

        decimal? quantity = null;
        if (decimal.TryParse(GetSlotValue(intentRequest, "quantity"), out var qty))
            quantity = qty;

        var item = new ShoppingItem
        {
            Name = itemName,
            Quantity = quantity,
            Unit = GetSlotValue(intentRequest, "unit"),
            CategoryId = category?.Id ?? UncategorizedId,
            Source = ItemSource.Voice,
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };

        return (item, categoryName);
    }

    private static string? GetSlotValue(IntentRequest request, string slotName)
    {
        if (request.Intent.Slots is null) return null;
        return request.Intent.Slots.TryGetValue(slotName, out var slot)
            ? slot?.Value
            : null;
    }

    private static SkillResponse BuildSpeechResponse(string text, bool endSession = true) =>
        new()
        {
            Version = "1.0",
            Response = new ResponseBody
            {
                OutputSpeech = new PlainTextOutputSpeech { Text = text },
                ShouldEndSession = endSession
            }
        };

    private static SkillResponse BuildLinkAccountResponse(string text) =>
        ResponseBuilder.TellWithLinkAccountCard(text);
}
