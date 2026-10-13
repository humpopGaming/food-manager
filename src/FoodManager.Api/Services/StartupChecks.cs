using System.Text.Json;

namespace FoodManager.Api.Services;

/// <summary>Start-up configuration checks that must be loud rather than silent.</summary>
public static class StartupChecks
{
    /// <summary><c>EmailCode:HmacKey</c> keys email sign-in <em>and</em> the Alexa linking-session
    /// binding, so outside Development a missing key means <c>/oauth/authorize</c> answers 503 and no
    /// one can link Alexa (Google included). The API still starts (every other route works), but this
    /// logs a critical line in the <c>logged-event origin=server</c> shape that the server-error
    /// metric filter and alarm in <c>infra/monitoring.tf</c> match, so a deploy that missed the
    /// secret pages instead of failing quietly. Returns true when it logged.</summary>
    public static bool LogMissingLinkingKey(ILogger logger, EmailCodeOptions options, bool isDevelopment)
    {
        if (isDevelopment || !string.IsNullOrEmpty(options.HmacKey)) return false;
        var line = JsonSerializer.Serialize(new
        {
            @event = "logged-event",
            type = "startup-config",
            source = "server",
            payload = new
            {
                message = "EmailCode:HmacKey is not configured: email sign-in is off and /oauth/authorize answers 503, so Alexa linking is down. Push secret-foodmgr-email-code-hmac-<env> and redeploy.",
                key = "EmailCode:HmacKey",
            },
        });
        logger.LogCritical("logged-event origin=server {LoggedEvent}", line);
        return true;
    }
}
