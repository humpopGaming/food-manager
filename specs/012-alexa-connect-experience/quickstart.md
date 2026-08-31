# Quickstart: Alexa Connect Experience

What a developer needs configured before any of this runs, and how to verify each half.

## 1. Firebase / GA4

1. In the maintainer's **existing** Google Cloud project, add a Firebase app for the Android
   package (`com.humpopgaming.foodmanager`).
2. Download `google-services.json` → `src/FoodManager.Flutter/android/app/google-services.json`.
   It contains no secret and **is** committed (release builds need it).
3. `android/build.gradle`: add the `com.google.gms:google-services` classpath.
   `android/app/build.gradle`: apply the `com.google.gms.google-services` plugin.
4. `flutter pub add firebase_core firebase_analytics`.
5. `main.dart`: `await Firebase.initializeApp()` before `runApp`, and register
   `FirebaseAnalyticsObserver` in `MaterialApp.navigatorObservers` for automatic `screen_view`.

**Verify**: `adb shell setprop debug.firebase.analytics.app com.humpopgaming.foodmanager`, run the app, open
GA4 → DebugView. Screen views appear within seconds. Turn off the Settings → Privacy toggle and
confirm the stream stops.

## 2. Alexa skill configuration

In the Alexa developer console, on the Food Manager skill:

- **Account Linking** → Auth Code Grant, pointing at the spec 007 endpoints already deployed
  (`/oauth/authorize`, `/oauth/token`).
- Add `https://{api-domain}/alexa/linked` to the skill's **redirect URLs**. It must match the
  app's `redirect_uri` byte-for-byte.
- Enable **App-to-App** account linking and note the skill's LWA `client_id`.
- Before certification, use `skill_stage=development`; App-to-App with *arbitrary* Amazon accounts
  requires the skill to be **live**, so full end-to-end testing with a non-developer account is
  gated on certification (a release prerequisite outside this feature's code).

## 3. Android App Link

1. Add the `autoVerify` intent-filter for `https://{api-domain}/alexa/linked` (see
   `contracts/app-to-app-linking.md`).
2. Get the **release** signing cert fingerprint:
   `keytool -list -v -keystore <keystore from android/key.properties>` → SHA-256.
3. Put it in `src/FoodManager.Api/wwwroot/.well-known/assetlinks.json` and deploy the API.
4. **Verify**: `adb shell pm get-app-links com.humpopgaming.foodmanager` → the domain should show
   `verified`. On a debug build it will not (wrong fingerprint) — expected. Test the redirect path
   on a release build; test the **resume-poll** path everywhere, since that is the guarantee.

## 4. Secure storage

`flutter pub add flutter_secure_storage`. Android needs `minSdkVersion >= 18` (already satisfied).
In tests, inject the fake `SessionTokenStore` — never touch the real Keystore from `flutter_test`.

## 5. Server

New tables (`ConnectAttempt`, `AppSessionToken`) are created lazily on first use in the existing
`households.db` — no migration step, no schema change to existing tables. Register the two new
repositories in `Program.cs` and ensure `wwwroot/.well-known/` is served as static content with
`application/json` and no redirect.

## 6. Running and testing

```powershell
dotnet test FoodManager.slnx                              # server: link-status, nonce, session auth
cd src/FoodManager.Flutter; flutter test                  # client: services + pages
./deploy/run.ps1                                          # emulator (FoodManager_API35)
```

**Note**: the emulator has no Alexa app, so `canLaunchUrl` returns false there — which makes the
emulator the natural place to exercise the **fallback wizard** and troubleshooting screen. The
primary App-to-App path needs a real device with the Alexa app installed and signed in.

## 7. Manual end-to-end checklist

1. Fresh install → first-run analytics disclosure appears once, "Got it" dismisses it.
2. Anonymous user → list drawer → "Connect to Alexa" → complete on the Alexa app → returns
   connected, that list designated, no in-app sign-in shown (US1, SC-001).
3. Repeat but kill the Alexa app before the redirect → reopen Food Manager → connected within 30 s
   (US1 scenario 3, SC-003).
4. Open a *different* list's drawer → "Alexa is using \"X\"" + "Use this list instead" → tap →
   re-points with no re-link, and Settings agrees immediately (US3, SC-002).
5. Settings → Disconnect Alexa → still signed in (SC-006). Then Sign out → blocked, combined
   action offered.
6. Sign in as A, link deliberately as B → reconciliation card, both branches leave a consistent
   state (US5, SC-005).
7. DebugView: the funnel events fire in order and contain no email or list name (SC-007/SC-008).

## 8. Store artifacts (manual follow-up)

This feature updates `deploy/store-listing/data_safety_export.csv` and `descriptions.md` in-repo.
Uploading the data-safety form to the Play Console and updating the hosted privacy policy remain
manual steps for the maintainer.
