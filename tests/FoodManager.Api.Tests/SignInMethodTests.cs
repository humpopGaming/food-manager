using FoodManager.Shared.Models;
using Xunit;

namespace FoodManager.Api.Tests;

public class SignInMethodTests
{
    [Fact]
    public void ProviderConstants_AreLowerCaseAndDistinct()
    {
        var all = new[] { SignInProviders.Google, SignInProviders.Microsoft, SignInProviders.Amazon, SignInProviders.Email };

        Assert.Equal(new[] { "google", "microsoft", "amazon", "email" }, all);
        Assert.All(all, p => Assert.Equal(p.ToLowerInvariant(), p));
        Assert.True(SignInProviders.IsKnown("amazon"));
        Assert.False(SignInProviders.IsKnown("facebook"));
    }

    [Theory]
    [InlineData("  Alice@Example.COM ", "alice@example.com")]
    [InlineData("bob@example.com", "bob@example.com")]
    public void NormaliseEmail_TrimsAndLowerCases(string input, string expected)
    {
        Assert.Equal(expected, SignInMethod.NormaliseEmail(input));
    }

    [Fact]
    public void SubjectForEmail_IsSha256HexOfNormalisedAddress_AndHidesTheAddress()
    {
        var a = SignInMethod.SubjectForEmail("Alice@Example.com ");
        var b = SignInMethod.SubjectForEmail("alice@example.com");

        Assert.Equal(a, b);
        Assert.Equal(64, a.Length);
        Assert.DoesNotContain("alice", a, StringComparison.OrdinalIgnoreCase);
        Assert.NotEqual(a, SignInMethod.SubjectForEmail("alice2@example.com"));
    }
}
