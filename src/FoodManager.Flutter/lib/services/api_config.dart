/// Base URL for `FoodManager.Api`, reached from the Android emulator via its
/// host-loopback alias (`10.0.2.2`) rather than `localhost`. Matches the
/// `FoodManager_API35` AVD this project targets (see `run.ps1`).
///
/// Uses https so Android's default network security policy (which blocks
/// cleartext http for apps targeting API 28+) doesn't need a manifest
/// exception. The server's cert is the local ASP.NET Core dev certificate —
/// see `EventsClient` for how its trust is handled on-device.
const String apiBaseUrl = 'https://10.0.2.2:5001';

/// Web-application OAuth client ID (Google Cloud Console) — not a secret,
/// only client *secrets* are. Passed as `serverClientId` to [GoogleSignIn]
/// so the ID token it returns is audienced for `FoodManager.Api`'s
/// `/oauth/google-callback`, which validates against this same client ID
/// (see `GoogleIdentityService.ValidateIdTokenAsync`).
const String googleWebClientId =
    '578183123245-f4uiqhrrqf5a26k2rauk64tevnhqlkk4.apps.googleusercontent.com';
