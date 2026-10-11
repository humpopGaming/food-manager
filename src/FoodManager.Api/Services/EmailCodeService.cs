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

    /// <summary>Verify attempts one client IP may make per hour, across all addresses. Generous for a
    /// person (a handful of tries), tight for someone guessing codes for many addresses.</summary>
    public int VerifyPerIpPerHour { get; set; } = 30;
    public TimeSpan ResendCooldown { get; set; } = TimeSpan.FromSeconds(60);

    /// <summary>Wrong guesses one <em>source</em> (this address from one client IP, or IPv6 /64) can
    /// take per UTC day, across all the address's codes. Five attempts per code and five codes an hour
    /// would otherwise allow ~25 guesses an hour for anyone; this caps a source at 15 a day (about
    /// 0.5% a year to guess a six-digit code), while a person who mistypes a few times is nowhere
    /// near it. Counted per source so that spending it only ever locks the spender out: someone
    /// cannot lock the address's owner out of email sign-in just by guessing wrong at it. At the cap
    /// even the right code is refused from that source until the day rolls over.</summary>
    public int MaxFailedVerifiesPerSourcePerDay { get; set; } = 15;

    /// <summary>Backstop on wrong guesses one address can take per UTC day across <em>every</em> source,
    /// for an attacker rotating many IP addresses (each under its own source cap). Higher than the
    /// source cap so the overall brute-force bound stays tiny (50 a day, about 1.8% a year), yet it can
    /// still be spent by a many-IP attacker to lock the owner out for the day: an accepted trade-off
    /// (spec 030 research.md R7, RELEASE-CHECKLIST.md). A caller whose IP is unknown skips the source
    /// cap and is held by this one only.</summary>
    public int MaxFailedVerifiesPerAddressPerDay { get; set; } = 50;

    /// <summary>Development-only key so the local API signs in with no secret provisioned.</summary>
    public const string DevelopmentHmacKey = "development-only-email-code-hmac-key";

    /// <summary>Builds the options from <c>EmailCode:*</c> configuration. Deployed defaults are the
    /// spec's values. Development defaults the limits high so repeated device-suite runs from the one
    /// emulator IP never hit them (the dev API also has a reset endpoint). A zero, negative or
    /// unparseable limit is ignored, never allowed to switch a limit off.</summary>
    public static EmailCodeOptions FromConfiguration(IConfiguration configuration, bool isDevelopment)
    {
        var options = new EmailCodeOptions
        {
            HmacKey = configuration["EmailCode:HmacKey"] ?? (isDevelopment ? DevelopmentHmacKey : null),
        };
        if (isDevelopment)
        {
            options.PerAddressPerHour = 100_000;
            options.PerIpPerHour = 100_000;
            options.VerifyPerIpPerHour = 100_000;
            options.MaxFailedVerifiesPerAddressPerDay = 100_000;
            options.MaxFailedVerifiesPerSourcePerDay = 100_000;
        }

        options.MaxFailedVerifiesPerAddressPerDay =
            Positive(configuration, "MaxFailedVerifiesPerAddressPerDay") ?? options.MaxFailedVerifiesPerAddressPerDay;
        options.MaxFailedVerifiesPerSourcePerDay =
            Positive(configuration, "MaxFailedVerifiesPerSourcePerDay") ?? options.MaxFailedVerifiesPerSourcePerDay;
        options.PerAddressPerHour = Positive(configuration, "PerAddressPerHour") ?? options.PerAddressPerHour;
        options.PerIpPerHour = Positive(configuration, "PerIpPerHour") ?? options.PerIpPerHour;
        options.VerifyPerIpPerHour = Positive(configuration, "VerifyPerIpPerHour") ?? options.VerifyPerIpPerHour;
        if (int.TryParse(configuration["EmailCode:ResendCooldownSeconds"], out var cooldown) && cooldown >= 0)
            options.ResendCooldown = TimeSpan.FromSeconds(cooldown);
        return options;
    }

    private static int? Positive(IConfiguration configuration, string name) =>
        int.TryParse(configuration[$"EmailCode:{name}"], out var value) && value > 0 ? value : null;
}

