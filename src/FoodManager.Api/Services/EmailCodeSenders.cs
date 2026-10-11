using System.Collections.Concurrent;
using Amazon.SimpleEmailV2;
using Amazon.SimpleEmailV2.Model;

namespace FoodManager.Api.Services;

/// <summary>Development-only sender: keeps the latest code per address in memory so the device
/// suite (and a developer) can sign in with no real inbox via <c>GET /dev/email-codes/latest</c>.
/// Registered only when the environment is Development and the sender is not forced to SES.</summary>
public sealed class DevCodeSink : IEmailCodeSender
{
    private readonly ConcurrentDictionary<string, string> _latest = new();

    public Task SendAsync(string toAddress, string code, CancellationToken cancellationToken = default)
    {
        _latest[toAddress.Trim().ToLowerInvariant()] = code;
        return Task.CompletedTask;
    }

    public void Clear() => _latest.Clear();

    public string? Latest(string address) =>
        _latest.TryGetValue(address.Trim().ToLowerInvariant(), out var code) ? code : null;
}

/// <summary>Sends the sign-in code through Amazon SES v2. The from-address and the optional
/// configuration set come from config (<c>EmailCode:FromAddress</c>, <c>EmailCode:SesConfigurationSet</c>);
/// without a from-address nothing is sent.</summary>
public sealed class SesEmailCodeSender : IEmailCodeSender
{
    private readonly IAmazonSimpleEmailServiceV2 _ses;
    private readonly string? _fromAddress;
    private readonly string? _configurationSet;

    public SesEmailCodeSender(IAmazonSimpleEmailServiceV2 ses, string? fromAddress, string? configurationSet)
    {
        _ses = ses;
        _fromAddress = fromAddress;
        _configurationSet = string.IsNullOrWhiteSpace(configurationSet) ? null : configurationSet;
    }

    public async Task SendAsync(string toAddress, string code, CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(_fromAddress))
            throw new InvalidOperationException("EmailCode:FromAddress is not configured.");

        var text = $"Your Food Manager code is {code}. It expires in 10 minutes.";
        var html =
            "<p style=\"font-family:Arial,sans-serif;font-size:16px;color:#1b1c1a\">Your Food Manager code is</p>" +
            $"<p style=\"font-family:Arial,sans-serif;font-size:32px;font-weight:bold;letter-spacing:4px;color:#2f6b4f\">{code}</p>" +
            "<p style=\"font-family:Arial,sans-serif;font-size:14px;color:#5b5f58\">It expires in 10 minutes. If you did not ask for it, you can ignore this email.</p>";

        await _ses.SendEmailAsync(new SendEmailRequest
        {
            FromEmailAddress = _fromAddress,
            ConfigurationSetName = _configurationSet,
            Destination = new Destination { ToAddresses = [toAddress] },
            Content = new EmailContent
            {
                Simple = new Message
                {
                    // No code in the subject: subjects show on lock screens and in notification previews.
                    Subject = new Content { Data = "Your Food Manager sign-in code", Charset = "UTF-8" },
                    Body = new Body
                    {
                        Text = new Content { Data = text, Charset = "UTF-8" },
                        Html = new Content { Data = html, Charset = "UTF-8" },
                    },
                },
            },
        }, cancellationToken);
    }
}
