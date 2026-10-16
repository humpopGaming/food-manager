using System.Net;
using System.Text;

namespace FoodManager.Api.Services;

/// <summary>One sign-in choice on the Alexa linking page.</summary>
public sealed record LinkingOption(string Key, string Label, string Href);

/// <summary>The server-rendered pages of the Alexa account-linking flow (spec 030, gate 2: a plain
/// server-rendered page styled to DESIGN.md, no SPA, no JavaScript, no extra dependencies). Amazon's
/// Alexa app opens these in its in-app browser, so they must work with nothing but HTML and CSS:
/// system-font fallbacks, no external requests, 48 px minimum tap targets. Every dynamic value is
/// HTML-encoded.</summary>
public static class LinkingPage
{
    // DESIGN.md tokens, inlined (the page has no build step and makes no external requests).
    private const string Css = """
        :root{--primary:#2F7D5D;--primary-hover:#245F47;--on-primary:#FFFFFF;--surface:#FFFFFF;--canvas:#FAF7F2;
        --text:#33302A;--text-strong:#22201C;--text-muted:#6B655A;--border:#E7E1D5;--border-strong:#D8D0C0;--error:#A63A2F;--error-wash:#F6E3E0}
        *{box-sizing:border-box}
        body{margin:0;background:var(--canvas);color:var(--text);font-family:'Hanken Grotesk',system-ui,-apple-system,'Segoe UI',Roboto,sans-serif;
        font-size:15px;line-height:1.45;-webkit-text-size-adjust:100%}
        main{max-width:440px;margin:0 auto;padding:24px 16px 40px}
        .eyebrow{font-size:11px;font-weight:700;letter-spacing:.16em;text-transform:uppercase;color:var(--primary);margin:0 0 8px}
        h1{font-family:'Bricolage Grotesque','Hanken Grotesk',system-ui,sans-serif;font-weight:700;font-size:26px;line-height:1.15;
        letter-spacing:-.02em;color:var(--text-strong);margin:0 0 8px}
        p{margin:0 0 20px;color:var(--text-muted)}
        .card{background:var(--surface);border:1px solid var(--border);border-radius:16px;padding:20px}
        .option{display:flex;align-items:center;min-height:52px;margin:0 0 10px;padding:0 16px;background:var(--surface);color:var(--text-strong);
        border:1px solid var(--border-strong);border-radius:12px;font-weight:700;font-size:16px;text-decoration:none}
        .option:last-child{margin-bottom:0}
        .option:hover,.option:focus{border-color:var(--primary);outline:2px solid var(--primary);outline-offset:1px}
        label{display:block;font-weight:700;color:var(--text-strong);margin:0 0 8px}
        input[type=email],input[type=text]{display:block;width:100%;min-height:52px;padding:0 14px;margin:0 0 16px;font:inherit;font-size:18px;
        color:var(--text);background:var(--canvas);border:1px solid var(--border-strong);border-radius:12px}
        input.code{font-size:24px;letter-spacing:.3em;text-align:center}
        input:focus{outline:2px solid var(--primary);outline-offset:1px;border-color:var(--primary)}
        button{display:block;width:100%;min-height:52px;font:inherit;font-weight:700;font-size:16px;color:var(--on-primary);background:var(--primary);
        border:0;border-radius:12px;cursor:pointer}
        button:hover,button:focus{background:var(--primary-hover)}
        button.link{margin-top:8px;color:var(--primary);background:transparent;border:1px solid var(--border-strong)}
        button.link:hover,button.link:focus{background:var(--canvas);color:var(--primary-hover)}
        .secondary{display:block;text-align:center;min-height:48px;line-height:48px;margin-top:8px;color:var(--text-muted);font-weight:600;text-decoration:none}
        .error{background:var(--error-wash);color:var(--error);border-radius:12px;padding:12px 14px;margin:0 0 16px;font-weight:600}
        """;

    public static string Chooser(IReadOnlyList<LinkingOption> options)
    {
        var body = new StringBuilder();
        body.Append("<p class=\"eyebrow\">Food Manager</p><h1>Sign in to link Alexa</h1>");
        body.Append("<p>Choose how you sign in to Food Manager. Use the same method you use in the app.</p>");
        body.Append("<div class=\"card\">");
        foreach (var option in options)
            body.Append($"<a class=\"option\" data-option=\"{Enc(option.Key)}\" href=\"{Enc(option.Href)}\">{Enc(option.Label)}</a>");
        body.Append("</div>");
        return Page("Sign in to link Alexa", body.ToString());
    }

