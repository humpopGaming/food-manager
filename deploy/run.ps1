$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$emulator = "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe"

# Check if emulator is already booted
$alreadyBooted = (& $adb shell getprop sys.boot_completed 2>$null) -eq "1"

if (-not $alreadyBooted) {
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
} else {
    Write-Host "Emulator already running, skipping startup." -ForegroundColor Green
}

& "$PSScriptRoot\deploy-flutter.ps1" -ApiBaseUrl 'https://10.0.2.2:5001'  # emulator -> local API on this machine
