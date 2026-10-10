using System.Security.Cryptography;
using System.Text;
using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>Delivers a sign-in code to an address. The real sender is SES; Development uses an
/// in-memory sink the device suite reads (<see cref="DevCodeSink"/>).</summary>
public interface IEmailCodeSender
{
    Task SendAsync(string toAddress, string code, CancellationToken cancellationToken = default);
}

public sealed class EmailCodeOptions
{
    /// <summary>Server secret keying the stored HMAC of each code. Null/empty means email sign-in is
    /// not configured: the service reports <see cref="StartOutcome.Unavailable"/> instead of failing
    /// the API's startup, so the rest of the API (Alexa) keeps working until the secret exists.</summary>
    public string? HmacKey { get; set; }

    public TimeSpan CodeLifetime { get; set; } = TimeSpan.FromMinutes(10);
    public int MaxAttempts { get; set; } = 5;
    public int PerAddressPerHour { get; set; } = 5;
    public int PerIpPerHour { get; set; } = 20;
    public TimeSpan ResendCooldown { get; set; } = TimeSpan.FromSeconds(60);
}

public enum StartOutcome { Sent, AlreadySent, RateLimited, InvalidAddress, Unavailable }

public readonly record struct StartResult(StartOutcome Outcome, int RetryAfterSeconds = 0);

public enum VerifyOutcome { Success, Mismatch, Expired, Unavailable }

public readonly record struct VerifyResult(VerifyOutcome Outcome, int AttemptsLeft = 0);

/// <summary>Email one-time-code sign-in logic (spec 030, research.md R7): a 6-digit CSPRNG code,
/// stored only as an HMAC keyed by a server secret, 10 minute expiry, single use, 5 attempts, and
/// rate limits per address (5/hour), per client IP (20/hour) and a 60 second resend cooldown. The
/// same client request id inside the expiry window sends nothing more, which makes a retry over a
/// slow network safe. Neither the address, the code nor the IP is ever written to a log (FR-022).</summary>
public sealed class EmailCodeService
{
    private static readonly TimeSpan Hour = TimeSpan.FromHours(1);

    private readonly IEmailCodeRepository _repository;
    private readonly IEmailCodeSender _sender;
    private readonly EmailCodeOptions _options;
    private readonly TimeProvider _clock;
    private readonly ILogger<EmailCodeService> _logger;

    public EmailCodeService(
        IEmailCodeRepository repository,
        IEmailCodeSender sender,
        EmailCodeOptions options,
        TimeProvider clock,
        ILogger<EmailCodeService> logger)
    {
        _repository = repository;
        _sender = sender;
        _options = options;
        _clock = clock;
        _logger = logger;
    }

    public bool IsConfigured => !string.IsNullOrEmpty(_options.HmacKey);

    public async Task<StartResult> StartAsync(string email, string? requestId, string? clientIp, CancellationToken cancellationToken = default)
    {
        if (!IsConfigured) return new StartResult(StartOutcome.Unavailable);
        if (!IsPlausibleAddress(email)) return new StartResult(StartOutcome.InvalidAddress);

        var normalised = SignInMethod.NormaliseEmail(email);
        var emailHash = SignInMethod.SubjectForEmail(normalised);
        var now = _clock.GetUtcNow();

        var existing = await _repository.GetAsync(emailHash);
        if (existing is not null && !existing.Used && existing.ExpiresAt > now
            && !string.IsNullOrEmpty(requestId) && existing.RequestId == requestId)
        {
            _logger.LogInformation("Email code start: repeated request id, nothing sent.");
            return new StartResult(StartOutcome.AlreadySent);
        }

        if (existing is not null)
        {
            var sinceSend = now - existing.SentAt;
            if (sinceSend < _options.ResendCooldown)
            {
                _logger.LogInformation("Email code start: resend cooldown.");
                return new StartResult(StartOutcome.RateLimited, CeilSeconds(_options.ResendCooldown - sinceSend));
            }
        }

        var perAddress = await _repository.IncrementRateAsync($"EMAIL#{emailHash}", now, Hour);
        var perIp = await _repository.IncrementRateAsync($"IP#{SignInMethod.SubjectForEmail(clientIp ?? "unknown")}", now, Hour);
        if (perAddress > _options.PerAddressPerHour || perIp > _options.PerIpPerHour)
        {
            _logger.LogInformation("Email code start: rate limited.");
            return new StartResult(StartOutcome.RateLimited, SecondsToNextHour(now));
        }

        var code = RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6");
        await _repository.SaveAsync(new EmailCodeState
        {
            EmailHash = emailHash,
            CodeHmac = Hmac(normalised, code),
            RequestId = requestId ?? string.Empty,
            SentAt = now,
            ExpiresAt = now + _options.CodeLifetime,
        });

        try
        {
            await _sender.SendAsync(normalised, code, cancellationToken);
        }
        catch (Exception ex)
        {
            // Type only: a provider's exception message can echo the address.
            _logger.LogWarning("Email code start: sender failed ({ErrorType}).", ex.GetType().Name);
            await _repository.DeleteAsync(emailHash);
            throw;
        }

        _logger.LogInformation("Email code start: code sent.");
        return new StartResult(StartOutcome.Sent);
    }

