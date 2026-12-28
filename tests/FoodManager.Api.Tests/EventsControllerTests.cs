using System.Text.Json;
using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using Microsoft.AspNetCore.Mvc;
using Moq;
using Newtonsoft.Json.Linq;
using Xunit;

namespace FoodManager.Api.Tests;

public class EventsControllerTests
{
    private readonly Mock<ITelemetryEventSink> _mockSink;
    private readonly EventsController _controller;

    public EventsControllerTests()
    {
        _mockSink = new Mock<ITelemetryEventSink>();
        _controller = new EventsController(_mockSink.Object);
    }

    [Fact]
    public async Task Post_ValidTypeAndPayload_SendsToSinkAndReturns201WithId()
    {
        var request = new EventSubmissionRequest
        {
            Type = "client-error",
            Payload = JToken.Parse("{\"message\":\"boom\"}")
        };

        var result = await _controller.Post(request);

        var created = Assert.IsType<CreatedResult>(result);
        Assert.Equal(201, created.StatusCode);
        _mockSink.Verify(s => s.TrackAsync("client-error", "client", It.IsAny<JsonElement>()), Times.Once);
    }

    [Fact]
    public async Task Post_MissingType_Returns400AndDoesNotSend()
    {
        var request = new EventSubmissionRequest { Type = null, Payload = JToken.Parse("{}") };

        var result = await _controller.Post(request);

        Assert.IsType<ObjectResult>(result);
        Assert.Equal(400, ((ObjectResult)result).StatusCode);
        _mockSink.Verify(s => s.TrackAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<JsonElement>()), Times.Never);
    }

    [Fact]
    public async Task Post_MissingPayload_Returns400AndDoesNotSend()
    {
        var request = new EventSubmissionRequest { Type = "client-error", Payload = null };

        var result = await _controller.Post(request);

        Assert.IsType<ObjectResult>(result);
        Assert.Equal(400, ((ObjectResult)result).StatusCode);
        _mockSink.Verify(s => s.TrackAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<JsonElement>()), Times.Never);
    }

    [Fact]
    public async Task Post_PreviouslyUnusedEventType_IsAcceptedWithNoEndpointChange()
    {
        var request = new EventSubmissionRequest
        {
            Type = "corrections-review-placeholder",
            Payload = JToken.Parse("{\"note\":\"a future event type this endpoint has never seen before\"}")
        };

        var result = await _controller.Post(request);

        var created = Assert.IsType<CreatedResult>(result);
        Assert.Equal(201, created.StatusCode);
        _mockSink.Verify(s => s.TrackAsync("corrections-review-placeholder", "client", It.IsAny<JsonElement>()), Times.Once);
    }

    [Theory]
    [InlineData("has space")]
    [InlineData("UPPER")]
    [InlineData("new\nline")]
    [InlineData("")]
    public async Task Post_MalformedType_Returns400AndDoesNotSend(string type)
    {
        var request = new EventSubmissionRequest { Type = type, Payload = JToken.Parse("{}") };

        var result = await _controller.Post(request);

        Assert.Equal(400, ((ObjectResult)result).StatusCode);
        _mockSink.Verify(s => s.TrackAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<JsonElement>()), Times.Never);
    }

    [Fact]
    public async Task Post_OversizedPayload_Returns413AndDoesNotSend()
    {
        var request = new EventSubmissionRequest
        {
            Type = "client-error",
            Payload = JToken.FromObject(new { message = new string('x', EventsController.MaxPayloadChars + 1) })
        };

        var result = await _controller.Post(request);

        Assert.Equal(413, ((ObjectResult)result).StatusCode);
        _mockSink.Verify(s => s.TrackAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<JsonElement>()), Times.Never);
    }

    // Spec 033 (D-3): Categorisation outcomes are data, not errors.

    private (EventsController Controller, Mock<ICategorisationQualityRepository> Store) WithStore()
    {
        var store = new Mock<ICategorisationQualityRepository>();
        return (new EventsController(_mockSink.Object, store.Object, new CategorisationQualityOptions { OutcomeRetentionDays = 30 }), store);
    }

    [Fact]
    public async Task Post_CategorisationOutcome_IsStoredAndNeverReachesTheErrorSinks()
    {
        var (controller, store) = WithStore();
        StoredOutcome? stored = null;
        store.Setup(s => s.AddOutcomeAsync(It.IsAny<StoredOutcome>())).Callback<StoredOutcome>(o => stored = o);

        var result = await controller.Post(new EventSubmissionRequest
        {
            Type = "categorisation-outcome",
            Payload = JToken.Parse(CategorisationRecordValidatorTests.Outcome().ToJsonString()),
        });

        Assert.Equal(201, Assert.IsType<CreatedResult>(result).StatusCode);
        Assert.Equal("dairy", stored!.Data.SuggestedKey);
        Assert.Equal(stored.ReceivedAt.AddDays(30).ToUnixTimeSeconds(), stored.ExpiresAtEpoch);
        _mockSink.Verify(s => s.TrackAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<JsonElement>()), Times.Never);
    }

    [Fact]
    public async Task Post_InvalidCategorisationOutcome_Returns400AndStoresNothing()
    {
        var (controller, store) = WithStore();

        var result = await controller.Post(new EventSubmissionRequest
        {
            Type = "categorisation-outcome",
            Payload = JToken.Parse("{\"schema\":1,\"name\":\"milk\"}"),
        });

        Assert.Equal(400, ((ObjectResult)result).StatusCode);
        store.Verify(s => s.AddOutcomeAsync(It.IsAny<StoredOutcome>()), Times.Never);
        _mockSink.Verify(s => s.TrackAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<JsonElement>()), Times.Never);
    }

    [Fact]
    public async Task Post_OtherTypes_StillGoOnlyToTheSink()
    {
        var (controller, store) = WithStore();

        await controller.Post(new EventSubmissionRequest { Type = "client-error", Payload = JToken.Parse("{}") });

        _mockSink.Verify(s => s.TrackAsync("client-error", "client", It.IsAny<JsonElement>()), Times.Once);
        store.VerifyNoOtherCalls();
    }
}
