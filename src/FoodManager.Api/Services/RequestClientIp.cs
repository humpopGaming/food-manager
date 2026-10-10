namespace FoodManager.Api.Services;

/// <summary>The caller's address for rate limiting. Behind API Gateway the last
/// <c>X-Forwarded-For</c> entry is the one the gateway itself appended; earlier entries are
/// client-supplied and could be forged to dodge the limit.</summary>
public static class RequestClientIp
{
    public static string? From(HttpContext? http)
    {
        if (http is null) return null;
        var forwarded = http.Request.Headers["X-Forwarded-For"].ToString();
        if (!string.IsNullOrWhiteSpace(forwarded))
        {
            var last = forwarded.Split(',', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries).LastOrDefault();
            if (!string.IsNullOrEmpty(last)) return last;
        }
        return http.Connection.RemoteIpAddress?.ToString();
    }
}
