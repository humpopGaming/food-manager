using System.Text.RegularExpressions;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class LinkingPageTests
{
    private static string Css(string html) => Regex.Match(html, "<style>(.*?)</style>", RegexOptions.Singleline).Groups[1].Value;

    private static string Token(string css, string name) =>
        Regex.Match(css, $"--{name}:(#[0-9A-Fa-f]{{6}})").Groups[1].Value;

    private static double Luminance(string hex)
    {
        double Channel(int offset)
        {
            var c = Convert.ToInt32(hex.Substring(1 + offset, 2), 16) / 255.0;
            return c <= 0.03928 ? c / 12.92 : Math.Pow((c + 0.055) / 1.055, 2.4);
        }
        return 0.2126 * Channel(0) + 0.7152 * Channel(2) + 0.0722 * Channel(4);
    }

    private static double Contrast(string a, string b)
    {
        var (hi, lo) = (Luminance(a), Luminance(b));
        if (hi < lo) (hi, lo) = (lo, hi);
        return (hi + 0.05) / (lo + 0.05);
    }

    [Fact]
    public void ErrorBanner_TextReachesWcagAaOnItsWash()
    {
        var html = LinkingPage.EmailAddress("p", "tok", "That didn't work.");
        var css = Css(html);

        Assert.Contains("class=\"error\"", html);
        Assert.True(Contrast(Token(css, "error"), Token(css, "error-wash")) >= 4.5,
            "error text on the error wash must be at least 4.5:1");
    }

    [Fact]
    public void ResendButton_TextReachesWcagAaOnItsBackground()
    {
        var css = Css(LinkingPage.EmailCode("p", "a@example.com", "tok"));

        Assert.True(Contrast(Token(css, "primary"), Token(css, "canvas")) >= 4.5);
    }

    [Fact]
    public void EmailCodeStep_OffersResendCode_AsAFormThatKeepsTheSessionAndAddress()
    {
        var html = LinkingPage.EmailCode("pend123", "a@example.com", "tok");

        Assert.Contains("Resend code", html);
        var resend = Regex.Match(html, "<form method=\"post\" action=\"/oauth/email/send\">(.*?)</form>", RegexOptions.Singleline).Groups[1].Value;
        Assert.Contains("name=\"pending\" value=\"pend123\"", resend);
        Assert.Contains("name=\"email\" value=\"a@example.com\"", resend);
        Assert.Contains("name=\"resend\" value=\"1\"", resend);
    }
}
