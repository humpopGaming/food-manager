using Amazon.CloudWatch;
using Amazon.CloudWatch.Model;
using Amazon.Lambda.Core;

[assembly: LambdaSerializer(typeof(Amazon.Lambda.Serialization.SystemTextJson.DefaultLambdaJsonSerializer))]

namespace FoodManager.SmokeTest;

/// <summary>EventBridge-scheduled post-deploy verification (design doc §9, spec 013 US3) — the
/// capability that doesn't exist today (CLAUDE.md: nothing checks a deploy worked). Runs every
/// 15 minutes (infra/monitoring.tf) and publishes a CloudWatch custom metric that
/// <c>cw-alarm-foodmgr-smoke-errors-*</c> watches; a Lambda exception here (unhandled) also
/// surfaces on the Lambda's own built-in <c>Errors</c> metric, which the same alarm covers.
///
/// <para><b>Voice-flow check (design doc §9's `ask smapi simulate-skill` requirement) is
/// intentionally NOT implemented here yet</b> — SMAPI calls need a Login-with-Amazon refresh
/// token (stored in Secrets Manager, not yet provisioned) and are a genuinely separate piece of
/// work from the HTTP health/data checks below. Implementing it with a stub that always reports
/// success would be worse than not having it — flagging honestly rather than faking coverage.
/// Tracked as a required follow-up before this smoke test can be considered complete for FR-005's
/// "voice-assistant flow" half.</para></summary>
public class Function
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(10) };
    private readonly IAmazonCloudWatch _cloudWatch = new AmazonCloudWatchClient();

    public async Task FunctionHandler(object scheduledEvent, ILambdaContext context)
    {
        var apiBaseUrl = Environment.GetEnvironmentVariable("API_BASE_URL")
            ?? throw new InvalidOperationException("API_BASE_URL is not configured.");

        var healthOk = await CheckHealthEndpointAsync(apiBaseUrl, context);
        var dataOk = await CheckSyntheticHouseholdReadAsync(apiBaseUrl, context);

        await PublishMetricAsync("SmokeTestSuccess", healthOk && dataOk ? 1 : 0);

        if (!healthOk || !dataOk)
        {
            // Unhandled exception -> Lambda's own Errors metric increments too, which
            // cw-alarm-foodmgr-api-errors-* / smoke-errors-* already alarm on.
            throw new InvalidOperationException(
                $"Smoke test failed: health={healthOk}, syntheticHouseholdRead={dataOk}");
        }
    }

    private static async Task<bool> CheckHealthEndpointAsync(string apiBaseUrl, ILambdaContext context)
    {
        try
        {
            var response = await Http.GetAsync($"{apiBaseUrl.TrimEnd('/')}/health");
            return response.IsSuccessStatusCode;
        }
        catch (Exception ex)
        {
            context.Logger.LogError($"Health check failed: {ex}");
            return false;
        }
    }

    private static async Task<bool> CheckSyntheticHouseholdReadAsync(string apiBaseUrl, ILambdaContext context)
    {
        // A dedicated synthetic test household (design doc T6/T44) — created once out of band
        // (never a real user's data) and referenced here by id via environment variable, so this
        // exercises a real DynamoDB read through the full API Gateway -> Lambda -> DynamoDB path,
        // not just the Lambda's own liveness.
        var syntheticHouseholdId = Environment.GetEnvironmentVariable("SYNTHETIC_HOUSEHOLD_ID");
        if (string.IsNullOrWhiteSpace(syntheticHouseholdId))
        {
            context.Logger.LogWarning(
                "SYNTHETIC_HOUSEHOLD_ID not configured — skipping the data-path check " +
                "(health-endpoint-only smoke test). Provision a synthetic household and set " +
                "this variable to close the gap (tasks.md T44).");
            return true; // don't fail the whole smoke test over an unprovisioned synthetic fixture
        }

        try
        {
            var response = await Http.GetAsync($"{apiBaseUrl.TrimEnd('/')}/households/{syntheticHouseholdId}/items");
            return response.IsSuccessStatusCode;
        }
        catch (Exception ex)
        {
            context.Logger.LogError($"Synthetic household read failed: {ex}");
            return false;
        }
    }

    private async Task PublishMetricAsync(string metricName, double value)
    {
        await _cloudWatch.PutMetricDataAsync(new PutMetricDataRequest
        {
            Namespace = "FoodManager/SmokeTest",
            MetricData =
            [
                new MetricDatum { MetricName = metricName, Value = value, Timestamp = DateTime.UtcNow },
            ],
        });
    }
}
