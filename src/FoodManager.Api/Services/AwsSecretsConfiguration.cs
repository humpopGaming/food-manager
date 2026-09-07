using System.Text.Json;
using Amazon.SecretsManager;
using Amazon.SecretsManager.Model;

namespace FoodManager.Api.Services;

/// <summary>Pulls the OAuth client secrets out of AWS Secrets Manager and folds them into
/// <see cref="IConfiguration"/> at startup (design doc T12 / spec 013 T47), so the rest of
/// <c>Program.cs</c> keeps reading plain config keys (<c>GoogleSignIn:ClientId</c>, …) with
/// no idea where the value came from — same keys the Azure App Service settings populated.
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
        if (string.IsNullOrWhiteSpace(googleSecretId) && string.IsNullOrWhiteSpace(alexaSecretId))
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

        builder.Configuration.AddInMemoryCollection(overrides);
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
