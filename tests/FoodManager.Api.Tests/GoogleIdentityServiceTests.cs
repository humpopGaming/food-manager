using FoodManager.Api.Services;
using Google.Apis.Auth;
using Google.Apis.Auth.OAuth2.Responses;
using Xunit;

namespace FoodManager.Api.Tests;

public class GoogleIdentityServiceTests
{
    [Fact]
    public async Task ValidateIdTokenAsync_ValidToken_ReturnsSubjectEmailName()
    {
        var sut = new GoogleIdentityService(
            "client-id",
            "client-secret",
            validateIdToken: _ => Task.FromResult(new GoogleJsonWebSignature.Payload
            {
                Subject = "sub-1",
                Email = "a@example.com",
                Name = "Alice"
            }));

        var (subject, email, name) = await sut.ValidateIdTokenAsync("some-id-token");

        Assert.Equal("sub-1", subject);
        Assert.Equal("a@example.com", email);
        Assert.Equal("Alice", name);
    }

    [Fact]
    public async Task ValidateIdTokenAsync_InvalidToken_Throws()
    {
        var sut = new GoogleIdentityService(
            "client-id",
            "client-secret",
            validateIdToken: _ => throw new InvalidJwtException("bad token"));

        await Assert.ThrowsAsync<InvalidJwtException>(() => sut.ValidateIdTokenAsync("bad-token"));
    }

    [Fact]
    public async Task ExchangeAuthorizationCodeAsync_DelegatesToInjectedFlowAndSurfacesResult()
    {
        string? capturedCode = null;
        string? capturedRedirectUri = null;

        var sut = new GoogleIdentityService(
            "client-id",
            "client-secret",
            exchangeCode: (code, redirectUri) =>
            {
                capturedCode = code;
                capturedRedirectUri = redirectUri;
                return Task.FromResult(new TokenResponse
                {
                    IdToken = "returned-id-token",
                    AccessToken = "returned-access-token",
                    RefreshToken = "returned-refresh-token"
                });
            });

        var result = await sut.ExchangeAuthorizationCodeAsync("auth-code", "https://example.com/callback");

        Assert.Equal("auth-code", capturedCode);
        Assert.Equal("https://example.com/callback", capturedRedirectUri);
        Assert.Equal("returned-id-token", result.IdToken);
        Assert.Equal("returned-access-token", result.AccessToken);
        Assert.Equal("returned-refresh-token", result.RefreshToken);
    }
}
