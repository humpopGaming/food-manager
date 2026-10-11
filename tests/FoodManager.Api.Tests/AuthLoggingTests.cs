using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>FR-022 / SC-006: no email address, code, handoff, merge ticket, session token, provider
/// subject or client IP ever appears in a log line, on the success paths, the failure paths and the
/// exception paths of every new sign-in endpoint. Each controller and service is given a capturing
/// logger, a full flow is run through it, and every captured message (and exception text) is searched
/// for each secret.</summary>
public sealed class AuthLoggingTests : IDisposable
{
    private const string Address = "audit.person@example.test";
    private const string Ip = "198.51.100.77";
    private const string ProviderSubject = "provider-subject-AUDIT-1234";
    private const string LeakyDetail = "leaky-detail-AUDIT-5678";

    private readonly string _dbPath = Path.Combine(Path.GetTempPath(), $"foodmgr-logaudit-{Guid.NewGuid()}.db");
    private readonly FakeClock _clock = new();
    private readonly CapturingSender _sender = new();
    private readonly List<string> _secrets = [Address, "audit.person", Ip, ProviderSubject, LeakyDetail];

    private readonly CapturingLogger<EmailCodeService> _emailLog = new();
    private readonly CapturingLogger<AuthController> _authLog = new();
    private readonly CapturingLogger<WebAuthController> _webLog = new();
    private readonly CapturingLogger<SignInMethodsController> _methodsLog = new();
    private readonly CapturingLogger<OAuthController> _oauthLog = new();

    private readonly SqliteUserAccountRepository _accounts;
    private readonly SqliteSignInMethodRepository _methods;
    private readonly SqliteAppSessionTokenRepository _sessions;
    private readonly SqliteWebAuthRepository _web;
    private readonly SqliteAlexaOAuthTokenRepository _alexa;
    private readonly SqliteMembershipRepository _memberships;
    private readonly EmailCodeService _emailService;
    private readonly SignInService _signIn;
    private readonly Mock<IGoogleIdentityService> _google = new();
    private readonly FakeWebProvider _provider = new("microsoft");

    public AuthLoggingTests()
    {
        _accounts = new SqliteUserAccountRepository(_dbPath);
        _methods = new SqliteSignInMethodRepository(_dbPath);
        _sessions = new SqliteAppSessionTokenRepository(_dbPath);
        _web = new SqliteWebAuthRepository(_dbPath);
        _alexa = new SqliteAlexaOAuthTokenRepository(_dbPath);
        _memberships = new SqliteMembershipRepository(_dbPath);
        _emailService = new EmailCodeService(new SqliteEmailCodeRepository(_dbPath), _sender, new EmailCodeOptions { HmacKey = "k" }, _clock, _emailLog);
        _signIn = new SignInService(_accounts, _sessions, new SignInMethodService(_methods));
    }

    public void Dispose() { try { if (File.Exists(_dbPath)) File.Delete(_dbPath); } catch (IOException) { } }

    private static ControllerContext Context(string? bearer = null, string? forwardedFor = null)
    {
        var ctx = new DefaultHttpContext();
        if (bearer is not null) ctx.Request.Headers.Authorization = $"Bearer {bearer}";
        if (forwardedFor is not null) ctx.Request.Headers["X-Forwarded-For"] = forwardedFor;
        return new ControllerContext { HttpContext = ctx };
    }

    private readonly LinkingSessionBinding _binding = new("alexa-secret");

    private AuthController Auth() => new(_signIn, _emailService, _google.Object, _authLog) { ControllerContext = Context(forwardedFor: Ip) };

