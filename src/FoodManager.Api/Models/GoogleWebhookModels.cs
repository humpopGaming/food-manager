namespace FoodManager.Api.Models;

/// <summary>Dialogflow/Actions on Google webhook request body.</summary>
public sealed class GoogleWebhookRequest
{
    public QueryResult? QueryResult { get; set; }
}

public sealed class QueryResult
{
    public IntentInfo? Intent { get; set; }
    public Dictionary<string, string?> Parameters { get; set; } = [];
}

public sealed class IntentInfo
{
    public string DisplayName { get; set; } = string.Empty;
}

/// <summary>Dialogflow fulfillment response body.</summary>
public sealed record GoogleFulfillmentResponse(string FulfillmentText);
