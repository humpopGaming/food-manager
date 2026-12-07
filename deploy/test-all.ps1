<#
.SYNOPSIS
  Runs every automated test locally: the same checks the "Tests" workflow runs.

.DESCRIPTION
    1. dotnet test FoodManager.slnx   (the script starts dynamodb-local in Docker, starting
                                       Docker Desktop first if needed, for the contract tests)
    2. flutter analyze --no-fatal-infos
    3. flutter test
    4. Pester and Python tests for the deploy scripts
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

Write-Step "Play release script tests (Python)"
python -m unittest discover -s (Join-Path $repoRoot "deploy/play")
if ($LASTEXITCODE -ne 0) { Write-Error "Play release script tests failed."; exit 1 }

Write-Host "`nAll tests passed." -ForegroundColor Green
