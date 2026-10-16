using FoodManager.Api.Services;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>The spec 030 sign-in secrets are folded into configuration like the Google and Alexa
/// ones, but best-effort: a secret that is missing or unreadable must never stop the API starting.</summary>
public class AwsSecretsConfigurationTests
{
    private static IConfiguration Config(params (string Key, string Value)[] values) =>
        new ConfigurationBuilder().AddInMemoryCollection(values.ToDictionary(v => v.Key, v => (string?)v.Value)).Build();

    private static readonly Dictionary<string, string> Secrets = new()
    {
        ["arn:ms"] = "{\"client_id\":\"ms-id\",\"client_secret\":\"ms-secret\"}",
        ["arn:amzn"] = "{\"client_id\":\"lwa-id\",\"client_secret\":\"lwa-secret\"}",
        ["arn:hmac"] = "{\"hmac_key\":\"the-hmac-key\"}",
    };

    [Fact]
    public void FoldsMicrosoftAmazonAndEmailCodeSecretsIntoConfigKeys()
    {
        var config = Config(
            ("Secrets:MicrosoftOAuthSecretId", "arn:ms"),
            ("Secrets:AmazonLwaSecretId", "arn:amzn"),
            ("Secrets:EmailCodeHmacSecretId", "arn:hmac"));

        var overrides = AwsSecretsConfiguration.BuildSignInOverrides(config, id => Secrets[id], _ => { });

        Assert.Equal("ms-id", overrides["Microsoft:ClientId"]);
        Assert.Equal("ms-secret", overrides["Microsoft:ClientSecret"]);
        Assert.Equal("lwa-id", overrides["Amazon:LwaClientId"]);
        Assert.Equal("lwa-secret", overrides["Amazon:LwaClientSecret"]);
        Assert.Equal("the-hmac-key", overrides["EmailCode:HmacKey"]);
    }

    [Fact]
    public void WithNoSecretIdsConfigured_ReadsNothing()
    {
        var reads = 0;

        var overrides = AwsSecretsConfiguration.BuildSignInOverrides(Config(), id => { reads++; return null; }, _ => { });

        Assert.Empty(overrides);
        Assert.Equal(0, reads);
    }

    [Fact]
    public void ASecretThatCannotBeRead_IsSkipped_AndTheOthersStillLoad()
    {
        var warnings = new List<string>();
        var config = Config(("Secrets:MicrosoftOAuthSecretId", "arn:ms"), ("Secrets:AmazonLwaSecretId", "arn:amzn"));

        var overrides = AwsSecretsConfiguration.BuildSignInOverrides(
            config, id => id == "arn:ms" ? throw new InvalidOperationException("ResourceNotFound with secret text") : Secrets[id],
            warnings.Add);

        Assert.DoesNotContain("Microsoft:ClientId", overrides.Keys);
        Assert.Equal("lwa-id", overrides["Amazon:LwaClientId"]);
        var warning = Assert.Single(warnings);
        Assert.Contains("Secrets:MicrosoftOAuthSecretId", warning);
        Assert.DoesNotContain("secret text", warning);
    }

    [Fact]
    public void AMalformedOrIncompleteSecret_IsSkippedWithoutPartialValues()
    {
        var config = Config(("Secrets:MicrosoftOAuthSecretId", "arn:bad"), ("Secrets:EmailCodeHmacSecretId", "arn:empty"));
        var secrets = new Dictionary<string, string>
        {
            ["arn:bad"] = "{\"client_id\":\"only-an-id\"}",
            ["arn:empty"] = "not json",
        };

        var overrides = AwsSecretsConfiguration.BuildSignInOverrides(config, id => secrets[id], _ => { });

        Assert.Empty(overrides);
    }
}
