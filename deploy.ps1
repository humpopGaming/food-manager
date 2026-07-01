$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$apk = "src\FoodManager.Mobile\bin\Debug\net10.0-android\com.foodmanager.mobile-Signed.apk"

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
