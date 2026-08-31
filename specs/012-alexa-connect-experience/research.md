# Phase 0 Research: Alexa Connect Experience

All decisions below were locked in a design grilling session on 2026-08-31 (see spec.md
§Clarifications) and are recorded here with rationale and rejected alternatives. No
`NEEDS CLARIFICATION` markers remain in the Technical Context.

## §1 Primary linking mechanism: Amazon App-to-App Account Linking

**Decision**: The app builds an Amazon LWA-hosted app-to-app authorize URL and launches it; the
Alexa app presents *enable skill + sign in + consent* as one combined screen and redirects back
to Food Manager. The app never renders Amazon's or Google's login UI itself.

The URL the app constructs (all values non-secret; built in `AlexaLinkService`, not in a page):

```text
https://alexa.amazon.com/spa/skill-account-linking-consent
  ?fragment=skill-account-linking-consent
  &client_id={ALEXA_SKILL_CLIENT_ID}
  &scope=alexa::skills:account_linking
  &skill_stage={development|live}
  &response_type=code
  &redirect_uri=https://{api-domain}/alexa/linked      # our Android App Link
  &state={nonce}                                        # opaque, 256-bit, base64url
  &code_challenge={S256(code_verifier)}
  &code_challenge_method=S256
  &login_hint={email}                                   # only when already signed in (§4)
```

**Rationale**: This is the only mechanism Amazon offers that enables the skill *and* links the
account in a single hand-off from a third-party app. Spec 007's flow (user leaves for the Alexa
app, enables the skill, signs in with Google a second time) is exactly the fragmentation this
feature exists to remove.

**Alternatives rejected**:
- *Skill-store deep link as the primary path* — it enables the skill but leaves linking as a
  separate, unguided step, and gives the app no correlation handle. Retained as the **hidden
  fallback** only (§6).
- *Login with Amazon as the app's identity provider* — a second identity provider is the direct
  cause of the "two accounts" confusion this feature removes. Google stays the sole identity.
- *In-app webview of `/oauth/authorize`* — hostile to Google's sign-in policy (`disallowed_useragent`)
  and would not enable the skill at all.

**Constraint**: App-to-App with arbitrary Amazon accounts requires the skill to be **certified/live**.
Pre-certification testing uses the maintainer's own developer Amazon account with `skill_stage=development`.
Certification is a release prerequisite outside this feature's code (spec.md §Assumptions).

## §2 Redirect capture: Android App Link on the API domain

**Decision**: `redirect_uri` is an **HTTPS Android App Link** (`https://{api-domain}/alexa/linked`)
verified by a `/.well-known/assetlinks.json` served by `FoodManager.Api`, with an
`<intent-filter android:autoVerify="true">` in `AndroidManifest.xml`. If the app is not installed
or verification is unavailable, the same URL is a real web page that renders a "return to Food
Manager" instruction — so the redirect never 404s.

**Rationale**: Amazon requires an HTTPS `redirect_uri` registered in the skill's account-linking
configuration; a custom scheme (`foodmanager://`) is both rejected there and hijackable by any
other installed app. App Links are the platform-verified, non-hijackable option, and the API
domain is already ours and already TLS-terminated.

**Alternatives rejected**: custom URL scheme (hijackable, and Amazon rejects it); `flutter_web_auth_2`
/ Chrome Custom Tab (it would host Amazon's page in-app rather than hand off to the Alexa app,
defeating the entire point of App-to-App).

**Consequence**: The App Link is best-effort by design. §3's resume-poll — not the redirect — is
the guarantee.

## §3 Correlation and identity-as-a-byproduct: the `state` nonce and `POST /link-status/poll`

**Decision**: The app generates a one-time nonce at the *start* of every attempt, passes it as
OAuth `state`, and the server durably associates the nonce with whatever `UserAccount` +
`AlexaOAuthToken` the flow produces. The app then reads the outcome from a new
`POST /link-status/poll` (a JSON body, not query params — the PKCE verifier must never reach an
access log, RFC 7636 §4.5 / F5), which serves **two modes over one endpoint**:

1. **Redirect-exchange** — body `{ nonce, code, codeVerifier }` immediately after the App Link
   fires. The server completes the PKCE code exchange, resolves the account, and returns status
   plus a freshly minted **app session token**.
