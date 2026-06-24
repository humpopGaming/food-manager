namespace FoodManager.Api.Controllers;

/// <summary>
/// Validates Alexa request authenticity: timestamp freshness only.
/// Full HTTPS certificate chain validation (SignatureCertChainUrl / Signature headers)
/// requires an outbound HTTP call and can be added when real Alexa skills are configured.
/// </summary>
public static class AlexaRequestValidator
{
    private const int MaxAgeSeconds = 150;

    /// <summary>
    /// Returns true if the request timestamp is within the allowed window.
    /// </summary>
    public static bool IsTimestampValid(DateTime timestamp)
        => Math.Abs((DateTime.UtcNow - timestamp).TotalSeconds) <= MaxAgeSeconds;
}
