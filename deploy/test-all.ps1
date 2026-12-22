<#
.SYNOPSIS
  Runs every automated test locally: the same checks the "Tests" workflow runs.

.DESCRIPTION
    1. dotnet test FoodManager.slnx   (the script starts dynamodb-local in Docker, starting
                                       Docker Desktop first if needed, for the contract tests)
    2. flutter analyze --no-fatal-infos
    3. flutter test
    4. Pester and Python tests for the deploy scripts (the script runs this checkout's API on a
       free local port for the categorisation report test, and stops it afterwards)
  Release builds are made only by the "Deploy to Dev" / "Promote to Prod" workflows.
  The integration_test/ emulator suites are separate: see
  src/FoodManager.Flutter/integration_test/README.md.

.EXAMPLE
  ./deploy/test-all.ps1
#>

$ErrorActionPreference = "Continue"
$repoRoot = Split-Path $PSScriptRoot -Parent
$flutterProject = Join-Path $repoRoot "src\FoodManager.Flutter"

function Write-Step($text) { Write-Host "`n=== $text ===" -ForegroundColor Cyan }

function Test-DynamoDbLocal {
    try { Invoke-WebRequest -Uri "http://localhost:8000" -UseBasicParsing -TimeoutSec 3 | Out-Null; return $true }
    catch { return $null -ne $_.Exception.Response }  # any HTTP answer (even 400) means it is listening
}

# The DynamoDb*ContractTests need DynamoDB Local on :8000. Start it here so a missing local
# dependency is never a reason for tests to fail or be skipped.
function Start-DynamoDbLocal {
    if (Test-DynamoDbLocal) { return }
    Write-Step "Starting DynamoDB Local (docker)"
    docker info *> $null
    if ($LASTEXITCODE -ne 0) {
        $desktop = "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe"
        if (-not (Test-Path $desktop)) { Write-Error "Docker is not installed; DynamoDB Local is needed for the .NET tests."; exit 1 }
        Write-Host "Starting Docker Desktop..." -ForegroundColor Cyan
        Start-Process $desktop
        for ($i = 0; $i -lt 36; $i++) {
            Start-Sleep 5
            docker info *> $null
            if ($LASTEXITCODE -eq 0) { break }
        }
        if ($LASTEXITCODE -ne 0) { Write-Error "Docker did not start in 3 minutes."; exit 1 }
    }
    $name = "foodmanager-dynamodb-local"
    if (docker ps -a --filter "name=^$name$" --format "{{.Names}}") { docker start $name | Out-Null }
    else { docker run -d --name $name -p 8000:8000 amazon/dynamodb-local | Out-Null }
    for ($i = 0; $i -lt 20 -and -not (Test-DynamoDbLocal); $i++) { Start-Sleep 1 }
    if (-not (Test-DynamoDbLocal)) { Write-Error "DynamoDB Local did not start on port 8000."; exit 1 }
}

Start-DynamoDbLocal
$env:DYNAMODB_LOCAL_URL = "http://localhost:8000"

Write-Step ".NET tests (FoodManager.slnx)"
dotnet test (Join-Path $repoRoot "FoodManager.slnx")
if ($LASTEXITCODE -ne 0) { Write-Error ".NET tests failed."; exit 1 }

Push-Location $flutterProject
try {
    Write-Step "Flutter analyze"
    flutter analyze --no-fatal-infos
    if ($LASTEXITCODE -ne 0) { Write-Error "flutter analyze found warnings or errors."; exit 1 }

    Write-Step "Flutter tests"
    flutter test
    if ($LASTEXITCODE -ne 0) { Write-Error "Flutter tests failed."; exit 1 }
}
finally {
    Pop-Location
}

Write-Step "Error-scan tests (Pester)"
$pester = Invoke-Pester (Join-Path $repoRoot "deploy/monitoring/ErrorScan.Tests.ps1") -PassThru -Quiet
if ($pester.FailedCount -gt 0) { Write-Error "Error-scan tests failed."; exit 1 }

Write-Step "Categorisation report tests (Pester, against a local API)"
# The report's local-server case needs this checkout's API: run it here, on a free port with a
# throwaway data folder, and stop it again. A missing local dependency is never a reason to skip.
function Test-CategorisationReport {
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $listener.Start(); $port = $listener.LocalEndpoint.Port; $listener.Stop()
    $data = Join-Path ([IO.Path]::GetTempPath()) "foodmgr-report-api-$PID"
    New-Item -ItemType Directory -Force $data | Out-Null
    $projectDir = Join-Path $repoRoot "src\FoodManager.Api"
    $saved = $env:ASPNETCORE_ENVIRONMENT, $env:ASPNETCORE_URLS, $env:DataStore__BasePath
    $env:ASPNETCORE_ENVIRONMENT = "Development"
    $env:ASPNETCORE_URLS = "http://localhost:$port"
    $env:DataStore__BasePath = $data
    $env:CATQUALITY_API_BASE_URL = "http://localhost:$port"
    $api = $null
    try {
        $api = Start-Process dotnet -ArgumentList "`"$projectDir\bin\Debug\net10.0\FoodManager.Api.dll`"" `
            -WorkingDirectory $projectDir -PassThru -WindowStyle Hidden
        for ($i = 0; $i -lt 60; $i++) {
            try { Invoke-WebRequest "http://localhost:$port/dev/categorisation/export?days=1" -UseBasicParsing -TimeoutSec 2 | Out-Null; break }
            catch { Start-Sleep 1 }
        }
        return (Invoke-Pester (Join-Path $repoRoot "deploy/monitoring/CategorisationReport.Tests.ps1") -PassThru -Quiet).FailedCount
    }
    finally {
        if ($api -and -not $api.HasExited) { Stop-Process -Id $api.Id -Force -Confirm:$false; $api.WaitForExit() }
        $env:ASPNETCORE_ENVIRONMENT, $env:ASPNETCORE_URLS, $env:DataStore__BasePath = $saved
        Remove-Item Env:\CATQUALITY_API_BASE_URL
        Remove-Item $data -Recurse -Force -ErrorAction SilentlyContinue
    }
}
if ((Test-CategorisationReport) -gt 0) { Write-Error "Categorisation report tests failed."; exit 1 }

Write-Step "Play release script tests (Python)"
python -m unittest discover -s (Join-Path $repoRoot "deploy/play")
if ($LASTEXITCODE -ne 0) { Write-Error "Play release script tests failed."; exit 1 }

Write-Host "`nAll tests passed." -ForegroundColor Green
