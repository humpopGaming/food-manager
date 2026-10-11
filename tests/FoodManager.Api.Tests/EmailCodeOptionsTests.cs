using FoodManager.Api.Services;
using Microsoft.Extensions.Configuration;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>The email-code limits come from <c>EmailCode:*</c> configuration. Deployed defaults are the
/// spec's values; Development gets limits high enough that repeated device-suite runs from the one
/// emulator IP never hit them (spec 030 review: the suite got HTTP 429).</summary>
public class EmailCodeOptionsTests
{
    private static IConfiguration Config(params (string Key, string Value)[] values) =>
        new ConfigurationBuilder().AddInMemoryCollection(values.ToDictionary(v => v.Key, v => (string?)v.Value)).Build();

    [Fact]
    public void WithNoConfiguration_TheDeployedDefaultsAreTheSpecsValues()
    {
        var options = EmailCodeOptions.FromConfiguration(Config(), isDevelopment: false);

        Assert.Null(options.HmacKey); // not configured: email sign-in reports unavailable
        Assert.Equal(TimeSpan.FromMinutes(10), options.CodeLifetime);
        Assert.Equal(5, options.MaxAttempts);
        Assert.Equal(5, options.PerAddressPerHour);
        Assert.Equal(20, options.PerIpPerHour);
        Assert.Equal(30, options.VerifyPerIpPerHour);
        Assert.Equal(TimeSpan.FromSeconds(60), options.ResendCooldown);
        Assert.Equal(15, options.MaxFailedVerifiesPerSourcePerDay);
        Assert.Equal(50, options.MaxFailedVerifiesPerAddressPerDay);
    }

    [Fact]
    public void TheDailyWrongGuessCap_CanBeSetFromConfiguration_AndIsHighInDevelopment()
    {
        var set = EmailCodeOptions.FromConfiguration(Config(
            ("EmailCode:MaxFailedVerifiesPerAddressPerDay", "4"),
            ("EmailCode:MaxFailedVerifiesPerSourcePerDay", "2")), isDevelopment: false);
        var dev = EmailCodeOptions.FromConfiguration(Config(), isDevelopment: true);

        Assert.Equal(4, set.MaxFailedVerifiesPerAddressPerDay);
        Assert.Equal(2, set.MaxFailedVerifiesPerSourcePerDay);
        Assert.True(dev.MaxFailedVerifiesPerAddressPerDay >= 1000);
        Assert.True(dev.MaxFailedVerifiesPerSourcePerDay >= 1000);
    }

    [Fact]
    public void EachLimitCanBeSetFromConfiguration()
    {
        var options = EmailCodeOptions.FromConfiguration(Config(
            ("EmailCode:HmacKey", "k"),
            ("EmailCode:PerAddressPerHour", "7"),
            ("EmailCode:PerIpPerHour", "8"),
            ("EmailCode:VerifyPerIpPerHour", "9"),
            ("EmailCode:ResendCooldownSeconds", "3")), isDevelopment: false);

        Assert.Equal("k", options.HmacKey);
        Assert.Equal(7, options.PerAddressPerHour);
        Assert.Equal(8, options.PerIpPerHour);
        Assert.Equal(9, options.VerifyPerIpPerHour);
        Assert.Equal(TimeSpan.FromSeconds(3), options.ResendCooldown);
    }

    [Theory]
    [InlineData("0")]
    [InlineData("-4")]
    [InlineData("many")]
    public void ANonsenseLimit_FallsBackToTheDefault_NeverDisablesTheLimit(string value)
    {
        var options = EmailCodeOptions.FromConfiguration(Config(("EmailCode:PerAddressPerHour", value)), isDevelopment: false);

        Assert.Equal(5, options.PerAddressPerHour);
    }

    [Fact]
    public void InDevelopment_TheLimitsAreHighEnoughForRepeatedSuiteRuns_AndStillOverridable()
    {
        var dev = EmailCodeOptions.FromConfiguration(Config(), isDevelopment: true);
        var overridden = EmailCodeOptions.FromConfiguration(Config(("EmailCode:PerIpPerHour", "2")), isDevelopment: true);

        Assert.True(dev.PerAddressPerHour >= 1000);
        Assert.True(dev.PerIpPerHour >= 1000);
        Assert.True(dev.VerifyPerIpPerHour >= 1000);
        Assert.False(string.IsNullOrEmpty(dev.HmacKey)); // a stable dev key, so the binding works
        Assert.Equal(2, overridden.PerIpPerHour);
    }
}
