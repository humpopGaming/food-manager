param(
    # The API this debug build talks to, baked in via --dart-define. Required, no
    # default (same as deploy-all.ps1): the caller names the target every time.
    #   phone (dev API):  ./deploy/deploy-flutter.ps1 -ApiBaseUrl https://1x1afs3tg3.execute-api.eu-west-1.amazonaws.com
    #   emulator (local): ./deploy/run.ps1  (passes https://10.0.2.2:5001 itself)
    [Parameter(Mandatory)][string]$ApiBaseUrl
)

$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"

$repoRoot = Split-Path $PSScriptRoot -Parent
$flutterProject = Join-Path $repoRoot "src\FoodManager.Flutter"
$apk = "$flutterProject\build\app\outputs\flutter-apk\app-debug.apk"
$packageId = "com.humpopgaming.foodmanager"

# Build
Write-Host "Building app..." -ForegroundColor Cyan
Push-Location $flutterProject
flutter build apk --debug --dart-define="API_BASE_URL=$ApiBaseUrl"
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
