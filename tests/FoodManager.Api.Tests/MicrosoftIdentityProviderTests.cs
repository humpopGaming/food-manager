using System.Net;
using System.Security.Cryptography;
using FoodManager.Api.Services;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;
using Xunit;

namespace FoodManager.Api.Tests;

internal sealed class StubHandler : HttpMessageHandler
{
    private readonly Func<HttpRequestMessage, string?, HttpResponseMessage> _respond;
    public List<(HttpRequestMessage Request, string? Body)> Requests { get; } = [];

    public StubHandler(Func<HttpRequestMessage, string?, HttpResponseMessage> respond) => _respond = respond;

    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        var body = request.Content is null ? null : await request.Content.ReadAsStringAsync(cancellationToken);
        Requests.Add((request, body));
        return _respond(request, body);
    }

    public static HttpResponseMessage Json(string json, HttpStatusCode status = HttpStatusCode.OK) =>
        new(status) { Content = new StringContent(json, System.Text.Encoding.UTF8, "application/json") };
}

public sealed class MicrosoftIdentityProviderTests
{
    private const string ClientId = "ms-client-id";
    private const string Issuer = "https://login.microsoftonline.com/9188040d-6c67-4c5b-b112-36a304b66dad/v2.0";
    private readonly RsaSecurityKey _key = new(RSA.Create(2048)) { KeyId = "kid-1" };

