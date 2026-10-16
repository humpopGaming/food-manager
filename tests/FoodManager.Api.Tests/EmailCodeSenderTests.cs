using Amazon.SimpleEmailV2;
using Amazon.SimpleEmailV2.Model;
using FoodManager.Api.Services;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

public class EmailCodeSenderTests
{
    [Fact]
    public async Task DevCodeSink_KeepsTheLatestCodePerAddress_CaseInsensitively()
    {
        var sink = new DevCodeSink();

        await sink.SendAsync("a@example.com", "111111");
        await sink.SendAsync("a@example.com", "222222");
        await sink.SendAsync("b@example.com", "333333");

        Assert.Equal("222222", sink.Latest("A@Example.com"));
        Assert.Equal("333333", sink.Latest("b@example.com"));
        Assert.Null(sink.Latest("nobody@example.com"));
    }

    [Fact]
    public async Task SesSender_SendsPlainTextAndHtml_FromTheConfiguredAddressAndConfigurationSet()
    {
        SendEmailRequest? captured = null;
        var ses = new Mock<IAmazonSimpleEmailServiceV2>();
        ses.Setup(s => s.SendEmailAsync(It.IsAny<SendEmailRequest>(), It.IsAny<CancellationToken>()))
            .Callback<SendEmailRequest, CancellationToken>((r, _) => captured = r)
            .ReturnsAsync(new SendEmailResponse());
        var sender = new SesEmailCodeSender(ses.Object, "Food Manager <noreply@example.org>", "foodmgr-config-set");

        await sender.SendAsync("alice@example.com", "123456");

        Assert.NotNull(captured);
        Assert.Equal("Food Manager <noreply@example.org>", captured!.FromEmailAddress);
        Assert.Equal("foodmgr-config-set", captured.ConfigurationSetName);
        Assert.Equal(new[] { "alice@example.com" }, captured.Destination.ToAddresses);
        Assert.Contains("123456", captured.Content.Simple.Body.Text.Data);
        Assert.Contains("Your Food Manager code is 123456. It expires in 10 minutes.", captured.Content.Simple.Body.Text.Data);
        Assert.Contains("123456", captured.Content.Simple.Body.Html.Data);
        // Subjects show on lock screens and in notification previews: the code is in the body only.
        Assert.DoesNotContain("123456", captured.Content.Simple.Subject.Data);
    }

    [Fact]
    public async Task SesSender_WithoutAConfigurationSet_OmitsIt()
    {
        SendEmailRequest? captured = null;
        var ses = new Mock<IAmazonSimpleEmailServiceV2>();
        ses.Setup(s => s.SendEmailAsync(It.IsAny<SendEmailRequest>(), It.IsAny<CancellationToken>()))
            .Callback<SendEmailRequest, CancellationToken>((r, _) => captured = r)
            .ReturnsAsync(new SendEmailResponse());

        await new SesEmailCodeSender(ses.Object, "noreply@example.org", null).SendAsync("a@example.com", "654321");

        Assert.Null(captured!.ConfigurationSetName);
    }

    [Fact]
    public async Task SesSender_WithoutAFromAddress_RefusesToSend()
    {
        var ses = new Mock<IAmazonSimpleEmailServiceV2>();
        var sender = new SesEmailCodeSender(ses.Object, null, null);

        await Assert.ThrowsAsync<InvalidOperationException>(() => sender.SendAsync("a@example.com", "123456"));

        ses.Verify(s => s.SendEmailAsync(It.IsAny<SendEmailRequest>(), It.IsAny<CancellationToken>()), Times.Never);
    }
}
