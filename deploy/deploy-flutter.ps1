param(
    # Overrides api_config.dart's default (https://10.0.2.2:5001, the emulator's
    # alias for a *local* `dotnet run` API server on this machine) so a debug
    # build instead talks to a real deployed API, e.g. for testing Alexa/Google
    # account linking against production:
    #   ./deploy/deploy-flutter.ps1 -ApiBaseUrl https://app-foodmanager-prod-42pt3vaj7pm3u.azurewebsites.net
    [string]$ApiBaseUrl
)

$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$repoRoot = Split-Path $PSScriptRoot -Parent
$flutterProject = Join-Path $repoRoot "src\FoodManager.Flutter"
$apk = "$flutterProject\build\app\outputs\flutter-apk\app-debug.apk"
$packageId = "com.humpopgaming.foodmanager"

# Build
Write-Host "Building app..." -ForegroundColor Cyan
Push-Location $flutterProject
if ($ApiBaseUrl) {
    flutter build apk --debug --dart-define="API_BASE_URL=$ApiBaseUrl"
} else {
    flutter build apk --debug
}
$buildExitCode = $LASTEXITCODE
Pop-Location
if ($buildExitCode -ne 0) { Write-Error "Build failed."; exit 1 }

# Install
Write-Host "Installing..." -ForegroundColor Cyan
& $adb install -r $apk
if ($LASTEXITCODE -ne 0) { Write-Error "Install failed."; exit 1 }

# Launch
Write-Host "Launching app..." -ForegroundColor Cyan
& $adb shell monkey -p $packageId 1

Write-Host "Done - app should be open on the emulator." -ForegroundColor Green