    /// <summary>Checks the code and, when right, consumes it (single use).</summary>
    public async Task<VerifyResult> VerifyAsync(string email, string? code)
    {
        if (!IsConfigured) return new VerifyResult(VerifyOutcome.Unavailable);

        var normalised = SignInMethod.NormaliseEmail(email ?? string.Empty);
        var emailHash = SignInMethod.SubjectForEmail(normalised);
        var state = await _repository.GetAsync(emailHash);
        var now = _clock.GetUtcNow();

        if (state is null || state.Used || state.ExpiresAt <= now || state.Attempts >= _options.MaxAttempts)
            return new VerifyResult(VerifyOutcome.Expired);

        var supplied = (code ?? string.Empty).Trim();
        var matches = supplied.Length == 6 && supplied.All(char.IsAsciiDigit)
            && CryptographicOperations.FixedTimeEquals(
                Encoding.UTF8.GetBytes(Hmac(normalised, supplied)), Encoding.UTF8.GetBytes(state.CodeHmac));

        if (!matches)
        {
            var attempts = await _repository.IncrementAttemptsAsync(emailHash);
            _logger.LogInformation("Email code verify: mismatch.");
            return new VerifyResult(VerifyOutcome.Mismatch, Math.Max(0, _options.MaxAttempts - attempts));
        }

        if (!await _repository.MarkUsedAsync(emailHash))
            return new VerifyResult(VerifyOutcome.Expired); // lost a race to another verify of the same code

        _logger.LogInformation("Email code verify: success.");
        return new VerifyResult(VerifyOutcome.Success);
    }

    /// <summary>Drops any live code for the address (account deletion, FR-020).</summary>
    public Task DeleteForAddressAsync(string email) =>
        _repository.DeleteAsync(SignInMethod.SubjectForEmail(email));

    private string Hmac(string normalisedEmail, string code)
    {
        using var hmac = new HMACSHA256(Encoding.UTF8.GetBytes(_options.HmacKey!));
        return Convert.ToHexString(hmac.ComputeHash(Encoding.UTF8.GetBytes($"{normalisedEmail}|{code}")));
    }

    private static bool IsPlausibleAddress(string? email)
    {
        if (string.IsNullOrWhiteSpace(email) || email.Length > 254) return false;
        var trimmed = email.Trim();
        var at = trimmed.IndexOf('@');
        if (at <= 0 || at != trimmed.LastIndexOf('@') || at == trimmed.Length - 1) return false;
        var domain = trimmed[(at + 1)..];
        return domain.Contains('.') && !domain.StartsWith('.') && !domain.EndsWith('.')
            && !trimmed.Any(char.IsWhiteSpace) && !trimmed.Any(char.IsControl);
    }

    private static int CeilSeconds(TimeSpan span) => Math.Max(1, (int)Math.Ceiling(span.TotalSeconds));

    private static int SecondsToNextHour(DateTimeOffset now)
    {
        var next = new DateTimeOffset((now.UtcTicks / Hour.Ticks + 1) * Hour.Ticks, TimeSpan.Zero);
        return CeilSeconds(next - now);
    }
}