2. **Resume-poll** — body `{ nonce, codeVerifier }` with no `code`, called on every app foreground
   while an attempt is pending. Returns `pending` until the server has seen the completion
   (which arrives independently via Amazon's `POST /oauth/token` call), then the same payload as
   mode 1. A third form, body `{ googleIdToken }`, serves the fallback
   wizard (§6), which has an identity but no nonce.

**Rationale**: This is what makes "completing an Alexa link always signs you in" true without an
in-app sign-in step. It also makes the flow robust to the two real-world failure modes the
redirect alone cannot survive: the Alexa app being killed before redirecting, and Android dropping
the deep link. FR-013's "resolve within 30 seconds of becoming active" is met because the poll is
a single sub-second GET issued on `AppLifecycleState.resumed`, not a background job.

**Alternatives rejected**:
- *Rely on the redirect alone* — the known-broken case; spec 007's users hit exactly this.
- *Push/FCM to signal completion* — a whole new subsystem for one signal, and would require
  Firebase Messaging on top of Analytics. YAGNI; a foreground poll is enough.
- *Long-poll / SignalR* — `ShoppingHub` is household-scoped and the client has no household here
  yet; the connection ordering problem is worse than the poll it replaces.

**Timing** (from spec.md Clarifications): nonce valid **15 minutes** from attempt start; resume
polling continues on each foreground for **1 hour**, then the attempt is abandoned
(`alexa_connect_abandoned{last_stage}`).

## §4 PKCE and `login_hint`

**Decision**: The app generates a 43–128 char `code_verifier`, sends `S256(code_verifier)` as
`code_challenge`, and holds the verifier in memory + secure storage for the attempt's lifetime;
the server never sees the verifier until the exchange. When the user is already signed in, the
app passes `login_hint={email}` so Amazon's federated Google step preselects the account.

**Rationale**: PKCE binds the authorization code to *this* app instance — without it, a malicious
app that registered the same App Link host (or intercepted the redirect pre-verification) could
redeem the code. `login_hint` is what makes FR-015 ("no second account choice") true and is also
the first line of defence against the reconciliation case (§5) ever occurring accidentally.

**Alternative rejected**: nonce-only correlation with no PKCE — the nonce proves *which attempt*,
not *which app instance*, and is carried in a URL that transits two other apps.

## §5 App session token: opaque bearer in platform secure storage

**Decision**: On a successful `/link-status`, the server mints a 256-bit opaque bearer token
(stored server-side as a SHA-256 hash, exactly like `AlexaOAuthToken` in spec 007) and the app
stores it via **`flutter_secure_storage`** (Android Keystore-backed `EncryptedSharedPreferences`).
`UserAccountsController` accepts it as `Authorization: Bearer {token}` on every `/users/me*`
endpoint **alongside** the existing `googleIdToken` parameter — the old path is not removed,
because the fallback wizard and any future in-app sign-in still use it.

**Rationale**: The token is long-lived by requirement (FR-012: no re-authentication each launch),
which makes it a materially more valuable secret than anything else this app stores. The repo's
existing `JsonStore` writes plaintext JSON into app-private storage — adequate for a shopping
list, not for a credential that grants ongoing write access to the user's account. This mirrors
the reasoning spec 007 already applied server-side when it chose to hash tokens rather than reuse
the invite code's plaintext storage.

**New dependency** — justified in plan.md §Complexity Tracking. **Alternatives rejected**:
- *`JsonStore`/`shared_preferences` plaintext* — rejected as above; a rooted or backed-up device
  leaks a long-lived bearer token.
- *Re-derive a Google ID token on every call instead of a session token* — this is spec 007's
  design, and it is precisely what forces an in-app Google sign-in to exist on the critical path.
  Removing that step is the feature.
- *Hand-rolled Keystore platform channel* — protocol/crypto plumbing of exactly the kind the
  constitution's YAGNI principle has twice already declined to hand-roll (`Google.Apis.Auth`,
  `google_sign_in`).

**Invalidation**: sign-out, "Disconnect Alexa & sign out", and any `401` from the server (which
the repository translates into a local wipe of the token + signed-out state).

## §6 Hidden fallback: skill-store deep link + sign-in-first + poll by identity

**Decision**: Reached only after the primary hand-off cannot start (`canLaunchUrl` false / no
Alexa app) or returns a failure — **never** shown proactively. Wizard order is deliberately
*sign in first, enable second*:

1. In-app Google sign-in (`GoogleSignInService.signIn()` — the only place it remains user-visible),
   giving the app an identity to poll by. Emits `alexa_fallback_signin_done`.
2. Deep link to the public skill listing: `https://skills-store.amazon.co.uk/deeplink/dp/{ASIN}`.
3. User taps "I've enabled it" → app calls `POST /link-status/poll` authenticated by `googleIdToken` (in the body).
4. Link present → same designation rules as the primary flow. Absent → troubleshooting screen.

