<#
.SYNOPSIS
  Runs all tests and, on success, builds the signed Flutter release AAB.

.DESCRIPTION
  Since the spec 013 AWS migration, the server side deploys via
  .github/workflows/deploy-aws.yml (OIDC) or deploy/aws/deploy-code.ps1 - not from here.
  This script now just gates a release build on a green test run:
    1. dotnet test FoodManager.slnx          (API/Shared test suite)
    2. flutter test                          (Flutter app test suite)
    3. flutter build appbundle --release     (signed AAB, if android/key.properties exists)
  The Play Store upload is done by the release-flutter.yml pipeline on a v* tag, or
  manually via the Play Console.

.PARAMETER SkipFlutterBuild
  Skip step 3.

.PARAMETER ApiBaseUrl
  API base URL baked into the release build. Defaults to $env:API_BASE_URL, then the
  AWS prod API Gateway. Must match .github/workflows/release-flutter.yml.

.EXAMPLE
  ./deploy/deploy-all.ps1
#>

[CmdletBinding()]
param(
    [switch]$SkipFlutterBuild,
    [string]$ApiBaseUrl
)

$ErrorActionPreference = "Continue"
$repoRoot = Split-Path $PSScriptRoot -Parent
$flutterProject = Join-Path $repoRoot "src\FoodManager.Flutter"
if (-not $ApiBaseUrl) { $ApiBaseUrl = $env:API_BASE_URL }
if (-not $ApiBaseUrl -and -not $SkipFlutterBuild) {
    throw "No API base URL. Pass -ApiBaseUrl or set API_BASE_URL explicitly (no prod default — a release build must name its target)."
}

function Write-Step($text) { Write-Host "`n=== $text ===" -ForegroundColor Cyan }

Write-Step ".NET tests (FoodManager.slnx)"
dotnet test (Join-Path $repoRoot "FoodManager.slnx")
if ($LASTEXITCODE -ne 0) { Write-Error ".NET tests failed. Aborting."; exit 1 }

Write-Step "Flutter tests"
Push-Location $flutterProject
flutter test
$flutterTestExitCode = $LASTEXITCODE
Pop-Location
if ($flutterTestExitCode -ne 0) { Write-Error "Flutter tests failed. Aborting."; exit 1 }

Write-Host "`nAll tests passed." -ForegroundColor Green

if ($SkipFlutterBuild) {
    Write-Step "Flutter release build (skipped: -SkipFlutterBuild)"
}
else {
    Write-Step "Building Flutter release AAB (API_BASE_URL=$ApiBaseUrl)"
    $keyPropertiesPath = Join-Path $flutterProject "android\key.properties"
    if (-not (Test-Path $keyPropertiesPath)) {
        Write-Host "  android/key.properties not found - build will fall back to debug signing," -ForegroundColor Yellow
        Write-Host "  which the Play Store will reject as an update. See that file's setup notes." -ForegroundColor Yellow
    }

    Push-Location $flutterProject
    flutter build appbundle --release --dart-define="API_BASE_URL=$ApiBaseUrl"
    $flutterBuildExitCode = $LASTEXITCODE
    Pop-Location
    if ($flutterBuildExitCode -ne 0) { Write-Error "Flutter release build failed."; exit 1 }

    $aabPath = Join-Path $flutterProject "build\app\outputs\bundle\release\app-release.aab"
    Write-Host "`nRelease AAB: $aabPath" -ForegroundColor Green
    Write-Host "Upload via the Play Console, or push a matching v* tag to run release-flutter.yml." -ForegroundColor Yellow
}

Write-Host "`nDone." -ForegroundColor Green
