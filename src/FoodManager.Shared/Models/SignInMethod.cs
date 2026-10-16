using System.Security.Cryptography;
using System.Text;
using SQLite;

namespace FoodManager.Shared.Models;

/// <summary>The lower-case provider constants a <see cref="SignInMethod"/> can carry (spec 030).</summary>
public static class SignInProviders
{
    public const string Google = "google";
    public const string Microsoft = "microsoft";
    public const string Amazon = "amazon";
    public const string Email = "email";

    public static bool IsKnown(string? provider) =>
        provider is Google or Microsoft or Amazon or Email;
}

/// <summary>One way to sign in to a <see cref="UserAccount"/>: a provider plus that provider's
/// stable subject for the person (spec 030, data-model.md). Unique on
/// <c>(Provider, Subject)</c> — one method belongs to at most one account. The address a provider
/// showed (<see cref="Email"/>) is display-only and is never used to match accounts (FR-011).</summary>
public class SignInMethod
{
    /// <summary>Opaque id handed to the app so a method can be removed without exposing its subject.</summary>
    [PrimaryKey]
    public Guid Id { get; set; }

    [Indexed("ux_signinmethod_provider_subject", 1, Unique = true)]
    public string Provider { get; set; } = string.Empty;

    /// <summary>Google <c>sub</c>, Microsoft ID-token <c>sub</c>, Amazon <c>user_id</c>, or for
    /// <c>email</c> the sha256 hex of the normalised address (so addresses never appear in keys).</summary>
    [Indexed("ux_signinmethod_provider_subject", 2, Unique = true)]
    public string Subject { get; set; } = string.Empty;

    [Indexed]
    public Guid UserAccountId { get; set; }

    /// <summary>The address the provider showed; for <c>email</c> the address itself. Null if withheld.</summary>
    public string? Email { get; set; }

    public DateTimeOffset AddedAt { get; set; }

    public static string NormaliseEmail(string email) => email.Trim().ToLowerInvariant();

    public static string SubjectForEmail(string email) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(NormaliseEmail(email)))).ToLowerInvariant();
}
