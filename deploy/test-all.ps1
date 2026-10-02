<#
.SYNOPSIS
  Runs every automated test locally: the same checks the "Tests" workflow runs.

.DESCRIPTION
    1. dotnet test FoodManager.slnx   (needs dynamodb-local for the contract tests:
                                       docker run -d -p 8000:8000 amazon/dynamodb-local
                                       and DYNAMODB_LOCAL_URL=http://localhost:8000)
    2. flutter analyze --no-fatal-infos
    3. flutter test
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

Write-Host "`nAll tests passed." -ForegroundColor Green
