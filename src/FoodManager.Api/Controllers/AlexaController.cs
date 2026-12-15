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
    private readonly IUserAccountRepository _userAccounts;
    private readonly IAlexaOAuthTokenRepository _alexaTokens;

    public AlexaController(
        IHouseholdShoppingDataFactory dataFactory,
        IUserAccountRepository userAccounts,
        IAlexaOAuthTokenRepository alexaTokens)
    {
        _dataFactory = dataFactory;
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

        if (skillRequest?.Request is SessionEndedRequest)
            return Ok(ResponseBuilder.Empty());

        // "Alexa, open food manager" starts a listening session: Alexa asks what to add and
        // keeps listening, one Item per answer, until the user says they're done (or stays
        // silent through the reprompt). A one-shot "Alexa, tell food manager bread" ends at once.
        var listening = IsListening(skillRequest?.Session);

        if (skillRequest?.Request is IntentRequest { Intent.Name: "AMAZON.StopIntent" or "AMAZON.CancelIntent" or "AMAZON.NoIntent" })
            return Ok(BuildSpeechResponse(listening ? "Okay, your list is updated." : "Okay."));

        if (skillRequest?.Request is IntentRequest { Intent.Name: "AMAZON.HelpIntent" })
            return Ok(BuildListeningResponse(
                "To add one thing, say: tell food manager bread. Or say: open food manager, and add things one at a time. What would you like to add?"));

        if (skillRequest?.Request is LaunchRequest launch)
        {
            if (!AlexaRequestValidator.IsTimestampValid(launch.Timestamp))
                return Ok(BuildSpeechResponse("Sorry, this request has expired. Please try again."));
            var launchRejection = await RejectUnlessReadyAsync(skillRequest);
            if (launchRejection.Rejection is not null)
                return Ok(launchRejection.Rejection);
            return Ok(BuildListeningResponse("What shall I add?"));
        }

        if (skillRequest?.Request is not IntentRequest intentRequest)
            return Ok(BuildSpeechResponse("Welcome to your shopping list."));

        if (!AlexaRequestValidator.IsTimestampValid(intentRequest.Timestamp))
            return Ok(BuildSpeechResponse("Sorry, this request has expired. Please try again."));

        // Every add/edit/delete intent resolves to the calling Alexa account's linked household
        // (contracts/alexa-intents-v2.md) — the two rejection branches (unlinked; linked-but-no-list)
        // are handled once here, before any repository is touched.
        var (rejection, householdId) = await RejectUnlessReadyAsync(skillRequest);
        if (rejection is not null)
            return Ok(rejection);

        var repository = _dataFactory.CreateShoppingListRepository(householdId);

        return intentRequest.Intent.Name switch
        {
            "AddItemIntent" => await HandleAddItemAsync(intentRequest, repository, listening),
            "AMAZON.YesIntent" when listening => Ok(BuildListeningResponse("What would you like to add?")),
            "AMAZON.FallbackIntent" when listening => Ok(BuildListeningResponse(ListeningNotCaught)),
            "AMAZON.FallbackIntent" => Ok(BuildSpeechResponse("Sorry, I didn't catch that. Try saying: tell food manager to add, then the item.")),
            "EditItemIntent" => await HandleEditItemAsync(intentRequest, repository),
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

    /// <summary>
    /// Every request that touches a list needs a linked account with a voice list chosen: returns
    /// the spoken refusal when either is missing, else the voice list's household.
    /// </summary>
    private async Task<(SkillResponse? Rejection, Guid HouseholdId)> RejectUnlessReadyAsync(SkillRequest skillRequest)
    {
        var userAccount = await ResolveLinkedUserAccountAsync(skillRequest);
        if (userAccount is null)
            return (BuildLinkAccountResponse("You'll need to link your Food Manager account in the Alexa app before I can help with your shopping list."), Guid.Empty);

        if (userAccount.DesignatedHouseholdId is not Guid householdId)
            return (BuildSpeechResponse("You're linked, but you haven't chosen a voice list yet. Open the Food Manager app and set one from a list's menu."), Guid.Empty);

        return (null, householdId);
    }

    private async Task<IActionResult> HandleAddItemAsync(
        IntentRequest intentRequest, IShoppingListRepository repository, bool listening)
    {
        var itemName = GetSlotValue(intentRequest, "item");
        if (string.IsNullOrWhiteSpace(itemName))
            return Ok(listening
                ? BuildListeningResponse(ListeningNotCaught)
                : BuildSpeechResponse("I didn't catch the item name. Please try again."));

        // The bare "{item}" samples sometimes win over AMAZON.NoIntent, so "that's all" arrives as
        // an Item called "all". While listening, a done word ends the session instead.
        if (listening && DoneWords.Contains(itemName.Trim()))
            return Ok(BuildSpeechResponse("Okay, your list is updated."));

        var added = await repository.AddAsync(CreateItem(itemName, intentRequest));

        var quantityPrefix = added.Quantity.HasValue ? $"{added.Quantity.Value} " : "";
        return Ok(listening
            ? BuildListeningResponse($"Added {quantityPrefix}{itemName}. Anything else?",
                "Anything else to add? Say that's all when you're done.")
            : BuildSpeechResponse($"Added {quantityPrefix}{itemName}."));
    }

    private const string ListeningAttribute = "listening";

    // A word the skill doesn't know only comes through reliably after "add" (dev skill, 2026-12-15).
    private const string ListeningNotCaught = "Sorry, I didn't catch that. Try saying add, then the item.";

    private static readonly HashSet<string> DoneWords = new(StringComparer.OrdinalIgnoreCase)
    {
        "all", "that's all", "thats all", "that is all", "it", "that's it", "thats it", "that is it",
        "nothing", "nothing else", "done", "i'm done", "im done", "finished", "no", "nope", "no thanks",
    };

    // Session attributes come back from Alexa as JSON, so the flag may be a bool or a JSON token.
    private static bool IsListening(Session? session) =>
        session?.Attributes is { } attributes
        && attributes.TryGetValue(ListeningAttribute, out var value)
        && string.Equals(value?.ToString(), "true", StringComparison.OrdinalIgnoreCase);

    private static SkillResponse BuildListeningResponse(
        string text, string reprompt = "What would you like to add? Say that's all when you're done.") =>
        new()
        {
            Version = "1.0",
            SessionAttributes = new Dictionary<string, object> { [ListeningAttribute] = true },
            Response = new ResponseBody
            {
                OutputSpeech = new PlainTextOutputSpeech { Text = text },
                Reprompt = new Reprompt { OutputSpeech = new PlainTextOutputSpeech { Text = reprompt } },
                ShouldEndSession = false
            }
        };

    private async Task<IActionResult> HandleEditItemAsync(
        IntentRequest intentRequest, IShoppingListRepository repository)
    {
        var oldName = GetSlotValue(intentRequest, "item");
        var newName = GetSlotValue(intentRequest, "newItem") ?? oldName;

        if (string.IsNullOrWhiteSpace(oldName))
            return Ok(BuildSpeechResponse("I didn't catch which item to change. Please try again."));

        var all = await repository.GetAllAsync();
        var existing = all.FirstOrDefault(i => i.Name.Equals(oldName, StringComparison.OrdinalIgnoreCase));
        if (existing is null)
            return Ok(BuildSpeechResponse($"I couldn't find {oldName} on your shopping list."));

        var quantityStr = GetSlotValue(intentRequest, "quantity");
        var unit = GetSlotValue(intentRequest, "unit");
        var quantityGiven = decimal.TryParse(quantityStr, out var newQuantity);
        decimal? quantity = quantityGiven ? newQuantity : existing.Quantity;

        var updated = existing with
        {
            Name = newName ?? oldName,
            Quantity = quantity,
            Unit = string.IsNullOrWhiteSpace(unit) ? existing.Unit : unit,
            UpdatedAt = DateTimeOffset.UtcNow
        };

        // A rename is a different Item to categorise; any other change keeps the user's Category.
        if (!existing.Name.Equals(newName, StringComparison.OrdinalIgnoreCase))
            updated = updated with { CategoryId = UncategorizedId, Source = ItemSource.Voice };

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

    // The server never picks a Category for a voice Item: the app does, on-device, when it syncs (#123).
    private static ShoppingItem CreateItem(string itemName, IntentRequest intentRequest)
    {
        decimal? quantity = null;
        if (decimal.TryParse(GetSlotValue(intentRequest, "quantity"), out var qty))
            quantity = qty;

        return new ShoppingItem
        {
            Name = itemName,
            Quantity = quantity,
            Unit = GetSlotValue(intentRequest, "unit"),
            CategoryId = UncategorizedId,
            Source = ItemSource.Voice,
            CreatedAt = DateTimeOffset.UtcNow,
            UpdatedAt = DateTimeOffset.UtcNow
        };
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
