using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace FoodManager.Api.Services;

/// <summary>What the server remembers across the browser round trip of a Microsoft/Amazon sign-in
/// (the OAuth <c>state</c> value): why it started and, for the app, the PKCE challenge the final
/// handoff must be redeemed with. <see cref="ProviderCodeVerifier"/> and <see cref="ProviderNonce"/> are
/// this server's own PKCE verifier and OIDC nonce for the provider round trip (never sent to it; it
/// gets only the challenge); null on a state saved before they existed.</summary>
public sealed record WebAuthState(
    string Purpose, string? CodeChallenge, string? AlexaCorrelationId,
    string? ProviderCodeVerifier = null, string? ProviderNonce = null);

/// <summary>A completed server-side provider sign-in waiting to be redeemed by the app. Single use,
/// short lived, and only redeemable with the PKCE verifier matching <see cref="CodeChallenge"/>.</summary>
public sealed record WebAuthHandoff(string Provider, string Subject, string? Email, string? Name, string CodeChallenge);

/// <summary>Proof the current account asked to merge with another: both identities were proven
/// (the bearer for the target, a fresh sign-in for the source).</summary>
public sealed record MergeTicket(Guid TargetAccountId, Guid SourceAccountId);

/// <summary>Short-lived, single-use records for the web sign-in flow and account merge (spec 030,
/// data-model.md). The caller never chooses the value: it is 256 random bits generated here and
/// only its SHA-256 is stored, so a leaked table reveals nothing redeemable. Each
/// <c>Consume*</c> is atomic — two concurrent redeems of one value can never both succeed.</summary>
public interface IWebAuthRepository
{
    Task<string> SaveStateAsync(WebAuthState state, TimeSpan? ttl = null);
    Task<WebAuthState?> ConsumeStateAsync(string value);

    Task<string> SaveHandoffAsync(WebAuthHandoff handoff, TimeSpan? ttl = null);
    Task<WebAuthHandoff?> ConsumeHandoffAsync(string value);

    Task<string> SaveMergeTicketAsync(MergeTicket ticket, TimeSpan? ttl = null);
    Task<MergeTicket?> ConsumeMergeTicketAsync(string value);
}

/// <summary>Shared helpers for the two <see cref="IWebAuthRepository"/> implementations.</summary>
internal static class WebAuthCodec
{
    public const string StateKind = "state";
    public const string HandoffKind = "handoff";
    public const string TicketKind = "ticket";

    public static readonly TimeSpan StateTtl = TimeSpan.FromMinutes(10);
    public static readonly TimeSpan HandoffTtl = TimeSpan.FromMinutes(2);
    public static readonly TimeSpan TicketTtl = TimeSpan.FromMinutes(10);

    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    public static string NewValue() =>
        Convert.ToBase64String(RandomNumberGenerator.GetBytes(32)).TrimEnd('=').Replace('+', '-').Replace('/', '_');

    public static string Hash(string value) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(value)));

    public static string Serialize<T>(T payload) => JsonSerializer.Serialize(payload, Json);

    public static T? Deserialize<T>(string payload) => JsonSerializer.Deserialize<T>(payload, Json);
}
