# Quickstart: Voice-Powered Home Shopping List

**Branch**: `001-voice-shopping-list`
**Date**: 2026-05-18

This guide gets a developer up and running with the FoodManager solution: the .NET MAUI Android app and the ASP.NET Core Web API backend.

---

## Prerequisites

| Tool | Version | Install |
|------|---------|---------|
| .NET SDK | 10.0+ | https://dotnet.microsoft.com/download |
| .NET MAUI Android workload | Latest | `dotnet workload install maui-android` |
| Android SDK | API 35+ (Android 15) | Via Android Studio or `sdkmanager` |
| JDK | 17 (Microsoft OpenJDK recommended) | https://www.microsoft.com/openjdk |
| Visual Studio 2022 | 17.12+ (with MAUI workload) | https://visualstudio.microsoft.com/ |
| ngrok or VS Dev Tunnels | Latest | https://ngrok.com / built into VS 2022 |

**Environment variables required for CLI builds:**

```powershell
$env:ANDROID_HOME = "C:\Users\<you>\AppData\Local\Android\Sdk"
$env:JAVA_HOME   = "C:\Program Files\Microsoft\jdk-17.x.x-hotspot"
```

---

## 1. Clone and Build

```powershell
# Clone the repository
git clone <repo-url>
cd food-manager

# Restore all NuGet packages
dotnet restore

# Build the API and tests
dotnet build src/FoodManager.Api/FoodManager.Api.csproj
dotnet build tests/FoodManager.Api.Tests/FoodManager.Api.Tests.csproj

# Build the MAUI Android app
dotnet build src/FoodManager.Mobile/FoodManager.Mobile.csproj -f net10.0-android `
    -p:AndroidSdkDirectory="$env:ANDROID_HOME" `
    -p:EmbedAssembliesIntoApk=true
```

> **Note**: `EmbedAssembliesIntoApk=true` is required when installing via `adb install` directly. Omit it if using `dotnet build -t:Run` (which handles Fast Deployment automatically).

---

## 2. Run the Web API

```powershell
cd src/FoodManager.Api
dotnet run
```

The API starts at `http://localhost:5000` (HTTP) by default (no `launchSettings.json` — port is the .NET default).

SignalR hub is available at: `http://localhost:5000/hubs/shopping`

Swagger UI (development only): `http://localhost:5000/swagger`

**Expose the API publicly for voice webhook testing** (choose one):

```powershell
# Option A: VS Dev Tunnels (recommended — integrated in VS 2022)
# Right-click the FoodManager.Api project → Debug → Dev Tunnels → Create Tunnel

# Option B: ngrok
ngrok http https://localhost:7001
# Note the forwarding URL (e.g., https://abc123.ngrok.io)
```

---

## 3. Run the MAUI App (Android)

### Option A: Physical device

Connect an Android device (API 29+) with USB debugging enabled. Run:

```powershell
dotnet build src/FoodManager.Mobile/FoodManager.Mobile.csproj -f net10.0-android `
    -p:AndroidSdkDirectory="$env:ANDROID_HOME" -t:Run
```

### Option B: Android Emulator (CLI)

Create and start an emulator if one doesn't exist:

```powershell
# Install required SDK components
& "$env:ANDROID_HOME\cmdline-tools\latest\bin\sdkmanager.exe" `
    "platform-tools" "emulator" "platforms;android-35" "system-images;android-35;google_apis;x86_64" "build-tools;35.0.0"

# Create AVD
& "$env:ANDROID_HOME\cmdline-tools\latest\bin\avdmanager.exe" create avd `
    -n FoodManager_API35 -k "system-images;android-35;google_apis;x86_64" --device "pixel_6" --force

# Start emulator (in a separate terminal)
& "$env:ANDROID_HOME\emulator\emulator.exe" -avd FoodManager_API35 -no-snapshot-save

# Wait for boot
& "$env:ANDROID_HOME\platform-tools\adb.exe" wait-for-device shell `
    "while [ '$(getprop sys.boot_completed)' != '1' ]; do sleep 1; done"
```

Then install:

```powershell
dotnet build src/FoodManager.Mobile/FoodManager.Mobile.csproj -f net10.0-android `
    -p:AndroidSdkDirectory="$env:ANDROID_HOME" -p:EmbedAssembliesIntoApk=true

& "$env:ANDROID_HOME\platform-tools\adb.exe" install -r `
    "src\FoodManager.Mobile\bin\Debug\net10.0-android\com.foodmanager.mobile-Signed.apk"

# Launch
& "$env:ANDROID_HOME\platform-tools\adb.exe" shell monkey `
    -p com.foodmanager.mobile -c android.intent.category.LAUNCHER 1