    public static string EmailAddress(string pending, string formToken, string? error = null)
    {
        var body = new StringBuilder();
        body.Append("<p class=\"eyebrow\">Food Manager</p><h1>Continue with email</h1>");
        body.Append("<p>We'll email you a 6-digit code. No password needed.</p><div class=\"card\">");
        AppendError(body, error);
        body.Append("<form method=\"post\" action=\"/oauth/email/send\">");
        body.Append($"<input type=\"hidden\" name=\"pending\" value=\"{Enc(pending)}\">");
        body.Append($"<input type=\"hidden\" name=\"csrf\" value=\"{Enc(formToken)}\">");
        body.Append("<label for=\"email\">Email address</label>");
        body.Append("<input id=\"email\" name=\"email\" type=\"email\" inputmode=\"email\" autocomplete=\"email\" autocapitalize=\"none\" required autofocus>");
        body.Append("<button type=\"submit\">Send code</button></form>");
        body.Append("</div>");
        return Page("Continue with email", body.ToString());
    }

    public static string EmailCode(string pending, string email, string formToken, string? error = null)
    {
        var body = new StringBuilder();
        body.Append("<p class=\"eyebrow\">Food Manager</p><h1>Check your email</h1>");
        body.Append($"<p>We sent a 6-digit code to <strong>{Enc(email)}</strong>. It expires in 10 minutes.</p><div class=\"card\">");
        AppendError(body, error);
        body.Append("<form method=\"post\" action=\"/oauth/email/verify\">");
        body.Append($"<input type=\"hidden\" name=\"pending\" value=\"{Enc(pending)}\">");
        body.Append($"<input type=\"hidden\" name=\"csrf\" value=\"{Enc(formToken)}\">");
        body.Append($"<input type=\"hidden\" name=\"email\" value=\"{Enc(email)}\">");
        body.Append("<label for=\"code\">6-digit code</label>");
        body.Append("<input id=\"code\" class=\"code\" name=\"code\" type=\"text\" inputmode=\"numeric\" pattern=\"[0-9]{6}\" maxlength=\"6\" autocomplete=\"one-time-code\" required autofocus>");
        body.Append("<button type=\"submit\">Sign in</button></form>");
        // Resend: the same email form post, flagged so the server sends the live code again (it never
        // replaces it) and answers the 60 second cooldown on this page instead of the address page.
        body.Append("<form method=\"post\" action=\"/oauth/email/send\">");
        body.Append($"<input type=\"hidden\" name=\"pending\" value=\"{Enc(pending)}\">");
        body.Append($"<input type=\"hidden\" name=\"csrf\" value=\"{Enc(formToken)}\">");
        body.Append($"<input type=\"hidden\" name=\"email\" value=\"{Enc(email)}\">");
        body.Append("<input type=\"hidden\" name=\"resend\" value=\"1\">");
        body.Append("<button class=\"link\" type=\"submit\">Resend code</button></form>");
        body.Append($"<a class=\"secondary\" href=\"/oauth/email?pending={Enc(pending)}\">Use a different address</a>");
        body.Append("</div>");
        return Page("Check your email", body.ToString());
    }

    /// <summary>A refusal (wrong browser, unknown or expired session): a plain explanation and the
    /// way to start again. There is no link back to the chooser because starting needs the Alexa
    /// app's own parameters, so the page tells the person to return to the Alexa app.</summary>
    public static string Refusal(string message)
    {
        var body = new StringBuilder();
        body.Append("<p class=\"eyebrow\">Food Manager</p><h1>We couldn't finish linking</h1><div class=\"card\">");
        body.Append($"<div class=\"error\" role=\"alert\">{Enc(message)}</div>");
        body.Append("<p>Go back to the Alexa app and choose to link Food Manager again. Nothing has been linked yet.</p>");
        body.Append("</div>");
        return Page("We couldn't finish linking", body.ToString());
    }

    private static void AppendError(StringBuilder body, string? error)
    {
        if (!string.IsNullOrEmpty(error)) body.Append($"<div class=\"error\" role=\"alert\">{Enc(error)}</div>");
    }

    private static string Page(string title, string body) =>
        "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\">" +
        "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">" +
        "<meta name=\"referrer\" content=\"no-referrer\">" +
        $"<title>{Enc(title)} · Food Manager</title><style>{Css}</style></head><body><main>{body}</main></body></html>";

    private static string Enc(string value) => WebUtility.HtmlEncode(value);
}