public enum StartOutcome { Sent, AlreadySent, RateLimited, InvalidAddress, Unavailable }

public readonly record struct StartResult(StartOutcome Outcome, int RetryAfterSeconds = 0);

public enum VerifyOutcome { Success, Mismatch, Expired, Unavailable, RateLimited }

/// <param name="Daily">With <see cref="VerifyOutcome.RateLimited"/>: the daily wrong-guess budget is
/// spent, so the person should be told to try again tomorrow or use another sign-in method (rather
/// than given a wait of hours).</param>
public readonly record struct VerifyResult(VerifyOutcome Outcome, int AttemptsLeft = 0, int RetryAfterSeconds = 0, bool Daily = false);

/// <summary>Email one-time-code sign-in logic (spec 030, research.md R7): a 6-digit CSPRNG code,
/// stored only as an HMAC keyed by a server secret, 10 minute expiry, single use, 5 attempts, and
/// rate limits per address (5/hour), per client IP (20/hour) and a 60 second resend cooldown. The
/// same client request id inside the expiry window sends nothing more, which makes a retry over a
/// slow network safe. Neither the address, the code nor the IP is ever written to a log (FR-022).
///
/// Hardening from the spec 030 review: an attempt slot is taken atomically <em>before</em> a guess
/// is compared (parallel guesses cannot exceed the limit) and verify has a per-IP limit; a refused
/// request never uses up quota; and a resend while a code is still live re-sends that same code
/// (derived from a stored salt, never stored itself), so nobody can invalidate a code in flight or
/// reset its attempt counter by asking for another.</summary>
public sealed class EmailCodeService
{
    private static readonly TimeSpan Hour = TimeSpan.FromHours(1);
    private static readonly TimeSpan Day = TimeSpan.FromDays(1);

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

        // Conditional increments: a refused request takes nothing, so a flood of refused requests
        // cannot use up the quota of the address (or of a shared IP) it is aimed at.
        var addressKey = $"EMAIL#{emailHash}";
        var ipKey = IpRateKey("IP", clientIp, "start");
        if (await _repository.TryIncrementRateAsync(addressKey, now, Hour, _options.PerAddressPerHour) is null)
        {
            _logger.LogInformation("Email code start: rate limited.");
            return new StartResult(StartOutcome.RateLimited, SecondsToNextWindow(now, Hour));
        }
        if (ipKey is not null && await _repository.TryIncrementRateAsync(ipKey, now, Hour, _options.PerIpPerHour) is null)
        {
            await _repository.ReleaseRateAsync(addressKey, now, Hour); // refused as a whole: the address keeps its slot
            _logger.LogInformation("Email code start: rate limited.");
            return new StartResult(StartOutcome.RateLimited, SecondsToNextWindow(now, Hour));
        }

        // A code that is still live is re-sent as it is: asking for another must never kill the one
        // in flight, nor reset its attempt counter.
        var reuse = existing is not null && !existing.Used && existing.ExpiresAt > now
            && existing.Attempts < _options.MaxAttempts && !string.IsNullOrEmpty(existing.Salt);
        string code;
        // The refreshed expiry is capped at twice the lifetime from when the code was first issued, so
        // repeated resends cannot keep one code (and the old emails holding it) alive indefinitely.
        var refreshedExpiry = reuse ? CappedExpiry(existing!, now) : default;
        if (reuse && await _repository.MarkResentAsync(emailHash, requestId ?? string.Empty, now, refreshedExpiry))
        {
            code = DeriveCode(normalised, existing!.Salt);
        }
        else
        {
            reuse = false;
            var salt = Convert.ToHexString(RandomNumberGenerator.GetBytes(16));
            code = DeriveCode(normalised, salt);
            await _repository.SaveAsync(new EmailCodeState
            {
                EmailHash = emailHash,
                CodeHmac = Hmac(normalised, code),
                RequestId = requestId ?? string.Empty,
                SentAt = now,
                IssuedAt = now,
                ExpiresAt = now + _options.CodeLifetime,
                Salt = salt,
            });
        }

