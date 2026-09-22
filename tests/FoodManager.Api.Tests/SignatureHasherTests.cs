using System.Text.Json;
using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class SignatureHasherTests
{
    [Fact]
    public void Compute_SameTypeAndFrames_ProducesSameHash()
    {
        var stack = "at Foo.Bar()\nat Baz.Qux()";
        Assert.Equal(SignatureHasher.Compute("System.Exception", stack), SignatureHasher.Compute("System.Exception", stack));
    }

    [Fact]
    public void Compute_SameFramesDifferentLineNumbers_ProducesSameHash()
    {
        var a = "at Foo.Bar() in /app/src/Foo.cs:42";
        var b = "at Foo.Bar() in /app/src/Foo.cs:99";
        Assert.Equal(SignatureHasher.Compute("System.Exception", a), SignatureHasher.Compute("System.Exception", b));
    }

    [Fact]
    public void Compute_DifferentExceptionType_ProducesDifferentHash()
    {
        var stack = "at Foo.Bar()";
        Assert.NotEqual(SignatureHasher.Compute("System.Exception", stack), SignatureHasher.Compute("System.ArgumentException", stack));
    }

    [Fact]
    public void Compute_DifferentFrames_ProducesDifferentHash()
    {
        Assert.NotEqual(
            SignatureHasher.Compute("System.Exception", "at Foo.Bar()"),
            SignatureHasher.Compute("System.Exception", "at Other.Method()"));
    }

    [Fact]
    public void Compute_MissingOrMalformedStackTrace_DoesNotThrow()
    {
        var withEmpty = SignatureHasher.Compute("System.Exception", string.Empty);
        var withNullish = SignatureHasher.Compute("System.Exception", "   ");
        Assert.False(string.IsNullOrEmpty(withEmpty));
        Assert.False(string.IsNullOrEmpty(withNullish));
    }

    [Fact]
    public void ComputeFromPayload_AcceptsServerFieldNames()
    {
        var payload = JsonSerializer.SerializeToElement(new { exceptionType = "System.Exception", stackTrace = "at Foo.Bar()" });
        var hash = SignatureHasher.ComputeFromPayload(payload);
        Assert.Equal(SignatureHasher.Compute("System.Exception", "at Foo.Bar()"), hash);
    }

    [Fact]
    public void ComputeFromPayload_AcceptsClientFieldNames()
    {
        // error_reporting_service.dart's captureError payload uses "errorType", not "exceptionType".
        var payload = JsonSerializer.SerializeToElement(new { errorType = "StateError", stackTrace = "at Foo.Bar()" });
        var hash = SignatureHasher.ComputeFromPayload(payload);
        Assert.Equal(SignatureHasher.Compute("StateError", "at Foo.Bar()"), hash);
    }

    [Fact]
    public void NormaliseTopFrames_LimitsToFiveFrames()
    {
        var stack = string.Join('\n', Enumerable.Range(1, 10).Select(i => $"at Method{i}()"));
        var normalised = SignatureHasher.NormaliseTopFrames(stack);
        Assert.Equal(5, normalised.Split('\n', StringSplitOptions.RemoveEmptyEntries).Length);
    }
}
