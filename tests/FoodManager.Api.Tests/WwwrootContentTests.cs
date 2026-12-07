using System.Net;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>The public privacy and data-deletion pages describe what the app really does (Play and
/// the sign-in providers require it). Spec 030 added three sign-in providers and an email code, so
/// both pages must say so (FR-020 and the deletion requirements).</summary>
public sealed class WwwrootContentTests : IDisposable
{
    private readonly string _dataDir = Path.Combine(Path.GetTempPath(), $"foodmgr-www-{Guid.NewGuid()}");
    private readonly WebApplicationFactory<Program> _factory;
    private readonly HttpClient _client;

    public WwwrootContentTests()
    {
        _factory = new WebApplicationFactory<Program>().WithWebHostBuilder(b =>
        {
            b.UseEnvironment("Development");
            b.UseSetting("DataStore:BasePath", _dataDir);
        });
        _client = _factory.CreateClient();
    }

    public void Dispose()
    {
        _factory.Dispose();
        try { if (Directory.Exists(_dataDir)) Directory.Delete(_dataDir, recursive: true); } catch (IOException) { }
    }

    private async Task<string> PageAsync(string path)
    {
        var response = await _client.GetAsync(path);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        return await response.Content.ReadAsStringAsync();
    }

    [Theory]
    [InlineData("/privacy-policy.html")]
    [InlineData("/data-deletion.html")]
    public async Task BothPagesMentionSignInMethods(string path)
    {
        var html = await PageAsync(path);

        Assert.Contains("sign-in method", html, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public async Task PrivacyPolicy_NamesEveryProvider_AndSaysWhenAnEmailAddressIsStored()
    {
        var html = await PageAsync("/privacy-policy.html");

        foreach (var provider in new[] { "Amazon", "Google", "Microsoft" })
            Assert.Contains(provider, html);
        Assert.Contains("email address is stored only if", html);
        Assert.Contains("never match accounts by email address", html);
        Assert.Contains("Linked sign-in methods", html);
        Assert.Contains("all of its sign-in methods", html);
    }

    [Fact]
    public async Task PrivacyPolicy_SaysWhatAlexaSendsUs_AndWhereRecipesAndMealPlansAreKept()
    {
        var html = await PageAsync("/privacy-policy.html");

        // Alexa certification: the skill's privacy URL must describe what the skill collects.
        Assert.Contains("never receive recordings of your", html);
        Assert.Contains("identifier Amazon gives us for your Alexa user", html);
        Assert.Contains("Recipes, favourites and meal plans", html);
        Assert.Contains("everything on our server is removed when you delete your account", html);
    }

    [Fact]
    public async Task PrivacyPolicy_SaysThePhoneContactsRecipeSitesDirectly_AndHowItIdentifiesItself()
    {
        var html = await PageAsync("/privacy-policy.html");

        Assert.Contains("Importing a recipe and showing directions", html);
        Assert.Contains("your phone contacts", html);
        Assert.Contains("does not pass through our servers", html);
        Assert.Contains("https://foodmanager.online", html);
    }

    [Fact]
    public async Task PrivacyPolicy_SaysTheFreeVersionShowsAds_WhatGoogleCollects_AndHowToChoose()
    {
        var html = await PageAsync("/privacy-policy.html");

        // The app shows AdMob banners to free users; Play, AdMob and UK consent rules need this said.
        Assert.Contains("Ads in the free version", html);
        Assert.Contains("Google AdMob", html);
        Assert.Contains("advertising ID", html);
        Assert.Contains("approximate location", html);
        Assert.Contains("Ad privacy choices", html);
        Assert.Contains("https://policies.google.com/technologies/partner-sites", html);
        Assert.DoesNotContain("We don't show ads", html);
    }

    [Fact]
    public async Task DataDeletion_ExplainsRemovingAMethod_AndThatAccountDeletionRemovesThemAll()
    {
        var html = await PageAsync("/data-deletion.html");

        Assert.Contains("Linked sign-in methods", html);
        Assert.Contains("all of its sign-in methods", html);
        Assert.Contains("email address we stored", html);
    }
}
