<#
.SYNOPSIS
  Runs all tests, and on success deploys FoodManager.Api to Azure and builds the signed
  Flutter release AAB for upload to the Play Store.

.DESCRIPTION
  Orchestrates the existing per-target scripts rather than duplicating their logic:
    1. dotnet test FoodManager.slnx          (API/Shared test suite)
    2. flutter test                          (Flutter app test suite)
    3. ./deploy/deploy-api.ps1               (Azure infra + API deploy)
    4. flutter build appbundle --release     (signed AAB, if android/key.properties exists)
  Any test failure stops the script before anything is deployed. The Play Store upload
  itself stays manual (Play Console) — this script only produces the AAB.

.PARAMETER SkipApiDeploy
  Skip step 3 (Azure deploy) — useful when only the Flutter release build is needed.

.PARAMETER SkipFlutterBuild
  Skip step 4 (Flutter release AAB build) — useful when only the API deploy is needed.

.PARAMETER SkipAppSettings
  Passed through to deploy-api.ps1 — don't interactively prompt for OAuth secrets that
  aren't already resolvable from an env var or the already-deployed value.

.EXAMPLE
  ./deploy/deploy-all.ps1
  Runs all tests, then deploys the API and builds the release AAB.

.EXAMPLE
  ./deploy/deploy-all.ps1 -SkipApiDeploy
  Runs all tests, then only builds the release AAB (no Azure deploy).
#>

[CmdletBinding()]
param(
    [switch]$SkipApiDeploy,
    [switch]$SkipFlutterBuild,
    [switch]$SkipAppSettings
)

$ErrorActionPreference = "Continue"
$repoRoot = Split-Path $PSScriptRoot -Parent
$flutterProject = Join-Path $repoRoot "src\FoodManager.Flutter"

function Write-Step($text) { Write-Host "`n=== $text ===" -ForegroundColor Cyan }

# ── Tests ──────────────────────────────────────────────────────────────────────

Write-Step ".NET tests (FoodManager.slnx)"
dotnet test (Join-Path $repoRoot "FoodManager.slnx")
if ($LASTEXITCODE -ne 0) { Write-Error ".NET tests failed. Aborting before any deploy."; exit 1 }

Write-Step "Flutter tests"
Push-Location $flutterProject
flutter test
$flutterTestExitCode = $LASTEXITCODE
Pop-Location
if ($flutterTestExitCode -ne 0) { Write-Error "Flutter tests failed. Aborting before any deploy."; exit 1 }

Write-Host "`nAll tests passed." -ForegroundColor Green

# ── Deploy: API ────────────────────────────────────────────────────────────────

if ($SkipApiDeploy) {
    Write-Step "API deploy (skipped: -SkipApiDeploy)"
} else {
    Write-Step "Deploying FoodManager.Api to Azure"
    $apiDeployArgs = @()
    if ($SkipAppSettings) { $apiDeployArgs += "-SkipAppSettings" }
    & (Join-Path $PSScriptRoot "deploy-api.ps1") @apiDeployArgs
    if ($LASTEXITCODE -ne 0) { Write-Error "API deploy failed."; exit 1 }
}

# ── Build: Flutter release AAB ───────────────────────────────────────────────────

if ($SkipFlutterBuild) {
    Write-Step "Flutter release build (skipped: -SkipFlutterBuild)"
} else {
    Write-Step "Building Flutter release AAB"
    $keyPropertiesPath = Join-Path $flutterProject "android\key.properties"
    if (-not (Test-Path $keyPropertiesPath)) {
        Write-Host "  android/key.properties not found — build will fall back to debug signing," -ForegroundColor Yellow
        Write-Host "  which the Play Store will reject as an update. See that file's setup notes." -ForegroundColor Yellow
    }

    Push-Location $flutterProject
    # Must match .github/workflows/release-flutter.yml — without this the AAB ships
    # pointing at api_config.dart's dev default (https://10.0.2.2:5001) and every
    # server call (Alexa connect, household sync) fails on a real device.
    $apiBaseUrl = if ($env:API_BASE_URL) { $env:API_BASE_URL } else { 'https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com' }
    flutter build appbundle --release --dart-define="API_BASE_URL=$apiBaseUrl"
    $flutterBuildExitCode = $LASTEXITCODE
    Pop-Location
    if ($flutterBuildExitCode -ne 0) { Write-Error "Flutter release build failed."; exit 1 }

    $aabPath = Join-Path $flutterProject "build\app\outputs\bundle\release\app-release.aab"
    Write-Host "`nRelease AAB: $aabPath" -ForegroundColor Green
    Write-Host "Upload it manually via the Play Console (Play Store publishing isn't automated)." -ForegroundColor Yellow
}

Write-Host "`nDone." -ForegroundColor Green
