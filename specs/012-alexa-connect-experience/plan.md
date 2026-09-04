# Implementation Plan: Alexa Connect Experience

**Branch**: `012-alexa-connect-experience` (worktree branch `worktree-alexa-connect-experience`) | **Date**: 2026-08-31 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/012-alexa-connect-experience/spec.md`

## Summary

Replace spec 007's fragmented sign-in-then-link-then-designate UX with a single guided connect
journey built on **Amazon App-to-App Account Linking**, in which identity arrives as a *byproduct*
of linking rather than as a prerequisite. The app mints a one-time nonce, launches Amazon's
combined enable-skill + Google-sign-in + consent screen with PKCE and an Android App Link
`redirect_uri`, and reads the outcome from a new `GET /link-status` on `FoodManager.Api` that works
both as a redirect-exchange *and* as a cold foreground resume-poll — so a killed Alexa app or a
dropped deep link no longer strands the user. `/link-status` mints an opaque **app session token**
(stored in platform secure storage, honoured by `UserAccountsController` alongside spec 007's
existing `googleIdToken` path, which stays for the fallback wizard and future preference sync).
The list the flow was launched from is auto-designated on success.

Client-side, every view that shows Alexa state — each list drawer, `shopping_list_page`,
`lists_home_page`, `settings_page` — stops fetching independently and listens to one
`AlexaConnectionService` notifier wrapping an **extended** `HouseholdRepository.fetchVoiceLinkStatus`
(extended, not forked), with spec 009's last-known-state offline posture retained. A hidden
fallback wizard (skill-store deep link, sign-in *first*, poll by identity, then troubleshooting)
catches devices the primary path cannot serve, and a reconciliation card handles the
linked-as-a-different-Google-account case explicitly rather than silently. Disconnect keeps the
user signed in; a bare sign-out is blocked while connected in favour of a combined action.

Alongside this the app gains **Firebase Analytics (GA4)** — automatic `screen_view` plus the
15-event connect-journey funnel, no PII, no custom user id, no advertising id, on by default with
a first-run disclosure and a Settings → Privacy toggle wired to `setAnalyticsCollectionEnabled`.
All analytics go through an `AnalyticsService` in `lib/services` with a test seam; pages never call
Firebase directly. The constitution is amended to **v2.1.0** to permit exactly this, and the Play
data-safety artifacts in `deploy/store-listing/` are updated to match.

No migration: spec 007's tables, endpoints and controllers are extended in place, and there are no
active users.

## Technical Context

**Language/Version**: Dart 3.3+ / Flutter (`src/FoodManager.Flutter`); C# / .NET 10
(`src/FoodManager.Api`, `src/FoodManager.Shared`)

**Primary Dependencies**:

- **New (Flutter)**: `flutter_secure_storage` (Android Keystore-backed store for the long-lived app
  session token — research.md §5); `firebase_core` + `firebase_analytics` (GA4 — research.md §9);
  `url_launcher` (launching the App-to-App authorize URL and the skill-store deep link out to
  external apps — the repo has no launcher today, and `dart:io`/platform channels cannot start an
  Android `ACTION_VIEW` intent).
- **New (Android build config)**: `com.google.gms.google-services` Gradle plugin +
  `android/app/google-services.json`; an `autoVerify` App Link `<intent-filter>` for
  `https://{api-domain}/alexa/linked`.
- **New (server)**: none. `/link-status`, the app session token, and the nonce store reuse
  `sqlite-net-pcl` and the existing repository conventions.
- **Reused unchanged**: `google_sign_in` (fallback wizard only), `Google.Apis.Auth`,
  `Alexa.NET`, `shared_preferences` (`SettingsService`), the `AppServices` constructor-injection
  bundle, `IHouseholdShoppingDataFactory`/`IHouseholdRepository`/`IMembershipRepository`.

**Storage**:

- Server: two new SQLite tables in the existing `households.db` — `ConnectAttempt` (nonce,
  PKCE challenge, originating list, initiating identity, expiry, consumption) and `AppSessionToken`
  (hashed opaque bearer → `UserAccountId`), same lazy `CreateTableAsync<T>()` pattern as
  `Household`/`Invite`/`AlexaOAuthToken`. No existing table's schema changes;
  `UserAccount`/`AlexaOAuthToken`/`AuthorizationCode` are reused as-is.
- Client: the app session token and the in-flight PKCE verifier go to `flutter_secure_storage`
  (never `JsonStore`). Analytics consent + the first-run-disclosure-seen flag go to the existing
  `SettingsService`/`SharedPreferences`. Last-known `VoiceLinkStatus` is cached in memory on
  `AlexaConnectionService` for the offline posture (not persisted — a cold start with no network
  shows "not connected, couldn't refresh").

