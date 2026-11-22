<#
.SYNOPSIS
  Reads the last N hours of error logs + capacity metrics for one environment and writes a
  grouped JSON report. Read-only: it only calls `aws logs/cloudwatch/lambda get-*`.

.EXAMPLE
  ./deploy/monitoring/scan-errors.ps1 -Env dev -Hours 24 -OutFile $env:TEMP\error-scan-dev.json

.NOTES
  Reading prod is allowed (CLAUDE.md: reading prod is fine); nothing here writes to AWS.
  Needs AWS credentials with logs:FilterLogEvents, cloudwatch:GetMetricStatistics/DescribeAlarms,
  lambda:GetAccountSettings.
#>
param(
  [ValidateSet('dev', 'prod')][string]$Env = 'dev',
  [int]$Hours = 24,
  [string]$Region = 'eu-west-1',
  [Parameter(Mandatory)][string]$OutFile
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'ErrorScan.psm1') -Force

function Invoke-Aws {
  $out = & aws @args --region $Region --output json 2>&1
  if ($LASTEXITCODE -ne 0) { throw "aws $($args -join ' ') failed: $out" }
  $out | Out-String | ConvertFrom-Json
}

$now = [DateTimeOffset]::UtcNow
$startMs = $now.AddHours(-$Hours).ToUnixTimeMilliseconds()
$startIso = $now.AddHours(-$Hours).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ')
$endIso = $now.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ')
$apiFn = "lambda-foodmgr-api-$Env-euw1"
$alexaFn = "lambda-foodmgr-alexa-$Env-euw1"

# The filter pattern contains double quotes, which Windows PowerShell 5.1 strips when passing
# arguments to native programs (it silently matched nothing). Pass it as a file:// parameter.
$patternFile = Join-Path ([IO.Path]::GetTempPath()) "error-scan-pattern-$PID.txt"
[IO.File]::WriteAllText($patternFile, '"logged-event"')
$patternArg = 'file://' + $patternFile.Replace('\', '/')

# 1. Logged events (server exceptions + client reports) from both Lambdas.
$events = New-Object System.Collections.Generic.List[object]
foreach ($fn in $apiFn, $alexaFn) {
  $res = Invoke-Aws logs filter-log-events --log-group-name "/aws/lambda/$fn" --start-time $startMs --filter-pattern $patternArg
  foreach ($ev in @($res.events)) {
    $parsed = ConvertFrom-LoggedEventMessage -Message $ev.message -Timestamp $ev.timestamp
    if ($parsed) { $events.Add($parsed) }
  }
}
Remove-Item $patternFile -Force -ErrorAction SilentlyContinue
$groups = @(Group-ErrorEvents -Events $events.ToArray())

# 2. Capacity: Lambda throttles and API Gateway 5xx (these never show up as logged events).
function Get-MetricSum($namespace, $metric, $dimName, $dimValue) {
  $r = Invoke-Aws cloudwatch get-metric-statistics --namespace $namespace --metric-name $metric `
    --dimensions "Name=$dimName,Value=$dimValue" --start-time $startIso --end-time $endIso --period 3600 --statistics Sum
  $sum = 0.0
  foreach ($d in @($r.Datapoints)) { $sum += [double]$d.Sum }
  $sum
}

$apiId = (Invoke-Aws cloudwatch describe-alarms --alarm-names "cw-alarm-foodmgr-apigw-5xx-$Env").MetricAlarms[0].Dimensions |
  Where-Object { $_.Name -eq 'ApiId' } | ForEach-Object { $_.Value }
$limit = (Invoke-Aws lambda get-account-settings).AccountLimit.UnreservedConcurrentExecutions

$metrics = @{
  'api.Throttles'   = Get-MetricSum 'AWS/Lambda' 'Throttles' 'FunctionName' $apiFn
  'alexa.Throttles' = Get-MetricSum 'AWS/Lambda' 'Throttles' 'FunctionName' $alexaFn
  'apigw.5xx'       = if ($apiId) { Get-MetricSum 'AWS/ApiGateway' '5xx' 'ApiId' $apiId } else { 0 }
}
$capacity = @(Get-CapacityFindings -Metrics $metrics -ConcurrencyLimit $limit)

$report = [ordered]@{
  env         = $Env
  hours       = $Hours
  generatedAt = $now.UtcDateTime.ToString('o')
  eventCount  = $events.Count
  metrics     = $metrics
  capacity    = $capacity
  groups      = @($groups | ForEach-Object { $_ | Select-Object *, @{ n = 'AppVersionList'; e = { @($_.AppVersions) } } -ExcludeProperty AppVersions })
}
$report | ConvertTo-Json -Depth 6 | Set-Content -Path $OutFile -Encoding UTF8

Write-Host "[$Env] last ${Hours}h: $($events.Count) logged events in $($groups.Count) group(s); $($capacity.Count) capacity finding(s)."
foreach ($c in $capacity) { Write-Host "  CAPACITY  $($c.Title)" }
foreach ($g in $groups) { Write-Host ("  {0,-6} x{1,-4} {2}  [{3}]" -f $g.Origin, $g.Count, $g.Title, $g.Id) }
Write-Host "Report: $OutFile"