    private string IdToken(string? issuer = null, string audience = ClientId, string sub = "ms-sub-1",
        string? email = "m@example.com", string? name = "Em", DateTime? expires = null, SecurityKey? signWith = null, string? nonce = "nonce-1")
    {
        var claims = new Dictionary<string, object> { ["sub"] = sub };
        if (email is not null) claims["email"] = email;
        if (name is not null) claims["name"] = name;
        if (nonce is not null) claims["nonce"] = nonce;
        return new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
        {
            Issuer = issuer ?? Issuer,
            Audience = audience,
            Claims = claims,
            NotBefore = DateTime.UtcNow.AddMinutes(-5),
            Expires = expires ?? DateTime.UtcNow.AddMinutes(30),
            SigningCredentials = new SigningCredentials(signWith ?? _key, SecurityAlgorithms.RsaSha256),
        });
    }

    private static readonly ProviderFlow Flow = new("verifier-1", "nonce-1");

    private MicrosoftIdentityProvider Provider(StubHandler handler, string? clientId = ClientId, string? secret = "secret") =>
        new(new HttpClient(handler), clientId, secret, _ => Task.FromResult<IEnumerable<SecurityKey>>([_key]));

    private static StubHandler TokenEndpoint(string idToken) =>
        new((_, _) => StubHandler.Json($"{{\"id_token\":\"{idToken}\",\"access_token\":\"at\",\"token_type\":\"Bearer\"}}"));

    [Fact]
    public void IsConfigured_RequiresClientIdAndSecret()
    {
        Assert.True(Provider(TokenEndpoint("x")).IsConfigured);
        Assert.False(Provider(TokenEndpoint("x"), clientId: null).IsConfigured);
        Assert.False(Provider(TokenEndpoint("x"), secret: "").IsConfigured);
    }

    [Fact]
    public void AuthorizeUrl_UsesTheConsumersTenantWithOpenIdEmailProfile()
    {
        var url = Provider(TokenEndpoint("x")).BuildAuthorizeUrl("state-1", "https://api.example.com/auth/web/microsoft/callback", Flow);

        var uri = new Uri(url);
        Assert.Equal("login.microsoftonline.com", uri.Host);
        Assert.StartsWith("/consumers/oauth2/v2.0/authorize", uri.AbsolutePath);
        var query = System.Web.HttpUtility.ParseQueryString(uri.Query);
        Assert.Equal(ClientId, query["client_id"]);
        Assert.Equal("code", query["response_type"]);
        Assert.Equal("openid email profile", query["scope"]);
        Assert.Equal("state-1", query["state"]);
        Assert.Equal("https://api.example.com/auth/web/microsoft/callback", query["redirect_uri"]);
        Assert.Equal("nonce-1", query["nonce"]);
        Assert.Equal(Flow.CodeChallenge, query["code_challenge"]);
        Assert.Equal("S256", query["code_challenge_method"]);
    }

    [Fact]
    public async Task Exchange_SendsThePkceVerifier()
    {
        var handler = TokenEndpoint(IdToken());

        await Provider(handler).ExchangeCodeAsync("c", "https://x/cb", Flow);

        Assert.Contains("code_verifier=verifier-1", Assert.Single(handler.Requests).Body);
    }

    [Fact]
    public async Task Exchange_RejectsAnIdTokenWhoseNonceIsNotOurs_OrMissing()
    {
        foreach (var token in new[] { IdToken(nonce: "someone-elses"), IdToken(nonce: null) })
            await Assert.ThrowsAsync<WebIdentityException>(() => Provider(TokenEndpoint(token)).ExchangeCodeAsync("c", "https://x/cb", Flow));
    }

    [Fact]
    public async Task Exchange_ForASignInThatStartedBeforePkceExisted_SendsNoVerifierAndSkipsTheNonce()
    {
        var handler = TokenEndpoint(IdToken(nonce: null));

        var identity = await Provider(handler).ExchangeCodeAsync("c", "https://x/cb", null);

        Assert.Equal("ms-sub-1", identity.Subject);
        Assert.DoesNotContain("code_verifier", Assert.Single(handler.Requests).Body);
    }

    [Fact]
    public async Task Exchange_PostsTheCodeAndClientCredentials_AndReadsSubjectEmailAndName()
    {
        var handler = TokenEndpoint(IdToken());

        var identity = await Provider(handler).ExchangeCodeAsync("the-code", "https://api.example.com/cb", Flow);

        Assert.Equal("ms-sub-1", identity.Subject);
        Assert.Equal("m@example.com", identity.Email);
        Assert.Equal("Em", identity.Name);
        var (request, body) = Assert.Single(handler.Requests);
        Assert.Equal("https://login.microsoftonline.com/consumers/oauth2/v2.0/token", request.RequestUri!.ToString());
        Assert.Equal(HttpMethod.Post, request.Method);
        Assert.Contains("code=the-code", body);
        Assert.Contains("client_id=ms-client-id", body);
        Assert.Contains("client_secret=secret", body);
        Assert.Contains("grant_type=authorization_code", body);
        Assert.Contains("redirect_uri=https%3A%2F%2Fapi.example.com%2Fcb", body);
    }

    [Fact]
    public async Task Exchange_EmailIsOptional()
    {
        var identity = await Provider(TokenEndpoint(IdToken(email: null, name: null))).ExchangeCodeAsync("c", "https://x/cb", Flow);

        Assert.Equal("ms-sub-1", identity.Subject);
        Assert.Null(identity.Email);
        Assert.Null(identity.Name);
    }

    [Fact]
    public async Task Exchange_RejectsAnIdTokenFromTheWrongIssuer()
    {
        var token = IdToken(issuer: "https://login.microsoftonline.com/some-work-tenant/v2.0");

        await Assert.ThrowsAsync<WebIdentityException>(() => Provider(TokenEndpoint(token)).ExchangeCodeAsync("c", "https://x/cb", Flow));
    }

    [Fact]
    public async Task Exchange_RejectsAnIdTokenForAnotherApp()
    {
        var token = IdToken(audience: "someone-elses-client-id");

        await Assert.ThrowsAsync<WebIdentityException>(() => Provider(TokenEndpoint(token)).ExchangeCodeAsync("c", "https://x/cb", Flow));
    }

    [Fact]
    public async Task Exchange_RejectsAnExpiredIdToken()
    {
        var token = IdToken(expires: DateTime.UtcNow.AddMinutes(-30));

        await Assert.ThrowsAsync<WebIdentityException>(() => Provider(TokenEndpoint(token)).ExchangeCodeAsync("c", "https://x/cb", Flow));
    }

    [Fact]
    public async Task Exchange_RejectsAnIdTokenSignedWithAnotherKey()
    {
        var token = IdToken(signWith: new RsaSecurityKey(RSA.Create(2048)) { KeyId = "kid-1" });

        await Assert.ThrowsAsync<WebIdentityException>(() => Provider(TokenEndpoint(token)).ExchangeCodeAsync("c", "https://x/cb", Flow));
    }

    [Fact]
    public async Task Exchange_RejectsAnIdTokenWithoutASubject()
    {
        var token = IdToken(sub: "");

        await Assert.ThrowsAsync<WebIdentityException>(() => Provider(TokenEndpoint(token)).ExchangeCodeAsync("c", "https://x/cb", Flow));
    }

    [Fact]
    public async Task Exchange_WhenTheTokenEndpointRefuses_Throws_WithoutEchoingTheResponse()
    {
        var handler = new StubHandler((_, _) => StubHandler.Json("{\"error\":\"invalid_grant\",\"secret_detail\":\"abc\"}", HttpStatusCode.BadRequest));

        var ex = await Assert.ThrowsAsync<WebIdentityException>(() => Provider(handler).ExchangeCodeAsync("c", "https://x/cb", Flow));

        Assert.DoesNotContain("secret_detail", ex.Message);
    }

    [Fact]
    public async Task Exchange_WhenNotConfigured_Throws()
    {
        await Assert.ThrowsAsync<WebIdentityException>(() => Provider(TokenEndpoint("x"), clientId: null).ExchangeCodeAsync("c", "https://x/cb", Flow));
    }
}
