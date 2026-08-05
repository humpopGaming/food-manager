/// Base URL for `FoodManager.Api`. Defaults to the local dev server, reached
/// from the Android emulator via its host-loopback alias (`10.0.2.2`) rather
/// than `localhost` — matches the `FoodManager_API35` AVD this project
/// targets (see `deploy/run.ps1`). Uses https so Android's default network security
/// policy (which blocks cleartext http for apps targeting API 28+) doesn't
/// need a manifest exception; the server's cert is the local ASP.NET Core
/// dev certificate — see `EventsClient` for how its trust is handled
/// on-device.
///
/// Override at build time for release/CI builds pointed at a deployed API,
/// e.g.:
///   flutter build appbundle --release --dart-define=API_BASE_URL=https://app-foodmanager-prod-42pt3vaj7pm3u.azurewebsites.net
const String apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://10.0.2.2:5001',
);

/// Web-application OAuth client ID (Google Cloud Console) — not a secret,
/// only client *secrets* are. Passed as `serverClientId` to [GoogleSignIn]
/// so the ID token it returns is audienced for `FoodManager.Api`'s
/// `/oauth/google-callback`, which validates against this same client ID
/// (see `GoogleIdentityService.ValidateIdTokenAsync`).
const String googleWebClientId =
    '578183123245-f4uiqhrrqf5a26k2rauk64tevnhqlkk4.apps.googleusercontent.com';