**Rationale**: Without a nonce there is nothing to correlate on, so identity must exist *before*
the user leaves — hence sign-in first. The troubleshooting screen (exact skill name, "same Amazon
account as your Echo", supported region, contact support) is also linked from Settings → Help
(FR-022) so a user who dismissed it can get back.

**Alternative rejected**: sign-in *after* enabling — leaves a window where the user has enabled
the skill but the app has no way to attribute it, which is the dead-end FR-017 forbids.

## §7 Single source of truth: extend `fetchVoiceLinkStatus`, do not fork

**Decision**: `HouseholdRepository.fetchVoiceLinkStatus` and its `VoiceLinkStatus` model are
**extended in place** (adding `connected`, `voiceListId`, `isStale`/`lastFetchedAt`, and
session-token auth) and become the one read every list drawer, `shopping_list_page`,
`lists_home_page` and `settings_page` performs. A single `AlexaConnectionService` in `lib/services`
owns one `ValueNotifier<VoiceLinkStatus?>` that all of those listen to, so two screens can never
render different answers (SC-002).

**Rationale**: The contradiction failure mode the spec calls out comes from each page fetching
independently today (`lists_home_page.dart:113`, `settings_page.dart:96`,
`shopping_list_page.dart:210` each call it separately). One notifier, one fetch, all listeners.

**Offline posture** (inherited from spec 009): on network failure the last-known status is
retained and rendered with a non-blocking "couldn't refresh" affordance; non-Alexa list actions
stay enabled. Never a blocking error, never a silent flip to "not connected".

**Alternative rejected**: a state-management package (Riverpod/Provider) to broadcast the status —
a single `ValueNotifier` on a service already in the `AppServices` bundle does this, and
constitution Principle II forbids introducing one without a concrete need.

## §8 Identity reconciliation

**Decision**: On every completed link the app compares the returned account's Google subject
against the identity it currently holds. Mismatch → a reconciliation card naming both accounts
with two actions: *use B on this device* (adopt the returned session token as the device identity)
or *re-link as A* (discard the returned token, restart the flow with `login_hint=A`). Never silent.

**Rationale**: `login_hint` (§4) makes this rare, but a user can override the preselected account
on Google's screen. Silently adopting B breaks the "one account" promise; silently keeping A
leaves a link the app cannot see. Both branches must leave a consistent state, hence an explicit
choice.

## §9 Analytics: Firebase Analytics (GA4)

**Decision**: `firebase_core` + `firebase_analytics`, `android/app/google-services.json`, and the
`com.google.gms.google-services` Gradle plugin, against the maintainer's existing Google Cloud
project. All calls go through a single `AnalyticsService` in `lib/services` with an injectable
`AnalyticsSink` seam (same pattern as `GoogleAuthClient` in `google_sign_in_service.dart`), so
pages never touch the Firebase API directly and `flutter_test` can assert on recorded events
without a platform channel.

**Rationale**: GA4 is free at this scale, gives automatic `screen_view` from a
`FirebaseAnalyticsObserver` on the navigator, has a first-party Flutter plugin, and DebugView
supports low-volume verification during development (`adb shell setprop debug.firebase.analytics.app <pkg>`).
The existing `ErrorReportingService`/App Insights path is error telemetry, not product funnel
analytics, and has no funnel/retention tooling.

**Alternatives rejected**: extending `ErrorReportingService`/Application Insights (no funnel
tooling; would put product analytics through the same outbox as error reports); PostHog/Amplitude
(new vendor, new account, paid tiers, no benefit at this scale); rolling our own event endpoint
(a whole ingestion + query surface for a funnel).

**Privacy configuration** (FR-037/FR-041): no `setUserId`, ever; no custom identifier derived from
account or email; `google_analytics_adid_collection_enabled=false` and
`google_analytics_default_allow_ad_personalization_signals=false` in the Android manifest; event
parameters restricted to the closed enum values in `contracts/analytics-events.md`. Only GA4's
automatic pseudonymous app-instance id identifies a device.

**Consent** (FR-038/FR-039): collection defaults **on**. A first-run one-line disclosure with a
single "Got it" acknowledgement (not a blocking accept/reject) is shown once, tracked by a
`SettingsService` flag. Settings → Privacy → "Share anonymous usage data" writes the same
`SettingsService` key and calls `FirebaseAnalytics.setAnalyticsCollectionEnabled`, which suppresses
collection at the SDK level — `AnalyticsService` additionally short-circuits so no event is even
constructed while off.

## §10 Scope of instrumentation

**Decision**: This feature ships the **15 connect-journey events** (exact names and parameters in
`contracts/analytics-events.md`) plus GA4's automatic `screen_view`. App-wide *custom* events
beyond the connect journey are explicitly a later task.

**Rationale**: FR-036 requires app-wide collection, which `screen_view` + the Firebase SDK's
automatic events satisfy; FR-040 requires the connect funnel specifically. Instrumenting every
other app interaction now would be speculative (YAGNI) and would multiply the PII review surface.

## §11 Constitution amendment to v2.1.0

**Decision**: Principle IV (Local-First by Default) is amended to permit **anonymous,
consent-toggleable product analytics** — explicitly excluding list, category, item, and correction
data, which continue to never leave the device except via explicit sharing. Version bumps
2.0.0 → 2.1.0 (a principle is materially widened, not redefined — MINOR, not MAJOR).

**Rationale**: As written, "requires no network call, by default" would make any always-on
analytics a violation. The amendment draws the line at *user data* rather than at *any packet*,
which is the distinction the principle actually cares about. Landing the amendment as a task in
this feature (rather than assuming it) keeps the governance trail honest.

## §12 No migration

**Decision**: No migration, backfill, or forced re-link code. Spec 007's endpoints and tables are
extended in place; no active users exist (spec.md §Assumptions).
