# Running the App on the Android Emulator

## Prerequisites

- Android SDK installed (via Android Studio or the MAUI workload)
- `FoodManager_API35` AVD created (already exists in this repo)
- .NET 10 SDK with `maui-android` workload installed

---

## Step 1 — Start the emulator

Open a terminal and run:

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe" -avd FoodManager_API35
```

Wait for the emulator to fully boot (you'll see the Android home screen).

---

## Step 2 — Confirm the emulator is connected

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" devices
```

You should see something like:

```
List of devices attached
emulator-5554   device
```

If it shows `offline`, wait another 30 seconds and run it again.

---

## Step 3 — Build the app

From the repo root (`C:\repos\food-manager`):

```powershell
dotnet build src/FoodManager.Mobile/FoodManager.Mobile.csproj -f net10.0-android
```

This produces the signed APK at:
```
src/FoodManager.Mobile/bin/Debug/net10.0-android/com.foodmanager.mobile-Signed.apk
```

---

## Step 4 — Install the APK

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" install -r "src\FoodManager.Mobile\bin\Debug\net10.0-android\com.foodmanager.mobile-Signed.apk"
```

You should see:
```
Success
```

---

## Step 5 — Launch the app

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" shell monkey -p com.foodmanager.mobile 1
```

The app will open on the emulator.

---

## All-in-one script

Save this as `run.ps1` in the repo root and run it with `.\run.ps1` whenever you want a fresh install:

```powershell
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$emulator = "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe"
$apk = "src\FoodManager.Mobile\bin\Debug\net10.0-android\com.foodmanager.mobile-Signed.apk"

# Start emulator if not already running
$devices = & $adb devices
if ($devices -notmatch "emulator") {
    Write-Host "Starting emulator..." -ForegroundColor Cyan
    Start-Process $emulator -ArgumentList "-avd FoodManager_API35"

    Write-Host "Waiting for boot..." -ForegroundColor Cyan
    $booted = $false
    for ($i = 0; $i -lt 24; $i++) {
        Start-Sleep 5
        $status = & $adb shell getprop sys.boot_completed 2>$null
        if ($status -eq "1") { $booted = $true; break }
        Write-Host "  Still booting... ($($($i+1)*5)s)"
    }
    if (-not $booted) { Write-Error "Emulator did not boot in time."; exit 1 }
}

Write-Host "Building..." -ForegroundColor Cyan
dotnet build src/FoodManager.Mobile/FoodManager.Mobile.csproj -f net10.0-android
if ($LASTEXITCODE -ne 0) { Write-Error "Build failed."; exit 1 }

Write-Host "Installing..." -ForegroundColor Cyan
& $adb install -r $apk

Write-Host "Launching..." -ForegroundColor Cyan
& $adb shell monkey -p com.foodmanager.mobile 1

Write-Host "Done." -ForegroundColor Green
```

---

## Troubleshooting

| Problem | Fix |
|---|---|
| `No devices available` | Make sure the emulator is fully booted and `adb devices` shows `device` not `offline` |
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE` | Run `adb uninstall com.foodmanager.mobile` then install again |
| App crashes immediately | Run `adb logcat -s AndroidRuntime` and look for the exception |
| Emulator won't start | Open Android Studio → Device Manager and start `FoodManager_API35` from there |
