using System.Security.Cryptography;
using System.Text;

namespace FoodManager.Api.Services;

/// <summary>Ties an Alexa linking session (the <c>pending</c> id in URLs and form fields) to the
/// browser that started it (spec 030 review finding). Without it an attacker could start linking
/// from their own Alexa account and send a victim the <c>/oauth/email?pending=...</c> or provider
/// start link, and the victim's Food Manager account would be issued the attacker's authorization
/// code. <c>/oauth/authorize</c> sets an HttpOnly, SameSite=Lax cookie carrying
/// <c>HMAC(server key, pending)</c>; every step that could finish the linking checks it first.
/// Stateless on purpose: on Lambda the steps land on different instances, so the key is the
/// server's own OAuth client secret, which every instance has. SameSite=Lax still sends the cookie
/// on the top-level GET redirects back from Google, Microsoft and Amazon.
///
/// The email form also carries an anti-forgery token (<c>HMAC(key, "form|" + pending)</c>), which
/// only a page the server rendered for that session contains.</summary>
public sealed class LinkingSessionBinding
{
    private static readonly TimeSpan CookieLifetime = TimeSpan.FromMinutes(15);

    private readonly byte[] _key;

    public LinkingSessionBinding(string? key)
    {
        // A blank key (local dev with no OAuth secret) gets a per-process random one: the binding
        // still works on a single instance and can never be guessed.
        _key = string.IsNullOrEmpty(key) ? RandomNumberGenerator.GetBytes(32) : Encoding.UTF8.GetBytes(key);
    }

    /// <summary>The cookie's name: one per linking session, so two sessions in one browser do not clash.</summary>
    public static string CookieName(string pending) =>
        $"fm_link_{Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(pending)))[..16].ToLowerInvariant()}";

    private string Mac(string purpose, string pending)
    {
        using var hmac = new HMACSHA256(_key);
        return Convert.ToBase64String(hmac.ComputeHash(Encoding.UTF8.GetBytes($"{purpose}|{pending}")))
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
    }

    public string CookieValue(string pending) => Mac("cookie", pending);

    /// <summary>The anti-forgery token for the email forms of this session.</summary>
    public string FormToken(string pending) => Mac("form", pending);

    /// <summary>Starts the binding: sets the cookie on the response that shows the chooser.</summary>
    public void Issue(HttpContext http, string pending)
    {
        http.Response.Cookies.Append(CookieName(pending), CookieValue(pending), new CookieOptions
        {
            HttpOnly = true,
            Secure = http.Request.IsHttps,
            SameSite = SameSiteMode.Lax,
            Path = "/",
            MaxAge = CookieLifetime,
            IsEssential = true,
        });
    }

    /// <summary>True when this request comes from the browser the session was started in.</summary>
    public bool IsBound(HttpRequest request, string? pending)
    {
        if (string.IsNullOrEmpty(pending)) return false;
        return request.Cookies.TryGetValue(CookieName(pending), out var supplied) && Equal(supplied, CookieValue(pending));
    }

    public bool FormTokenValid(string? pending, string? token) =>
        !string.IsNullOrEmpty(pending) && Equal(token, FormToken(pending));

    private static bool Equal(string? supplied, string expected) =>
        supplied is not null
        && CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(supplied), Encoding.UTF8.GetBytes(expected));
}