**Testing**: `flutter_test` (`src/FoodManager.Flutter/test`, mirroring `lib/`) with injected fakes
for the Alexa launcher, secure storage, and analytics sink — no real platform channels; xUnit
(`tests/FoodManager.Api.Tests`) with Moq for `/link-status`, the nonce repository's atomic
single-consumption, session-token auth, and the extended `UserAccountsController`. Test-first per
constitution Principle III (NON-NEGOTIABLE) — every task pair below is red-then-green.

**Target Platform**: Android (Flutter, v1 scope) + ASP.NET Core .NET 10 server. Unchanged.

**Project Type**: Mobile app (Flutter) + coordinating API (ASP.NET Core) — the repo's existing
three-project layout, no new project.

**Performance Goals**: Tap-to-connected under 2 minutes (SC-001). A completed-but-not-redirected
link is reflected within 30 s of the app next becoming active (SC-003) — a single sub-second GET
issued on `AppLifecycleState.resumed`, not a background job. All views agree at any instant
(SC-002) — guaranteed structurally by one notifier, not by timing.

**Constraints**:

- Nonce valid 15 minutes; resume-polling continues on each foreground for 1 hour, then abandoned.
- The app session token has no fixed short expiry and is invalidated only on sign-out, combined
  disconnect-and-sign-out, or a server `401`.
- Zero PII in analytics; no `setUserId`; no advertising id or ad-personalisation signals.
- Constitution Principle IV still binds all *user data*: list, category, item and correction data
  never leave the device except via explicit sharing/designation. Analytics carries none of it.
- Skill must be certified/live for App-to-App with arbitrary Amazon accounts; pre-certification
  testing uses `skill_stage=development` and the maintainer's developer account.
- No migration code (no active users).

