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

/// Amazon App-to-App Account Linking build constants (spec 012,
/// contracts/app-to-app-linking.md). None of these are secrets — no client
/// secret ever ships in the app, and the app never calls Amazon's token
/// endpoint directly. Override per build/environment with `--dart-define`.
///
/// `alexaSkillClientId` is the skill's LWA client id;
/// `alexaSkillStage` is `development` before certification (maintainer's own
/// Amazon account only) and `live` after.
/// TODO(T007 maintainer): flipping to `live` (App-to-App with arbitrary Amazon
/// accounts) requires FIRST resolving the residual confused-deputy risk on the
/// unauthenticated `POST /link-status` create + `/link-status/poll` consume
/// pair (F012-1). The current mitigation only binds the consume to the
/// originating `deviceId` (an attacker who never sees the victim's device can't
/// redeem the nonce); a `live` skill needs an authenticated poll or an
/// initiating-identity proof so a shared/guessed nonce can't mint a session for
/// whichever account completes the attacker's linking flow. See
/// contracts/link-status-api.md and contracts/app-to-app-linking.md.
/// `alexaRedirectUri` must exactly match the redirect URL registered in the
/// skill's account-linking configuration and the App Link `<intent-filter>` in
/// AndroidManifest.xml; `alexaSkillAsin` is the public skill-store listing id
/// used by the fallback wizard's deep link.
const String alexaSkillClientId = String.fromEnvironment(
  'ALEXA_SKILL_CLIENT_ID',
  defaultValue:
      'amzn1.application-oa2-client.0000000000000000000000000000000000',
);

const String alexaSkillStage = String.fromEnvironment(
  'ALEXA_SKILL_STAGE',
  defaultValue: 'development',
);

const String alexaRedirectUri = String.fromEnvironment(
  'ALEXA_REDIRECT_URI',
  defaultValue:
      'https://app-foodmanager-prod-42pt3vaj7pm3u.azurewebsites.net/alexa/linked',
);

const String alexaSkillAsin = String.fromEnvironment(
  'ALEXA_SKILL_ASIN',
  defaultValue: 'B00000000000',
);
