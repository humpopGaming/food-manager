using System.Net;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public sealed class AmazonIdentityProviderTests
{
    private const string ClientId = "amzn1.application-oa2-client.abc";

    private static readonly ProviderFlow Flow = new("verifier-1", "nonce-1");

    private static AmazonIdentityProvider Provider(StubHandler handler, string? id = ClientId, string? secret = "secret") =>
        new(new HttpClient(handler), id, secret);

    private static StubHandler Lwa(string profileJson = "{\"user_id\":\"amzn1.account.AAA\",\"name\":\"Amy\",\"email\":\"amy@example.com\"}") =>
        new((request, _) => request.RequestUri!.Host switch
        {
            "api.amazon.com" when request.RequestUri.AbsolutePath == "/auth/o2/token" =>
                StubHandler.Json("{\"access_token\":\"Atza|token\",\"token_type\":\"bearer\",\"expires_in\":3600}"),
            "api.amazon.com" when request.RequestUri.AbsolutePath == "/user/profile" => StubHandler.Json(profileJson),
            _ => new HttpResponseMessage(HttpStatusCode.NotFound),
        });

    [Fact]
    public void IsConfigured_RequiresClientIdAndSecret()
    {
        Assert.True(Provider(Lwa()).IsConfigured);
        Assert.False(Provider(Lwa(), id: " ").IsConfigured);
        Assert.False(Provider(Lwa(), secret: null).IsConfigured);
    }

    [Fact]
    public void AuthorizeUrl_AsksForTheProfileScope()
    {
        var url = Provider(Lwa()).BuildAuthorizeUrl("state-1", "https://api.example.com/auth/web/amazon/callback", Flow);

        var uri = new Uri(url);
        Assert.Equal("www.amazon.com", uri.Host);
        Assert.Equal("/ap/oa", uri.AbsolutePath);
        var query = System.Web.HttpUtility.ParseQueryString(uri.Query);
        Assert.Equal(ClientId, query["client_id"]);
        Assert.Equal("profile", query["scope"]);
        Assert.Equal("code", query["response_type"]);
        Assert.Equal("state-1", query["state"]);
        Assert.Equal("https://api.example.com/auth/web/amazon/callback", query["redirect_uri"]);
        Assert.Equal(Flow.CodeChallenge, query["code_challenge"]);
        Assert.Equal("S256", query["code_challenge_method"]);
    }

    [Fact]
    public async Task Exchange_SendsThePkceVerifier_ButNotForASignInThatStartedBeforePkceExisted()
    {
        var withFlow = Lwa();
        await Provider(withFlow).ExchangeCodeAsync("c", "https://x/cb", Flow);
        var legacy = Lwa();
        await Provider(legacy).ExchangeCodeAsync("c", "https://x/cb", null);

        Assert.Contains("code_verifier=verifier-1", withFlow.Requests[0].Body);
        Assert.DoesNotContain("code_verifier", legacy.Requests[0].Body);
    }

    [Fact]
    public void ProviderFlow_ChallengeIsTheS256OfTheVerifier_AndEveryFlowIsDifferent()
    {
        // RFC 7636 appendix B test vector.
        var rfc = new ProviderFlow("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk", "n");
        Assert.Equal("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", rfc.CodeChallenge);
        Assert.NotEqual(ProviderFlow.Create().CodeVerifier, ProviderFlow.Create().CodeVerifier);
    }

    [Fact]
    public async Task Exchange_TradesTheCodeForAProfile_SubjectIsUserId()
    {
        var handler = Lwa();

        var identity = await Provider(handler).ExchangeCodeAsync("the-code", "https://api.example.com/cb", Flow);

        Assert.Equal("amzn1.account.AAA", identity.Subject);
        Assert.Equal("amy@example.com", identity.Email);
        Assert.Equal("Amy", identity.Name);
        Assert.Equal(2, handler.Requests.Count);
        var (tokenRequest, tokenBody) = handler.Requests[0];
        Assert.Equal(HttpMethod.Post, tokenRequest.Method);
        Assert.Contains("code=the-code", tokenBody);
        Assert.Contains("grant_type=authorization_code", tokenBody);
        Assert.Contains("client_id=amzn1.application-oa2-client.abc", tokenBody);
        Assert.Contains("client_secret=secret", tokenBody);
        Assert.Contains("redirect_uri=https%3A%2F%2Fapi.example.com%2Fcb", tokenBody);
        var (profileRequest, _) = handler.Requests[1];
        Assert.Equal("Bearer", profileRequest.Headers.Authorization!.Scheme);
        Assert.Equal("Atza|token", profileRequest.Headers.Authorization.Parameter);
    }

    [Fact]
    public async Task Exchange_EmailAndNameAreOptional()
    {
        var identity = await Provider(Lwa("{\"user_id\":\"amzn1.account.BBB\"}")).ExchangeCodeAsync("c", "https://x/cb", Flow);

        Assert.Equal("amzn1.account.BBB", identity.Subject);
        Assert.Null(identity.Email);
        Assert.Null(identity.Name);
    }

    [Fact]
    public async Task Exchange_ProfileWithoutUserId_Throws()
    {
        await Assert.ThrowsAsync<WebIdentityException>(() => Provider(Lwa("{\"name\":\"Amy\"}")).ExchangeCodeAsync("c", "https://x/cb", Flow));
    }

    [Fact]
    public async Task Exchange_WhenTheTokenEndpointRefuses_Throws_WithoutEchoingTheResponse()
    {
        var handler = new StubHandler((_, _) => StubHandler.Json("{\"error\":\"invalid_grant\",\"detail\":\"leaky\"}", HttpStatusCode.BadRequest));

        var ex = await Assert.ThrowsAsync<WebIdentityException>(() => Provider(handler).ExchangeCodeAsync("c", "https://x/cb", Flow));

        Assert.DoesNotContain("leaky", ex.Message);
    }

    [Fact]
    public async Task Exchange_WhenTheProfileCallFails_Throws()
    {
        var handler = new StubHandler((request, _) => request.RequestUri!.AbsolutePath == "/auth/o2/token"
            ? StubHandler.Json("{\"access_token\":\"t\"}")
            : new HttpResponseMessage(HttpStatusCode.Unauthorized));

        await Assert.ThrowsAsync<WebIdentityException>(() => Provider(handler).ExchangeCodeAsync("c", "https://x/cb", Flow));
    }

    [Fact]
    public async Task Exchange_WhenNotConfigured_Throws()
    {
        await Assert.ThrowsAsync<WebIdentityException>(() => Provider(Lwa(), id: null).ExchangeCodeAsync("c", "https://x/cb", Flow));
    }
}
