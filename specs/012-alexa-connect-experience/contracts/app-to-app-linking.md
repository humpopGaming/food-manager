# Contract: Amazon App-to-App Account Linking

> **SUPERSEDED 2026-09-01.** App-to-App / one-tap linking was removed (see spec.md "Revision
> 2026-09-01"). The connect flow is now a guided redirect: in-app Google sign-in → `alexa://`
> (or `https://www.amazon.com/alexa-skills`) → user enables the skill → `POST /link-status/poll`
> by Google identity. `AlexaLinkService` no longer builds an authorize URL or mints nonce/PKCE.
> This document is kept for history only.

The client-side half of the primary connect flow (research.md §1/§2/§4). Owned by
`AlexaLinkService` in `lib/services` — a page never builds this URL.

## Authorize URL

```text
https://alexa.amazon.com/spa/skill-account-linking-consent
  ?fragment=skill-account-linking-consent
  &client_id={ALEXA_SKILL_CLIENT_ID}
  &scope=alexa::skills:account_linking
  &skill_stage={development|live}
  &response_type=code
  &redirect_uri=https://{api-domain}/alexa/linked
  &state={nonce}
  &code_challenge={S256(code_verifier)}
  &code_challenge_method=S256
  &login_hint={email}            # ONLY when already signed in
```

| Parameter | Source | Notes |
|---|---|---|
| `client_id` | Build config | The skill's LWA client id. Not a secret; no client secret ever ships in the app. |
| `skill_stage` | Build config | `development` before certification (maintainer's own Amazon account only), `live` after. |
| `redirect_uri` | Build config | Must exactly match the value registered in the skill's account-linking configuration. |
| `state` | `ConnectAttempt.Nonce` | 256-bit random, base64url, one per attempt. |
| `code_challenge` | `S256(code_verifier)` | Verifier is 43–128 chars, generated per attempt, held in secure storage until the exchange. |
| `login_hint` | `VoiceLinkStatus.email` | Omitted when anonymous. Present → Amazon's federated Google step preselects the account, satisfying FR-015 and making reconciliation rare. |

## Launch and fallback detection

`AlexaLinkService` launches the URL with `url_launcher`'s `LaunchMode.externalApplication`.
**Before launching**, `canLaunchUrl` is checked; a `false` result, a launch exception, or a return
with `error=` in the redirect all mean the primary path cannot proceed → emit
`alexa_fallback_shown{reason}` and enter the hidden fallback wizard (FR-017/FR-018). The flow must
never dead-end (SC-004): every failure edge has a named next screen.

`reason` ∈ `no_alexa_app | launch_failed | user_cancelled | link_failed`.

## Android App Link redirect

`AndroidManifest.xml` gains, on the main activity:

```xml
<intent-filter android:autoVerify="true">
  <action android:name="android.intent.action.VIEW" />
  <category android:name="android.intent.category.DEFAULT" />
  <category android:name="android.intent.category.BROWSABLE" />
  <data android:scheme="https" android:host="{api-domain}" android:path="/alexa/linked" />
</intent-filter>
```

and `FoodManager.Api` serves, at `https://{api-domain}/.well-known/assetlinks.json`
(`Content-Type: application/json`, no redirect, publicly reachable):

```json
[{
  "relation": ["delegate_permission/common.handle_all_urls"],
  "target": {
    "namespace": "android_app",
    "package_name": "com.foodmanager.app",
    "sha256_cert_fingerprints": ["{release signing cert SHA-256}"]
  }
}]
```

The fingerprint is the **release** signing certificate's (from `android/key.properties`, the same
keystore `deploy/deploy-all.ps1` uses). Debug builds will not verify against it — during local
development the App Link falls back to the browser landing page and the **resume-poll** picks the
link up instead, which is exactly the path SC-003 requires anyway. This is a feature of the design,
not a gap: the redirect is best-effort by construction.

## Server-side nonce binding

`OAuthController` is extended so the app's nonce survives the Amazon → Google → Amazon hop:

1. `GET /oauth/authorize` receives Amazon's `state` (which carries the app's nonce through
   Amazon's own round trip) and stashes it in the existing `PendingAuthorizations` correlation
   entry alongside the Amazon `redirect_uri`/`state`.
2. `GET /oauth/google-callback` resolves the `UserAccount` as it does today, and additionally
   records the nonce on the minted `AuthorizationCode`.
3. `POST /oauth/token`, on successful redemption, binds `ConnectAttempt.UserAccountId` for that
   nonce — atomically, and only if the attempt is unexpired and unconsumed.

Step 3 is what lets the resume-poll succeed even though the device never saw the redirect: the
server learns of completion from Amazon's own server-to-server call, independently of the browser.

## Security notes

- The `code_verifier` never leaves the device until the exchange; the challenge is what transits
  Amazon and Google. It is required on **every** `POST /link-status/poll` call — redirect-exchange
  and resume-poll alike (F1) — so possession of the nonce alone can never complete a link. The
  verifier is sent in the JSON body, never the query string, so it is never captured in an access
  log / `Referer` / browser history (RFC 7636 §4.5, F5).
- `code` is not validated by `/link-status/poll` (the attempt never stored it); the `code_verifier`
  ⇄ `code_challenge` PKCE check is the sole grant check.
- The App Link host is verified by Digital Asset Links, so another installed app cannot claim the
  redirect. PKCE is the defence-in-depth for the pre-verification / unverified-build window.
- No client secret ships in the app; the app never calls Amazon's token endpoint directly.
- `/link-status/poll` also carries the originating `deviceId`; `TryConsumeAsync` binds the consume
  to `ConnectAttempt.OriginatingDeviceId` (F012-1), and a bound attempt is only consumable for
  ~1 h after creation (F012-2). These are mitigations of — **not** a fix for — the residual
  confused-deputy risk on the unauthenticated create/consume pair. **Certifying the skill to
  `live` (T007) requires resolving that residual risk** (an authenticated poll or an
  initiating-identity proof) — see contracts/link-status-api.md § "Residual confused-deputy risk".
