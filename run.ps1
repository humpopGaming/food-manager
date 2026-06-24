$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$emulator = "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe"
$apk = "src\FoodManager.Mobile\bin\Debug\net10.0-android\com.foodmanager.mobile-Signed.apk"

# Kill any stuck adb/emulator processes
Write-Host "Cleaning up old processes..." -ForegroundColor Cyan
Get-Process -Name "qemu-system-x86_64", "emulator" -ErrorAction SilentlyContinue | Stop-Process -Force
& $adb kill-server | Out-Null
Start-Sleep 2
& $adb start-server | Out-Null

# Start emulator
Write-Host "Starting emulator..." -ForegroundColor Cyan
Start-Process $emulator -ArgumentList "-avd FoodManager_API35 -no-snapshot-load -wipe-data"

# Wait for boot
Write-Host "Waiting for emulator to boot (this takes 1-2 minutes)..." -ForegroundColor Cyan
$booted = $false
for ($i = 0; $i -lt 36; $i++) {
    Start-Sleep 5
    $status = & $adb shell getprop sys.boot_completed 2>$null
    if ($status -eq "1") { $booted = $true; break }
    Write-Host "  Still booting... ($( ($i+1)*5 )s)"
}
if (-not $booted) { Write-Error "Emulator did not boot in time."; exit 1 }

# Extra wait for the UI to be fully interactive
Start-Sleep 5
& $adb shell input keyevent 82 | Out-Null

Write-Host "Emulator ready." -ForegroundColor Green

# Build
Write-Host "Building app..." -ForegroundColor Cyan
dotnet build src/FoodManager.Mobile/FoodManager.Mobile.csproj -f net10.0-android -p:EmbedAssembliesIntoApk=true
if ($LASTEXITCODE -ne 0) { Write-Error "Build failed."; exit 1 }

# Install
Write-Host "Installing..." -ForegroundColor Cyan
& $adb install -r $apk
if ($LASTEXITCODE -ne 0) { Write-Error "Install failed."; exit 1 }

# Launch
Write-Host "Launching app..." -ForegroundColor Cyan
& $adb shell monkey -p com.foodmanager.mobile 1

Write-Host "Done - app should be open on the emulator." -ForegroundColor Green