    private WebAuthController WebController() => new(
        [_provider], _web, _signIn, _accounts, new InMemoryPendingAuthorizationRepository(), new AlexaLinkCompletion(new SqliteAuthorizationCodeRepository(_dbPath)), _binding,
        new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?> { ["Server:BaseUrl"] = "https://api.example.com" }).Build(), _webLog)
    { ControllerContext = Context() };

    private SignInMethodsController Methods(string bearer) => new(
        _sessions, _accounts, _methods, new SignInMethodService(_methods), _memberships, _methodsLog, _emailService, _google.Object, _web, _alexa,
        new AccountMergeService(_accounts, _methods, _sessions, _alexa, _memberships))
    { ControllerContext = Context(bearer) };

    private OAuthController OAuth(IPendingAuthorizationRepository pending) => new(
        _accounts, new SqliteAuthorizationCodeRepository(_dbPath), pending, _alexa, _google.Object,
        "alexa-client", "alexa-secret", "google-client", "https://api.example.com", _binding, _oauthLog, [_provider], _emailService)
    { ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() } };

    private void AssertNothingLeaked(params string[] extraSecrets)
    {
        var all = _emailLog.Messages.Concat(_authLog.Messages).Concat(_webLog.Messages).Concat(_methodsLog.Messages).Concat(_oauthLog.Messages).ToList();
        Assert.NotEmpty(all); // the audit must actually have observed logging
        foreach (var message in all)
            foreach (var secret in _secrets.Concat(extraSecrets).Where(s => !string.IsNullOrEmpty(s)))
                Assert.DoesNotContain(secret, message, StringComparison.OrdinalIgnoreCase);
    }

    private static string Pkce(out string challenge)
    {
        var verifier = Convert.ToBase64String(System.Security.Cryptography.RandomNumberGenerator.GetBytes(32)).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        challenge = Convert.ToBase64String(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.ASCII.GetBytes(verifier))).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        return verifier;
    }

    [Fact]
    public async Task EmailStartAndVerify_NeverLogTheAddressTheCodeOrTheIp_OnAnyPath()
    {
        var auth = Auth();
        await auth.EmailStart(new EmailStartRequest { Email = Address, RequestId = "r1" });
        var code = _sender.Sent.Single().Code;
        var wrong = code == "000000" ? "111111" : "000000";
        await auth.EmailVerify(new EmailVerifyRequest { Email = Address, Code = wrong });          // mismatch
        await auth.EmailStart(new EmailStartRequest { Email = Address, RequestId = "r1" });          // repeated request id
        await auth.EmailStart(new EmailStartRequest { Email = Address, RequestId = "r2" });          // cooldown / rate limit
        await auth.EmailStart(new EmailStartRequest { Email = "not an address", RequestId = "r3" }); // invalid
        var signedIn = await auth.EmailVerify(new EmailVerifyRequest { Email = Address, Code = code, DeviceId = "dev" });
        await auth.EmailVerify(new EmailVerifyRequest { Email = Address, Code = code });             // reused: expired
        _clock.Advance(TimeSpan.FromMinutes(2));
        _sender.Fail = true;                                                                         // sender throws
        await auth.EmailStart(new EmailStartRequest { Email = Address, RequestId = "r4" });

        var body = (SignInResponse)((OkObjectResult)signedIn).Value!;
        AssertNothingLeaked(code, wrong, body.SessionToken);
    }

    [Fact]
    public async Task GoogleSignIn_RejectedToken_NeverLogsTheTokenOrItsReason()
    {
        _google.Setup(g => g.ValidateIdTokenAsync("google-id-token-AUDIT")).ThrowsAsync(new InvalidOperationException(LeakyDetail + " " + Address));
        await Auth().Google(new GoogleSignInRequest { IdToken = "google-id-token-AUDIT" });
        await Auth().EmailStart(new EmailStartRequest { Email = Address, RequestId = "r" }); // ensure something was logged

        AssertNothingLeaked("google-id-token-AUDIT");
    }

    [Fact]
    public async Task WebSignIn_StartCallbackHandoff_NeverLogTheHandoffTheStateOrTheSubject_EvenWhenTheProviderFails()
    {
        var controller = WebController();
        var verifier = Pkce(out var challenge);
        var start = (RedirectResult)await controller.Start("microsoft", "app", challenge);
        var state = System.Web.HttpUtility.ParseQueryString(new Uri(start.Url).Query)["state"]!;
        _provider.Identity = new WebIdentity(ProviderSubject, Address, "Audit Person");
        var callback = (RedirectResult)await controller.Callback("microsoft", "provider-code-AUDIT", state, null);
        var handoff = System.Web.HttpUtility.ParseQueryString(new Uri(callback.Url).Query)["handoff"]!;
        var signedIn = await controller.Handoff(new HandoffRequest { Handoff = handoff, CodeVerifier = verifier });
        await controller.Handoff(new HandoffRequest { Handoff = handoff, CodeVerifier = verifier }); // reused

        var failingStart = (RedirectResult)await controller.Start("microsoft", "app", challenge);
        _provider.Fail = true; // WebIdentityException("simulated") is thrown by the fake; add leaky text via a subclass below
        await controller.Callback("microsoft", "code2", System.Web.HttpUtility.ParseQueryString(new Uri(failingStart.Url).Query)["state"]!, null);

        var body = (SignInResponse)((OkObjectResult)signedIn).Value!;
        AssertNothingLeaked(handoff, state, verifier, challenge, body.SessionToken, "provider-code-AUDIT");
    }

    [Fact]
    public async Task AddMethodAndMerge_NeverLogTheTicketTheCodeOrTheAddress()
    {
        var target = await _accounts.GetOrCreateBySignInAsync(SignInProviders.Amazon, "amzn-audit-target", null, null);
        var token = await _sessions.IssueAsync(target.Id, "dev");
        var other = await _accounts.GetOrCreateBySignInAsync(SignInProviders.Email, SignInMethod.SubjectForEmail(Address), Address, null);
        await _emailService.StartAsync(Address, "r-audit", Ip);
        var code = _sender.Sent.Last().Code;
        var methods = Methods(token);

        var conflict = (ConflictObjectResult)await methods.AddEmail(new AddEmailMethodRequest { Email = Address, Code = code });
        var ticket = (string)conflict.Value!.GetType().GetProperty("mergeTicket")!.GetValue(conflict.Value)!;
        await methods.Merge(new MergeRequest { MergeTicket = "bogus-ticket-AUDIT" });
        await methods.Merge(new MergeRequest { MergeTicket = ticket });
        _google.Setup(g => g.ValidateIdTokenAsync("bad-AUDIT")).ThrowsAsync(new InvalidOperationException(LeakyDetail));
        await methods.AddGoogle(new AddGoogleMethodRequest { IdToken = "bad-AUDIT" });
        await methods.Remove("amazon", Guid.NewGuid().ToString("N"));
        _ = other;

        AssertNothingLeaked(ticket, code, token, "bogus-ticket-AUDIT", "bad-AUDIT");
    }

    [Fact]
    public async Task LinkingPageEmailForm_NeverLogsTheAddressOrTheCode()
    {
        var pending = new InMemoryPendingAuthorizationRepository();
        await pending.SaveAsync("corr-audit", "https://pitangui.amazon.com/api/skill/link/v", "amazon-state");
        var oauth = OAuth(pending);
        LinkingBrowser.Hold(oauth, _binding, "corr-audit");
        LinkingBrowser.Hold(oauth, _binding, "corr-audit-2");

        await oauth.EmailSend("corr-audit", Address, csrf: _binding.FormToken("corr-audit"));
        var code = _sender.Sent.Last().Code;
        await oauth.EmailVerify("corr-audit", Address, code == "000000" ? "111111" : "000000", csrf: _binding.FormToken("corr-audit"));
        await oauth.EmailVerify("corr-audit", Address, code, csrf: _binding.FormToken("corr-audit"));
        _sender.Fail = true;
        _clock.Advance(TimeSpan.FromMinutes(2));
        await pending.SaveAsync("corr-audit-2", "https://pitangui.amazon.com/api/skill/link/v", "s2");
        await oauth.EmailSend("corr-audit-2", Address, csrf: _binding.FormToken("corr-audit-2"));

        AssertNothingLeaked(code, "corr-audit");
    }
}