**Scale/Scope**: Single-user-account scale. 6 user stories; 2 new server tables, 1 new server
controller (`LinkStatusController`) + 1 extended (`UserAccountsController`); ~4 new Flutter services
(`AlexaLinkService`, `AlexaConnectionService`, `SessionTokenStore`, `AnalyticsService`), 1 extended
(`HouseholdRepository`), ~5 touched pages/sheets plus a connect-flow page set (intro, in-progress,
didn't-finish, fallback wizard, troubleshooting, reconciliation card).

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-checked after Phase 1 design — still passing.*

- **I. Flutter, Android-First** — PASS. All new UI is Flutter/Android. The server gains only what a
  single device cannot do alone: correlating an OAuth flow that transits two other apps
  (`/link-status`) and issuing a session credential. That is the constitution's explicit
  voice-assistant-coordination carve-out, not a second client. The App Link web fallback page is a
  static "return to the app" courtesy page, not a web UI.
- **II. Repository/Service Separation** — PASS. `AlexaLinkService` (URL construction, PKCE, nonce,
  launch), `AlexaConnectionService` (the single-source-of-truth notifier), `SessionTokenStore`
  (secure storage) and `AnalyticsService` (event taxonomy + consent gate) all live in
  `lib/services`. Pages bind only — notably, no page may call `FirebaseAnalytics` directly, and the
  drawer state matrix is computed from `VoiceLinkStatus` by a pure function that is unit-testable
  without a widget. No state-management or DI package: one `ValueNotifier` on a service already in
  the `AppServices` bundle carries the shared status (research.md §7).
- **III. Test-First (NON-NEGOTIABLE)** — PASS (enforced at `/speckit.tasks` and `/speckit.implement`).
  Failing tests land first for: the authorize-URL builder and PKCE challenge; nonce
  generation/expiry; the drawer state matrix (all four states); `/link-status` in both modes plus
  `pending`; atomic single-consumption of a nonce; session-token auth on `/users/me*`;
  reconciliation branches; the sign-out block; the analytics consent gate and the exact event
  names/parameters; and the foreground resume-poll window.
- **IV. Local-First by Default, Opt-In Server Sync** — **PASS, conditional on the v2.1.0 amendment
  landing** (research.md §11, tasked in Phase 1 below). Under v2.0.0 as literally written, always-on
  analytics would be a violation. The amendment narrows the principle to what it actually protects
  — *user data* — and this feature honours that strictly: no list, category, item, correction, email
  or account identifier is ever sent to GA4. Connecting Alexa remains an explicit opt-in action that
  promotes exactly one list to server-authoritative, identical to spec 007 and to sharing.
  Categorisation stays entirely on-device, untouched.
- **V. Simplicity and YAGNI** — **PASS, with four documented dependencies** (see Complexity Tracking).
  Everything else reuses existing patterns: the nonce is a SQLite row consumed with the same atomic
  conditional-`UPDATE` as `SqliteInviteRepository`/`SqliteAuthorizationCodeRepository`; the session
  token is hashed exactly like `AlexaOAuthToken`; `fetchVoiceLinkStatus` is extended rather than
  duplicated; the analytics seam copies `GoogleAuthClient`'s injectable-delegate shape; the consent
  toggle reuses `SettingsService`/`SharedPreferences` rather than inventing a store.

**Deviation flagged for review**: PKCE + nonce + a long-lived bearer credential make this the
second security-sensitive subsystem in the repo (after spec 007's OAuth server). The
nonce-consumption atomicity, the redirect-URI/`code_challenge` binding, and the session-token
invalidation paths should get focused security review, not routine review.

## Project Structure

### Documentation (this feature)

```text
specs/012-alexa-connect-experience/
├── plan.md                        # This file
├── research.md                    # Phase 0 — 12 decisions with rejected alternatives
├── data-model.md                  # Phase 1 — ConnectAttempt, AppSessionToken, extended VoiceLinkStatus
├── quickstart.md                  # Phase 1 — dev/emulator setup, DebugView, skill config
├── contracts/
│   ├── link-status-api.md         # POST /link-status/poll (redirect-exchange | resume-poll | by-identity)
│   ├── app-to-app-linking.md      # Authorize URL, PKCE, App Link redirect, assetlinks.json
│   ├── session-token-auth.md      # Bearer auth on /users/me*, extended GET /users/me payload
│   └── analytics-events.md        # The 15 connect-journey events + parameter enums
├── checklists/requirements.md     # Existing
└── tasks.md                       # Phase 2 (/speckit.tasks — not created by /speckit.plan)
```

### Source Code (repository root)

```text
src/FoodManager.Shared/Models/
├── ConnectAttempt.cs                 # NEW — Nonce (PK), CodeChallenge, OriginatingListId?, InitiatingGoogleSubject?, UserAccountId?, CreatedAt, ExpiresAt, ConsumedAt?
└── AppSessionToken.cs                # NEW — Id, UserAccountId, TokenHash (unique), CreatedAt, LastSeenAt, RevokedAt?

src/FoodManager.Api/
├── Controllers/
│   ├── LinkStatusController.cs       # NEW — POST /link-status (attempt), POST /link-status/poll (3 modes), GET /alexa/linked (App Link landing page)
│   ├── OAuthController.cs            # CHANGED — carries the app nonce through Amazon->Google->Amazon; on token issuance, resolves the ConnectAttempt and binds UserAccountId; PKCE verification
│   ├── UserAccountsController.cs     # CHANGED — accepts Authorization: Bearer app session token alongside googleIdToken; GET /users/me gains connected/voiceListId
│   └── AlexaController.cs            # UNCHANGED (spec 007 voice behaviour is out of scope)
├── Services/
│   ├── IConnectAttemptRepository.cs / SqliteConnectAttemptRepository.cs      # atomic single-consumption, mirrors SqliteAuthorizationCodeRepository
│   └── IAppSessionTokenRepository.cs / SqliteAppSessionTokenRepository.cs    # hashed issue/lookup/revoke, mirrors SqliteAlexaOAuthTokenRepository
├── wwwroot/.well-known/assetlinks.json   # NEW — Android App Link verification for the redirect host
└── Program.cs                        # registers the two new repositories; serves .well-known

tests/FoodManager.Api.Tests/
├── LinkStatusControllerTests.cs              # NEW — redirect-exchange, resume-poll pending->complete, by-identity, expired nonce, wrong PKCE
├── SqliteConnectAttemptRepositoryTests.cs    # NEW — single-consumption race, 15-min expiry
├── SqliteAppSessionTokenRepositoryTests.cs   # NEW — hash lookup, revoke
├── UserAccountsControllerTests.cs            # CHANGED — bearer-token auth path, extended status payload
└── OAuthControllerTests.cs                   # CHANGED — nonce pass-through, ConnectAttempt binding

src/FoodManager.Flutter/lib/
├── services/
│   ├── alexa_link_service.dart       # NEW — nonce + PKCE + authorize-URL build + launch (injectable UrlLauncher seam)
│   ├── alexa_connection_service.dart # NEW — the single source of truth: ValueNotifier<VoiceLinkStatus?>, foreground resume-poll, 1h window, offline last-known
│   ├── session_token_store.dart      # NEW — flutter_secure_storage wrapper (injectable seam)
│   ├── analytics_service.dart        # NEW — consent gate + the 15 events (injectable AnalyticsSink seam)
│   ├── household_repository.dart     # CHANGED — VoiceLinkStatus extended; bearer auth; linkStatus(nonce/code) call
│   ├── settings_service.dart         # CHANGED — analyticsEnabled (default true), disclosureSeen
│   └── app_services.dart             # CHANGED — wires the four new services, all test-overridable
├── pages/
│   ├── alexa_connect_flow.dart       # NEW — intro, in-progress, didn't-finish, success states
│   ├── alexa_fallback_wizard_page.dart  # NEW — sign-in-first wizard (hidden path)
│   ├── alexa_troubleshooting_page.dart  # NEW — also reachable from Settings (FR-022)
│   ├── alexa_reconciliation_card.dart   # NEW — adopt-new vs re-link-as-current
│   ├── analytics_disclosure.dart     # NEW — first-run one-line notice + "Got it"
│   ├── list_actions_sheet.dart       # CHANGED — the four-state drawer matrix
│   ├── lists_home_page.dart          # CHANGED — binds to AlexaConnectionService, drops its own fetch
│   ├── shopping_list_page.dart       # CHANGED — same
│   ├── settings_page.dart            # CHANGED — Alexa section, ACCOUNT section, sign-out block, Privacy toggle
│   └── ...
└── main.dart                         # CHANGED — Firebase.initializeApp, FirebaseAnalyticsObserver on the navigator, app-lifecycle hook driving the resume-poll

src/FoodManager.Flutter/android/app/
├── src/main/AndroidManifest.xml      # CHANGED — App Link intent-filter (autoVerify), analytics adid/ad-personalization disabled
├── google-services.json              # NEW (gitignored? no — required for release builds; contains no secret)
└── build.gradle                      # CHANGED — google-services plugin

deploy/store-listing/
├── data_safety_export.csv            # NEW — Play data-safety declaration incl. analytics
└── descriptions.md                   # CHANGED — analytics disclosure line

.specify/memory/constitution.md       # CHANGED — v2.0.0 -> v2.1.0 (Principle IV amendment)
```

**Structure Decision**: Existing three-project layout, unchanged. `LinkStatusController` is
deliberately separate from `OAuthController`: the latter serves Amazon's OAuth contract (which
must not evolve casually), the former serves the Flutter app's own polling and session-token
issuance — the same separation-of-audience reasoning spec 007 used to split `OAuthController` from
`UserAccountsController`. The four new Flutter services are separate rather than one "Alexa
service" because they have genuinely different test seams (a URL launcher, an HTTP status poller,
secure storage, an analytics sink) and different lifetimes.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|--------------------------------------|
| New Flutter dependency: `flutter_secure_storage` | FR-012 requires a long-lived bearer credential that grants ongoing account write access. The repo's `JsonStore`/`shared_preferences` write plaintext into app-private storage. | Storing it in `JsonStore` was considered and rejected: a rooted device or an ADB/cloud backup leaks a credential with no short expiry. Hand-rolling an Android Keystore platform channel is exactly the crypto plumbing YAGNI already declined to hand-roll for `Google.Apis.Auth` and `google_sign_in`. |
| New Flutter dependencies: `firebase_core` + `firebase_analytics` | FR-036/FR-040 require app-wide anonymous analytics with a reconstructable connect funnel and automatic screen views. | Extending `ErrorReportingService`/Application Insights was considered — it is error telemetry with no funnel or retention tooling, and would route product analytics through the error outbox. Building an own event endpoint means an ingestion + query surface for one funnel. Third-party vendors (PostHog/Amplitude) add an account and a paid tier for no gain at this scale. |
| New Flutter dependency: `url_launcher` | The primary flow must hand off to the *Alexa app* (and the fallback to the skill store) via an Android `ACTION_VIEW` intent, and must be able to detect that the hand-off cannot start (`canLaunchUrl`) to trigger the fallback (FR-017). | `dart:io`/`HttpClient` cannot start an Android intent, and an in-app webview would host Amazon's page rather than hand off — defeating App-to-App entirely (research.md §1/§2). A hand-rolled `MethodChannel` would reimplement the package's whole surface for one call. |
| Second security-sensitive subsystem (nonce + PKCE + session token) | Correlating an OAuth flow that transits two other apps, and acting as the user afterwards without re-authenticating, cannot be done without both. | Redirect-only correlation was rejected because it is the known-broken case this feature exists to fix; nonce-without-PKCE was rejected because the nonce identifies the attempt but not the app instance, and it travels through two third-party apps. |

*Amending the constitution to v2.1.0 is governance, not a complexity violation — it is tasked
explicitly and carries its written rationale (research.md §11).*