        try
        {
            await _sender.SendAsync(normalised, code, cancellationToken);
        }
        catch (Exception ex)
        {
            // Type only: a provider's exception message can echo the address.
            _logger.LogWarning("Email code start: sender failed ({ErrorType}).", ex.GetType().Name);
            try
            {
                if (!reuse) await _repository.DeleteAsync(emailHash); // a resend leaves the live code alone
                // Nothing was delivered, so the quota this request took goes back: the person can try again.
                await _repository.ReleaseRateAsync(addressKey, now, Hour);
                if (ipKey is not null) await _repository.ReleaseRateAsync(ipKey, now, Hour);
            }
            catch (Exception cleanup)
            {
                // The sender's failure is the one to surface; a failed clean-up only costs some quota.
                _logger.LogWarning("Email code start: clean-up after a failed send also failed ({ErrorType}).", cleanup.GetType().Name);
            }
            throw;
        }

        _logger.LogInformation("Email code start: code sent.");
        return new StartResult(StartOutcome.Sent);
    }

    /// <summary>Checks the code and, when right, consumes it (single use).</summary>
    public async Task<VerifyResult> VerifyAsync(string email, string? code, string? clientIp = null)
    {
        if (!IsConfigured) return new VerifyResult(VerifyOutcome.Unavailable);

        var now = _clock.GetUtcNow();

        // Per-IP limit across every address: someone guessing codes for many addresses runs out.
        var ipKey = IpRateKey("VIP", clientIp, "verify");
        if (ipKey is not null && await _repository.TryIncrementRateAsync(ipKey, now, Hour, _options.VerifyPerIpPerHour) is null)
        {
            _logger.LogInformation("Email code verify: rate limited.");
            return new VerifyResult(VerifyOutcome.RateLimited, RetryAfterSeconds: SecondsToNextWindow(now, Hour));
        }

        var normalised = SignInMethod.NormaliseEmail(email ?? string.Empty);
        var emailHash = SignInMethod.SubjectForEmail(normalised);
        var state = await _repository.GetAsync(emailHash);

        if (state is null || state.Used || state.ExpiresAt <= now || state.Attempts >= _options.MaxAttempts)
            return new VerifyResult(VerifyOutcome.Expired);

        // The daily wrong-guess budgets: one per source (this address from this client IP or /64, so a
        // source can only lock itself out) and a higher backstop for the address across all sources
        // (a caller whose IP is unknown is held by the backstop alone). Slots are taken before the
        // comparison (so parallel guesses cannot overshoot) and given back when the guess turns out right.
        var sourceKey = IpRateKey($"FAILSRC#{emailHash}", clientIp, "verify");
        var addressKey = $"FAIL#{emailHash}";
        if (sourceKey is not null
            && await _repository.TryIncrementRateAsync(sourceKey, now, Day, _options.MaxFailedVerifiesPerSourcePerDay) is null)
        {
            _logger.LogInformation("Email code verify: source locked for the day.");
            return new VerifyResult(VerifyOutcome.RateLimited, RetryAfterSeconds: SecondsToNextWindow(now, Day), Daily: true);
        }
        if (await _repository.TryIncrementRateAsync(addressKey, now, Day, _options.MaxFailedVerifiesPerAddressPerDay) is null)
        {
            if (sourceKey is not null) await _repository.ReleaseRateAsync(sourceKey, now, Day); // refused as a whole
            _logger.LogInformation("Email code verify: address locked for the day.");
            return new VerifyResult(VerifyOutcome.RateLimited, RetryAfterSeconds: SecondsToNextWindow(now, Day), Daily: true);
        }

        // Take the attempt slot first, atomically, then compare: parallel guesses each need a slot,
        // so no burst can make more than MaxAttempts guesses at one code.
        var attempts = await _repository.TryTakeAttemptAsync(emailHash, _options.MaxAttempts);
        if (attempts is null)
        {
            await ReleaseFailSlotsAsync(addressKey, sourceKey, now); // nothing was guessed
            return new VerifyResult(VerifyOutcome.Expired);
        }

        var supplied = (code ?? string.Empty).Trim();
        var matches = supplied.Length == 6 && supplied.All(char.IsAsciiDigit)
            && CryptographicOperations.FixedTimeEquals(
                Encoding.UTF8.GetBytes(Hmac(normalised, supplied)), Encoding.UTF8.GetBytes(state.CodeHmac));

        if (!matches)
        {
            _logger.LogInformation("Email code verify: mismatch.");
            return new VerifyResult(VerifyOutcome.Mismatch, Math.Max(0, _options.MaxAttempts - attempts.Value));
        }

        // Right code: this was not a wrong guess, so it must not count against the daily budget.
        await ReleaseFailSlotsAsync(addressKey, sourceKey, now);

        if (!await _repository.MarkUsedAsync(emailHash))
            return new VerifyResult(VerifyOutcome.Expired); // lost a race to another verify of the same code

        _logger.LogInformation("Email code verify: success.");
        return new VerifyResult(VerifyOutcome.Success);
    }

    private async Task ReleaseFailSlotsAsync(string addressKey, string? sourceKey, DateTimeOffset now)
    {
        await _repository.ReleaseRateAsync(addressKey, now, Day);
        if (sourceKey is not null) await _repository.ReleaseRateAsync(sourceKey, now, Day);
    }

    /// <summary>Drops any live code for the address (account deletion, FR-020).</summary>
    public Task DeleteForAddressAsync(string email) =>
        _repository.DeleteAsync(SignInMethod.SubjectForEmail(email));

    /// <summary>The 6-digit code for an address and salt: a keyed hash, so it cannot be worked out
    /// without the server key, yet can be re-derived (for a resend) from the stored salt.</summary>
    private string DeriveCode(string normalisedEmail, string salt)
    {
        using var hmac = new HMACSHA256(Encoding.UTF8.GetBytes(_options.HmacKey!));
        var bytes = hmac.ComputeHash(Encoding.UTF8.GetBytes($"code|{normalisedEmail}|{salt}"));
        return (BitConverter.ToUInt32(bytes, 0) % 1_000_000).ToString("D6");
    }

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

    /// <summary>The rate-counter key for a client address: an IPv4 address as itself, an IPv6 address by
    /// its /64. Null when no address resolved: the per-IP limit is then skipped (the per-address
    /// limits still apply) with a warning, rather than putting every unresolved caller into one
    /// shared bucket that would rate-limit all of them together. The address is never logged.</summary>
    private string? IpRateKey(string prefix, string? clientIp, string operation)
    {
        var bucket = RequestClientIp.Bucket(clientIp);
        if (bucket is null)
        {
            _logger.LogWarning("Email code {Operation}: client address unknown, per-IP limit skipped.", operation);
            return null;
        }
        return $"{prefix}#{SignInMethod.SubjectForEmail(bucket)}";
    }

    private DateTimeOffset CappedExpiry(EmailCodeState existing, DateTimeOffset now)
    {
        // A code issued before IssuedAt existed (only live for minutes around a deploy) has no known
        // issue time to cap from, so it is not extended at all.
        if (existing.IssuedAt.Year < 2000) return existing.ExpiresAt;
        var cap = existing.IssuedAt + _options.CodeLifetime + _options.CodeLifetime;
        var refreshed = now + _options.CodeLifetime;
        return refreshed < cap ? refreshed : cap;
    }

    private static int CeilSeconds(TimeSpan span) => Math.Max(1, (int)Math.Ceiling(span.TotalSeconds));

    private static int SecondsToNextWindow(DateTimeOffset now, TimeSpan window)
    {
        var next = new DateTimeOffset((now.UtcTicks / window.Ticks + 1) * window.Ticks, TimeSpan.Zero);
        return CeilSeconds(next - now);
    }
}
