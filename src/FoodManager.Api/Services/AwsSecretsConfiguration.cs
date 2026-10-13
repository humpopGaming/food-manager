using System.Text.Json;
using Amazon.SecretsManager;
using Amazon.SecretsManager.Model;

namespace FoodManager.Api.Services;

/// <summary>Pulls the OAuth client secrets out of AWS Secrets Manager and folds them into
/// <see cref="IConfiguration"/> at startup (design doc T12 / spec 013 T47), so the rest of
/// <c>Program.cs</c> keeps reading plain config keys (<c>GoogleSignIn:ClientId</c>, …) with
/// no idea where the value came from.
///
/// <para>Only runs when <c>Secrets:GoogleOAuthSecretId</c> / <c>Secrets:AlexaOAuthSecretId</c>
/// are configured (the AWS Lambda sets them from <c>infra/lambda.tf</c>); local dev and CI,
/// which don't set them, are untouched and keep using user-secrets / appsettings. Each secret
/// is a JSON document <c>{ "client_id": "...", "client_secret": "..." }</c>, written by
/// <c>infra/scripts/push-secrets.sh</c>.</para></summary>
public static class AwsSecretsConfiguration
{
    public static void AddAwsOAuthSecrets(this WebApplicationBuilder builder)
    {
        var googleSecretId = builder.Configuration["Secrets:GoogleOAuthSecretId"];
        var alexaSecretId = builder.Configuration["Secrets:AlexaOAuthSecretId"];
        var hasSignInSecrets = SignInSecretKeys.Any(k => !string.IsNullOrWhiteSpace(builder.Configuration[k.SecretIdKey]));
        if (string.IsNullOrWhiteSpace(googleSecretId) && string.IsNullOrWhiteSpace(alexaSecretId) && !hasSignInSecrets)
            return;

        using var client = new AmazonSecretsManagerClient();
        var overrides = new Dictionary<string, string?>();

        if (!string.IsNullOrWhiteSpace(googleSecretId))
        {
            var (id, secret) = ReadClientCredentials(client, googleSecretId);
            overrides["GoogleSignIn:ClientId"] = id;
            overrides["GoogleSignIn:ClientSecret"] = secret;
        }

        if (!string.IsNullOrWhiteSpace(alexaSecretId))
        {
            var (id, secret) = ReadClientCredentials(client, alexaSecretId);
            overrides["Alexa:OAuthClientId"] = id;
            overrides["Alexa:OAuthClientSecret"] = secret;
        }

        // Spec 030 sign-in secrets are optional and best-effort (below), so a secret the maintainer
        // has not provisioned yet can never stop the API (and with it Alexa) from starting.
        foreach (var pair in BuildSignInOverrides(
                     builder.Configuration,
                     secretId => client.GetSecretValueAsync(new GetSecretValueRequest { SecretId = secretId })
                         .GetAwaiter().GetResult().SecretString,
                     message => Console.Error.WriteLine(message)))
        {
            overrides[pair.Key] = pair.Value;
        }

        builder.Configuration.AddInMemoryCollection(overrides);
    }

    /// <summary>How each optional spec 030 secret maps onto configuration. Microsoft and Amazon
    /// secrets are <c>{ "client_id", "client_secret" }</c>; the email-code key is <c>{ "hmac_key" }</c>.</summary>
    public static readonly (string SecretIdKey, (string JsonField, string ConfigKey)[] Fields)[] SignInSecretKeys =
    [
        ("Secrets:MicrosoftOAuthSecretId", [("client_id", "Microsoft:ClientId"), ("client_secret", "Microsoft:ClientSecret")]),
        ("Secrets:AmazonLwaSecretId", [("client_id", "Amazon:LwaClientId"), ("client_secret", "Amazon:LwaClientSecret")]),
        ("Secrets:EmailCodeHmacSecretId", [("hmac_key", "EmailCode:HmacKey")]),
    ];

    /// <summary>Reads the optional sign-in secrets through <paramref name="readSecret"/> and returns the
    /// configuration overrides. A secret that is not set, cannot be read, or is malformed is skipped
    /// (with a message that names only the secret setting, never a value) and the matching method
    /// stays unavailable.</summary>
    public static Dictionary<string, string?> BuildSignInOverrides(
        IConfiguration configuration, Func<string, string?> readSecret, Action<string> warn)
    {
        var overrides = new Dictionary<string, string?>();
        foreach (var (secretIdKey, fields) in SignInSecretKeys)
        {
            var secretId = configuration[secretIdKey];
            if (string.IsNullOrWhiteSpace(secretId)) continue;
            try
            {
                using var doc = JsonDocument.Parse(readSecret(secretId) ?? throw new InvalidOperationException("empty secret"));
                var values = new List<(string ConfigKey, string Value)>();
                foreach (var (jsonField, configKey) in fields)
                {
                    var value = doc.RootElement.GetProperty(jsonField).GetString();
                    if (string.IsNullOrWhiteSpace(value)) throw new InvalidOperationException($"missing {jsonField}");
                    values.Add((configKey, value));
                }
                foreach (var (configKey, value) in values) overrides[configKey] = value;
            }
            catch (Exception ex)
            {
                warn($"{secretIdKey} could not be read ({ex.GetType().Name}); that sign-in method stays unavailable.");
            }
        }
        return overrides;
    }

    private static (string ClientId, string ClientSecret) ReadClientCredentials(
        IAmazonSecretsManager client, string secretId)
    {
        // Startup path — a missing/malformed secret should fail loudly and stop the host,
        // not silently leave OAuth unconfigured (which surfaces much later as opaque 500s).
        var response = client.GetSecretValueAsync(new GetSecretValueRequest { SecretId = secretId })
            .GetAwaiter().GetResult();

        using var doc = JsonDocument.Parse(response.SecretString);
        var root = doc.RootElement;
        return (
            root.GetProperty("client_id").GetString()
                ?? throw new InvalidOperationException($"Secret {secretId} has no client_id."),
            root.GetProperty("client_secret").GetString()
                ?? throw new InvalidOperationException($"Secret {secretId} has no client_secret."));
    }
}
