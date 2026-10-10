# Quickstart — 030 Multi-provider sign-in and identity

How to prove the feature works. Scenarios 1–5 are automated, one test each, in `src/FoodManager.Flutter/integration_test/multi_provider_sign_in_and_identity_test.dart`. Scenarios M1–M5 are manual on a real device and are tracked in `RELEASE-CHECKLIST.md`.

## Setup (automated scenarios)

1. Start the branch's API locally, never the dev or prod AWS API:
   ```powershell
   $env:ASPNETCORE_ENVIRONMENT = 'Development'
   dotnet run --project src/FoodManager.Api   # SQLite backend (Storage:Backend=Local), email sender = DevCodeSink
   ```
2. Boot the `FoodManager_API35` emulator, then:
   ```powershell
   cd src/FoodManager.Flutter
   flutter test --flavor dev integration_test/multi_provider_sign_in_and_identity_test.dart --dart-define=API_BASE_URL=https://10.0.2.2:5001
   ```
3. Each test uses a fresh documents directory and unique email addresses (`t<timestamp>-<n>@example.test`), so tests do not depend on each other or on earlier runs. The test reads codes from `GET /dev/email-codes/latest?email=` (Development only).

## Scenario 1 — Email-code sign-in end to end

Fresh install, signed out → Settings → "Sign in" → "Continue with email" → enter address → "Send code" → the code screen shows the address and a disabled "Resend code (60 s)" → the test fetches the code from the dev sink and enters it → Settings shows "Signed in as <address>". Then: entering the same code again via the API returns `code_expired` (single use).

## Scenario 2 — Linked sign-in methods: list, add, remove, refuse last

Signed in by email (address A) → Settings → "Linked sign-in methods" shows one row "Email · A" whose Remove is disabled with "Your only sign-in method. Delete your account to remove it." → "Add a sign-in method" → email → address B (new, unused) → code from sink → two rows → Remove B → confirm → one row left, still signed in.

## Scenario 3 — Merge after proof of both

Before the UI part, the test creates account Y over HTTP (email start/verify for address Y). In the app: sign in with address X → Linked sign-in methods → Add → email → address Y → code → the app shows "This sign-in belongs to another Food Manager account" listing what moves → "Merge accounts" → Linked sign-in methods lists X and Y. Then over HTTP: signing in with Y returns the same account as X (same methods list).

## Scenario 4 — Offline sign-in shows message and Retry; list stays usable

The app is built with an `AppServices` whose auth HTTP client throws `SocketException` (the test seam used for offline). Settings → "Sign in" → "Continue with email" → enter address → "Send code" → within 15 s the screen shows "No connection. Sign-in needs the internet." with "Retry"; tapping Retry shows the same message again (still offline). Back to the list: add an Item "Milk" → it appears and is categorised (not Uncategorized), proving the list and on-device Categorisation are unaffected.

## Scenario 5 — Alexa connect with a non-Google sign-in, by account

Sign in in the app with email address Z. Over HTTP, as the Alexa app would: `GET /oauth/authorize?client_id=<local Alexa client id>&redirect_uri=https://pitangui.amazon.com/api/skill/link/TEST&state=s&response_type=code` → chooser page lists Amazon first → follow the email option for address Z (code from sink) → the final redirect `Location` carries `code` → `POST /oauth/token` (authorization_code, Basic auth with the local client id/secret) → 200 tokens. In the app: open a list → Connect to Alexa → the instructions no longer mention "same Google account" → "Check connection" → Connected, and that list is the Alexa voice list.

## Manual real-device checks (RELEASE-CHECKLIST.md)

- **M1** Sign in with Amazon, Google and Microsoft (a personal hotmail.co.uk/outlook account) on a fresh install of the dev build against the dev API; each reaches "Signed in as …". Cancel each provider's login once: back to the chooser, no error.
- **M2** Real Alexa app: enable the dev skill, link with Amazon on the linking page, then Check connection in the app (signed in with Amazon) → Connected. Repeat with a Microsoft-signed-in app and an Amazon-linked skill → "linked to a different sign-in" → add Amazon → merge → Connected. Record the T001 spike outcome against what happened.
- **M3** An existing Google-linked user (installed before this build) updates to this build: still signed in, Alexa still connected, no re-link; "Add milk" by voice still lands on the list.
- **M4** Email code on a real inbox via SES (dev, sandbox-verified address): email arrives, code works, second "Send code" within 60 s is blocked.
- **M5** Slow network (emulator network profile "EDGE" or phone throttled): Send code shows progress, one email only; sign-in completes or shows the offline message, never hangs over 15 s.
