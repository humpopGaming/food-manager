using System.Net;
using System.Net.Sockets;

namespace FoodManager.Api.Services;

/// <summary>The caller's address for rate limiting (spec 030 review).
///
/// <see cref="ConnectionInfo.RemoteIpAddress"/> comes first: on Lambda the host fills it from API
/// Gateway's <c>sourceIp</c>, which the caller cannot set. <c>X-Forwarded-For</c> is client-controlled
/// wherever no proxy of ours appends to it, so it is consulted only when the remote address is
/// missing or loopback <em>and</em> <c>Network:TrustForwardedFor</c> is switched on for a deployment
/// known to sit behind such a proxy; then only the last hop (the one the proxy itself appended) counts.
/// When nothing resolves the result is null and callers skip the per-IP limit instead of putting
/// every unresolved caller into one shared bucket.</summary>
public static class RequestClientIp
{
    public static string? From(HttpContext? http)
    {
        if (http is null) return null;

        var remote = http.Connection.RemoteIpAddress;
        if (remote is not null && !IPAddress.IsLoopback(remote)) return remote.ToString();

        if (TrustsForwardedFor(http))
        {
            var forwarded = http.Request.Headers["X-Forwarded-For"].ToString();
            var last = forwarded.Split(',', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries).LastOrDefault();
            if (last is not null && IPAddress.TryParse(last, out var hop)) return hop.ToString();
        }

        return remote?.ToString();
    }

    private static bool TrustsForwardedFor(HttpContext http) =>
        bool.TryParse(http.RequestServices?.GetService<IConfiguration>()?["Network:TrustForwardedFor"], out var trusted) && trusted;

    /// <summary>The key a per-IP limit counts under: an IPv4 address as itself, an IPv6 address by its
    /// /64 (one subscriber's whole allocation), so rotating addresses inside one /64 does not dodge
    /// the limit. Null for nothing usable.</summary>
    public static string? Bucket(string? ip)
    {
        if (string.IsNullOrWhiteSpace(ip) || !IPAddress.TryParse(ip, out var address)) return null;
        if (address.IsIPv4MappedToIPv6) address = address.MapToIPv4();
        if (address.AddressFamily != AddressFamily.InterNetworkV6) return address.ToString();

        var bytes = address.GetAddressBytes();
        Array.Clear(bytes, 8, 8);
        return $"{new IPAddress(bytes)}/64";
    }
}