```

### Android emulator API URL

The emulator reaches the host machine at `10.0.2.2` (not `localhost`). The app is pre-configured to connect SignalR at `http://10.0.2.2:5000/hubs/shopping` and the Settings page defaults the API base URL to `http://10.0.2.2:5000`.

---

## 4. Configure Alexa Skill (for voice testing)

1. Sign in to the [Alexa Developer Console](https://developer.amazon.com/alexa/console/ask)
2. Create a new **Custom Skill** named "Food Manager"
3. In **Endpoint** settings, set the **Service Endpoint Type** to HTTPS and paste your public API URL:
   ```
   https://<your-ngrok-or-tunnel-url>/api/alexa
   ```
4. In **Intents**, create:
   - `AddItemIntent` with slots: `ItemName` (`AMAZON.SearchQuery`), `Quantity` (`AMAZON.NUMBER`), `Unit` (Custom: litres/cans/packs/grams/kg)
   - `EditItemIntent` with slots: `ItemName`, `NewQuantity`, `NewUnit`, `NewCategory`
   - `DeleteItemIntent` with slot: `ItemName`
5. Add sample utterances, e.g.:
   - "add {ItemName}" / "add {Quantity} {Unit} of {ItemName}" (AddItemIntent)
   - "remove {ItemName}" / "delete {ItemName}" (DeleteItemIntent)
6. Build the model and test in the Alexa Developer Console simulator

---

## 5. Configure Google Action (for voice testing)

1. Sign in to [Dialogflow ES Console](https://dialogflow.cloud.google.com/)
2. Create a new agent named "FoodManager"
3. In **Fulfillment**, enable the webhook and set the URL to:
   ```
   https://<your-ngrok-or-tunnel-url>/api/google
   ```
   Add the custom header: `X-Google-Shared-Secret: <value from appsettings.json>`
4. Create intents:
   - **Add Item** — parameters: `item-name` (`@sys.any`), `number` (`@sys.number`), `unit` (`@sys.unit-volume`)
   - **Edit Item** — parameters: `item-name`, `new-quantity`, `new-unit`, `new-category`
   - **Delete Item** — parameter: `item-name`
5. In the Dialogflow console, link to **Google Assistant** and test via the simulator

---

## 6. Run Tests

```powershell
# Run all unit tests (49 tests, all pass)
dotnet test tests/FoodManager.Api.Tests/FoodManager.Api.Tests.csproj

# Run with verbose output
dotnet test tests/FoodManager.Api.Tests/FoodManager.Api.Tests.csproj --logger "console;verbosity=detailed"
```

> **Note**: `FoodManager.Mobile.Tests` project exists but has no tests written yet (Mobile ViewModel tests are pending — see tasks T040, T045–T048, T055, T067).

---

## 7. Mock Data Reset

To reset the app to its initial seeded data state (for testing), delete the writable JSON files from the Android device:

```powershell
# Via ADB (replace <device-serial> with your device ID from 'adb devices')
adb -s <device-serial> shell "run-as com.foodmanager.mobile rm /data/data/com.foodmanager.mobile/files/shopping-list.json"
adb -s <device-serial> shell "run-as com.foodmanager.mobile rm /data/data/com.foodmanager.mobile/files/categories.json"
```

On the next app launch, the embedded seed data is automatically copied to `AppDataDirectory`.

To reset the API-side JSON store:

```powershell
# Copy the seed files from the embedded resources back to the data directory
Copy-Item src/FoodManager.Api/Data/seed/shopping-list.json src/FoodManager.Api/Data/shopping-list.json -Force
Copy-Item src/FoodManager.Api/Data/seed/categories.json   src/FoodManager.Api/Data/categories.json   -Force
```

---

## 8. Project Configuration Reference

### appsettings.json (FoodManager.Api)

```json
{
  "GoogleWebhook": {
    "SharedSecret": "dev-secret-change-in-production"
  },
  "Alexa": {
    "SkillId": "amzn1.ask.skill.your-skill-id"
  },
  "SignalR": {
    "HubPath": "/hubs/shopping"
  },
  "DataStore": {
    "BasePath": "Data"
  }
}
```

---

## Key URLs (local development)

| Resource | URL |
|----------|-----|
| API (HTTP) | `http://localhost:5000` |
| Swagger UI | `http://localhost:5000/swagger` |
| SignalR Hub | `http://localhost:5000/hubs/shopping` |
| Alexa Webhook | `POST http://localhost:5000/api/alexa` |
| Google Webhook | `POST http://localhost:5000/api/google` |
| From Android emulator | Replace `localhost` with `10.0.2.2` |

> **No HTTPS locally**: there is no `launchSettings.json`; the API binds to `http://localhost:5000` by default. Configure HTTPS and a proper port in `appsettings.json` for staging/production.
