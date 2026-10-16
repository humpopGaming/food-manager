using System.Security.Cryptography;
using System.Text;

namespace FoodManager.Api.Services;

/// <summary>Ties an Alexa linking session (the <c>pending</c> id in URLs and form fields) to the
/// browser that started it (spec 030 review finding). Without it an attacker could start linking
/// from their own Alexa account and send a victim the <c>/oauth/email?pending=...</c> or provider
/// start link, and the victim's Food Manager account would be issued the attacker's authorization
/// code. <c>/oauth/authorize</c> sets an HttpOnly, SameSite=Lax cookie carrying
/// <c>HMAC(server key, pending)</c>; every step that could finish the linking checks it first.
/// Stateless on purpose: on Lambda the steps land on different instances, so the key must be the
/// same everywhere. It is derived (HMAC with a label of its own) from the server-only
/// <c>EmailCode:HmacKey</c>, never from the Alexa OAuth client secret, which Amazon also holds.
/// With no key the binding is not configured and <b>fails closed</b>: nothing is issued and nothing
/// verifies, so the linking page refuses rather than silently running unbound. SameSite=Lax still
/// sends the cookie on the top-level GET redirects back from Google, Microsoft and Amazon.
///
/// The cookie is <c>__Host-</c> prefixed (Secure, Path=/, no Domain), so a sibling host under the
/// API Gateway domain cannot plant a cookie of its own in the victim's browser.
///
/// The email form also carries an anti-forgery token (<c>HMAC(key, "form|" + pending)</c>), which
/// only a page the server rendered for that session contains.</summary>
public sealed class LinkingSessionBinding
{
    private const string KeyLabel = "foodmanager/linking-session-binding/v1";
    private static readonly TimeSpan CookieLifetime = TimeSpan.FromMinutes(15);

    private readonly byte[]? _key;

    public LinkingSessionBinding(string? serverKey)
    {
        if (string.IsNullOrEmpty(serverKey)) return;
        using var derive = new HMACSHA256(Encoding.UTF8.GetBytes(serverKey));
        _key = derive.ComputeHash(Encoding.UTF8.GetBytes(KeyLabel));
    }

    /// <summary>False when no server key is configured; the binding then refuses everything.</summary>
    public bool IsConfigured => _key is not null;

    /// <summary>The cookie's name: one per linking session, so two sessions in one browser do not
    /// clash. The <c>__Host-</c> prefix makes the browser refuse it unless it is Secure, Path=/ and
    /// has no Domain.</summary>
    public static string CookieName(string pending) =>
        $"__Host-fm_link_{Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(pending)))[..16].ToLowerInvariant()}";

    private string Mac(string purpose, string pending)
    {
        // Unconfigured: a throwaway value that nothing ever accepts (IsBound / FormTokenValid check first).
        using var hmac = new HMACSHA256(_key ?? []);
        return Convert.ToBase64String(hmac.ComputeHash(Encoding.UTF8.GetBytes($"{purpose}|{pending}")))
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
    }

    public string CookieValue(string pending) => Mac("cookie", pending);

    /// <summary>The anti-forgery token for the email forms of this session.</summary>
    public string FormToken(string pending) => Mac("form", pending);

    /// <summary>Starts the binding: sets the cookie on the response that shows the chooser. Does
    /// nothing when the binding is not configured.</summary>
    public void Issue(HttpContext http, string pending)
    {
        if (!IsConfigured) return;
        http.Response.Cookies.Append(CookieName(pending), CookieValue(pending), new CookieOptions
        {
            HttpOnly = true,
            // Always: behind API Gateway the request can look like plain http, and a __Host- cookie
            // must be Secure. Browsers accept Secure cookies for localhost during development.
            Secure = true,
            SameSite = SameSiteMode.Lax,
            Path = "/",
            MaxAge = CookieLifetime,
            IsEssential = true,
        });
    }

    /// <summary>True when this request comes from the browser the session was started in.</summary>
    public bool IsBound(HttpRequest request, string? pending)
    {
        if (!IsConfigured || string.IsNullOrEmpty(pending)) return false;
        return request.Cookies.TryGetValue(CookieName(pending), out var supplied) && Equal(supplied, CookieValue(pending));
    }

    public bool FormTokenValid(string? pending, string? token) =>
        IsConfigured && !string.IsNullOrEmpty(pending) && Equal(token, FormToken(pending));

    private static bool Equal(string? supplied, string expected) =>
        supplied is not null
        && CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(supplied), Encoding.UTF8.GetBytes(expected));
}
