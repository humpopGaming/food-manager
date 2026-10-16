using System.Net;
using FoodManager.Api.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>The address the per-IP rate limits key on. A header the caller can set must never beat
/// the address the connection really came from (spec 030 review).</summary>
public class RequestClientIpTests
{
    private static HttpContext Context(string? remote, string? forwardedFor = null, bool trustForwarded = false)
    {
        var services = new ServiceCollection();
        services.AddSingleton<IConfiguration>(new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Network:TrustForwardedFor"] = trustForwarded ? "true" : "false" })
            .Build());
        var http = new DefaultHttpContext { RequestServices = services.BuildServiceProvider() };
        if (remote is not null) http.Connection.RemoteIpAddress = IPAddress.Parse(remote);
        if (forwardedFor is not null) http.Request.Headers["X-Forwarded-For"] = forwardedFor;
        return http;
    }

    [Fact]
    public void ARoutableRemoteAddress_WinsOverAForgedForwardedHeader_EvenWhenForwardingIsTrusted()
    {
        var ip = RequestClientIp.From(Context("203.0.113.9", forwardedFor: "198.51.100.1", trustForwarded: true));

        Assert.Equal("203.0.113.9", ip);
    }

    [Fact]
    public void NoRemoteAddress_AndForwardingNotTrusted_ResolvesNothing()
    {
        Assert.Null(RequestClientIp.From(Context(null, forwardedFor: "198.51.100.1", trustForwarded: false)));
    }

    [Fact]
    public void NoRemoteAddress_AndForwardingTrusted_UsesTheLastHop()
    {
        var ip = RequestClientIp.From(Context(null, forwardedFor: "1.1.1.1, 198.51.100.7", trustForwarded: true));

        Assert.Equal("198.51.100.7", ip);
    }

    [Fact]
    public void ALoopbackRemote_AndForwardingTrusted_UsesTheLastHop()
    {
        var ip = RequestClientIp.From(Context("127.0.0.1", forwardedFor: "198.51.100.7", trustForwarded: true));

        Assert.Equal("198.51.100.7", ip);
    }

    [Fact]
    public void ALoopbackRemote_AndForwardingNotTrusted_IsTheLoopbackAddress_NotTheHeader()
    {
        // Local development: the device suite reaches the API from one address and the header is ignored.
        var ip = RequestClientIp.From(Context("127.0.0.1", forwardedFor: "198.51.100.7", trustForwarded: false));

        Assert.Equal("127.0.0.1", ip);
    }

    [Fact]
    public void ATrustedHeaderThatIsNotAnAddress_IsIgnored()
    {
        Assert.Null(RequestClientIp.From(Context(null, forwardedFor: "not-an-ip", trustForwarded: true)));
    }

    [Fact]
    public void NoHttpContext_ResolvesNothing() => Assert.Null(RequestClientIp.From(null));

    [Fact]
    public void ForwardingIsOffByDefault_WhenNothingIsConfigured()
    {
        var http = new DefaultHttpContext { RequestServices = new ServiceCollection().BuildServiceProvider() };
        http.Request.Headers["X-Forwarded-For"] = "198.51.100.7";

        Assert.Null(RequestClientIp.From(http));
    }

    [Theory]
    [InlineData("203.0.113.9", "203.0.113.9")]
    [InlineData("2001:db8:1:2:aaaa:bbbb:cccc:dddd", "2001:db8:1:2::/64")]
    [InlineData("2001:db8:1:2:1111:2222:3333:4444", "2001:db8:1:2::/64")]
    [InlineData("::ffff:203.0.113.9", "203.0.113.9")]
    public void Bucket_KeepsAnIPv4Address_AndGroupsAnIPv6Address_ByItsSlash64(string ip, string expected)
    {
        Assert.Equal(expected, RequestClientIp.Bucket(ip));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("garbage")]
    public void Bucket_OfNothingUsable_IsNull(string? ip) => Assert.Null(RequestClientIp.Bucket(ip));
}
