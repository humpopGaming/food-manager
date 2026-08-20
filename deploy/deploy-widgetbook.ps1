$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$repoRoot = Split-Path $PSScriptRoot -Parent
$flutterProject = Join-Path $repoRoot "src\FoodManager.Flutter"
$apk = "$flutterProject\build\app\outputs\flutter-apk\app-debug.apk"
$packageId = "com.humpopgaming.foodmanager"

Write-Host "Building Widgetbook viewer..." -ForegroundColor Cyan
Push-Location $flutterProject
flutter build apk --debug -t lib/widgetbook_main.dart
$buildExitCode = $LASTEXITCODE
Pop-Location
if ($buildExitCode -ne 0) { Write-Error "Build failed."; exit 1 }

Write-Host "Installing..." -ForegroundColor Cyan
& $adb install -r $apk
if ($LASTEXITCODE -ne 0) { Write-Error "Install failed."; exit 1 }

Write-Host "Launching viewer..." -ForegroundColor Cyan
& $adb shell monkey -p $packageId 1

Write-Host "Done - Widgetbook viewer should be open on the emulator." -ForegroundColor Green
