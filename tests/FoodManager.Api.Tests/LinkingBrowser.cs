using FoodManager.Api.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;

namespace FoodManager.Api.Tests;

/// <summary>Plays the part of the browser that started an Alexa linking session: keeps the cookie
/// <c>/oauth/authorize</c> set and sends it back on later requests to the same controller.</summary>
internal static class LinkingBrowser
{
    /// <summary>Copies every <c>Set-Cookie</c> the controller's response has so far onto its next request.</summary>
    public static void HoldFromResponse(ControllerBase controller)
    {
        var http = controller.ControllerContext.HttpContext;
        var jar = new Dictionary<string, string>();
        foreach (var header in http.Response.Headers.SetCookie)
        {
            var pair = (header ?? string.Empty).Split(';')[0];
            var eq = pair.IndexOf('=');
            if (eq > 0) jar[pair[..eq]] = pair[(eq + 1)..];
        }
        http.Request.Headers.Cookie = string.Join("; ", jar.Select(kv => $"{kv.Key}={kv.Value}"));
    }

    /// <summary>Sends the cookie for <paramref name="pending"/> on the controller's next requests, as
    /// if the session had been started in this browser.</summary>
    public static void Hold(ControllerBase controller, LinkingSessionBinding binding, string pending)
    {
        var request = controller.ControllerContext.HttpContext.Request;
        var existing = request.Headers.Cookie.ToString();
        var pair = $"{LinkingSessionBinding.CookieName(pending)}={binding.CookieValue(pending)}";
        request.Headers.Cookie = string.IsNullOrEmpty(existing) ? pair : $"{existing}; {pair}";
    }
}
