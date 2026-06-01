# Quickstart: Voice-Powered Home Shopping List

**Branch**: `001-voice-shopping-list`
**Date**: 2026-05-18

This guide gets a developer up and running with the FoodManager solution: the .NET MAUI Android app and the ASP.NET Core Web API backend.

---

## Prerequisites

| Tool | Version | Install |
|------|---------|---------|
| .NET SDK | 9.0+ | https://dotnet.microsoft.com/download |
| .NET MAUI workload | Latest | `dotnet workload install maui` |
| Android SDK | API 29+ (Android 10) | Via Visual Studio / Android Studio |
| Visual Studio 2022 | 17.10+ (with MAUI workload) | https://visualstudio.microsoft.com/ |
| ngrok or VS Dev Tunnels | Latest | https://ngrok.com / built into VS 2022 |

---

## 1. Clone and Build

```powershell
# Clone the repository
git clone <repo-url>
cd food-manager

# Restore all NuGet packages
dotnet restore src/FoodManager.sln

# Build the entire solution
dotnet build src/FoodManager.sln
```

---

## 2. Run the Web API

```powershell
cd src/FoodManager.Api
dotnet run
```

The API starts at `https://localhost:7001` (HTTPS) and `http://localhost:5001` (HTTP).

SignalR hub is available at: `https://localhost:7001/hubs/shopping`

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

### Connect an Android device or emulator

Ensure at least one of the following is available:
- Physical Android device (API 29+) with USB debugging enabled, connected via USB
- Android Emulator (API 29+) started via AVD Manager

### Run from Visual Studio

1. Open `src/FoodManager.sln` in Visual Studio 2022
2. Set **FoodManager.Mobile** as the startup project
3. Select the Android device/emulator from the device dropdown
4. Press **F5** to build and deploy

### Run from CLI

```powershell
cd src/FoodManager.Mobile
dotnet build -f net9.0-android -c Debug
# Deploy manually via ADB or use Visual Studio for hot reload support
```

**Update the API base URL in the MAUI app** before running:

Edit `src/FoodManager.Mobile/Services/SignalRService.cs` and `JsonShoppingListService.cs`:
```csharp
// Replace with your local or ngrok URL
private const string ApiBaseUrl = "https://localhost:7001";
```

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
# Run all unit tests
dotnet test src/FoodManager.sln

# Run with verbose output
dotnet test src/FoodManager.sln --logger "console;verbosity=detailed"
```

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
| API (HTTPS) | `https://localhost:7001` |
| API (HTTP) | `http://localhost:5001` |
| SignalR Hub | `https://localhost:7001/hubs/shopping` |
| Alexa Webhook | `POST https://localhost:7001/api/alexa` |
| Google Webhook | `POST https://localhost:7001/api/google` |
| Shopping List REST | `GET/POST https://localhost:7001/api/shopping-list` |
