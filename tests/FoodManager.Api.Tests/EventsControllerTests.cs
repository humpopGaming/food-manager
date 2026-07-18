using System.Text.Json;
using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;
using Moq;
using Newtonsoft.Json.Linq;
using Xunit;

namespace FoodManager.Api.Tests;

public class EventsControllerTests
{
    private readonly Mock<IEventRepository> _mockRepository;
    private readonly EventsController _controller;

    public EventsControllerTests()
    {
        _mockRepository = new Mock<IEventRepository>();
        _controller = new EventsController(_mockRepository.Object);
    }

    [Fact]
    public async Task Post_ValidTypeAndPayload_PersistsAndReturns201WithId()
    {
        var expectedId = Guid.NewGuid();
        _mockRepository
            .Setup(r => r.AppendAsync("client-error", "client", It.IsAny<JsonElement>()))
            .ReturnsAsync(new LoggedEvent { Id = expectedId, Type = "client-error", Source = "client", OccurredAt = DateTimeOffset.UtcNow, Payload = default });

        var request = new EventSubmissionRequest
        {
            Type = "client-error",
            Payload = JToken.Parse("{\"message\":\"boom\"}")
        };

        var result = await _controller.Post(request);

        var created = Assert.IsType<CreatedResult>(result);
        Assert.Equal(201, created.StatusCode);
        _mockRepository.Verify(r => r.AppendAsync("client-error", "client", It.IsAny<JsonElement>()), Times.Once);
    }

    [Fact]
    public async Task Post_MissingType_Returns400AndDoesNotPersist()
    {
        var request = new EventSubmissionRequest { Type = null, Payload = JToken.Parse("{}") };

        var result = await _controller.Post(request);

        Assert.IsType<ObjectResult>(result);
        Assert.Equal(400, ((ObjectResult)result).StatusCode);
        _mockRepository.Verify(r => r.AppendAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<JsonElement>()), Times.Never);
    }

    [Fact]
    public async Task Post_MissingPayload_Returns400AndDoesNotPersist()
    {
        var request = new EventSubmissionRequest { Type = "client-error", Payload = null };

        var result = await _controller.Post(request);

        Assert.IsType<ObjectResult>(result);
        Assert.Equal(400, ((ObjectResult)result).StatusCode);
        _mockRepository.Verify(r => r.AppendAsync(It.IsAny<string>(), It.IsAny<string>(), It.IsAny<JsonElement>()), Times.Never);
    }

    [Fact]
    public async Task Post_PreviouslyUnusedEventType_IsAcceptedWithNoEndpointChange()
    {
        var expectedId = Guid.NewGuid();
        _mockRepository
            .Setup(r => r.AppendAsync("corrections-review-placeholder", "client", It.IsAny<JsonElement>()))
            .ReturnsAsync(new LoggedEvent
            {
                Id = expectedId,
                Type = "corrections-review-placeholder",
                Source = "client",
                OccurredAt = DateTimeOffset.UtcNow,
                Payload = default
            });

        var request = new EventSubmissionRequest
        {
            Type = "corrections-review-placeholder",
            Payload = JToken.Parse("{\"note\":\"a future event type this endpoint has never seen before\"}")
        };

        var result = await _controller.Post(request);

        var created = Assert.IsType<CreatedResult>(result);
        Assert.Equal(201, created.StatusCode);
        _mockRepository.Verify(r => r.AppendAsync("corrections-review-placeholder", "client", It.IsAny<JsonElement>()), Times.Once);
    }
}
