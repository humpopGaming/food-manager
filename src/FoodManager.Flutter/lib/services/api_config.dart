/// Base URL for `FoodManager.Api`, reached from the Android emulator via its
/// host-loopback alias (`10.0.2.2`) rather than `localhost`. Matches the
/// `FoodManager_API35` AVD this project targets (see `run.ps1`).
///
/// Uses https so Android's default network security policy (which blocks
/// cleartext http for apps targeting API 28+) doesn't need a manifest
/// exception. The server's cert is the local ASP.NET Core dev certificate —
/// see `EventsClient` for how its trust is handled on-device.
const String apiBaseUrl = 'https://10.0.2.2:5001';
