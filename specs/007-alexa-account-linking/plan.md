# Implementation Plan: Alexa Account Linking

**Branch**: `007-alexa-account-linking` | **Date**: 2026-07-24 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/007-alexa-account-linking/spec.md`

## Summary

Let a user sign in to the Food Manager app with Google, pick exactly one of their own lists (shared or not) as their "voice list," and link an Amazon Alexa account to that identity via Amazon's official OAuth 2.0 account-linking mechanism — so `AlexaController`'s `AddItemIntent`/`EditItemIntent`/`DeleteItemIntent` resolve to that specific person's list instead of today's single hard-coded global list. The server becomes a small, purpose-built OAuth 2.0 authorization server: a hosted `/oauth/authorize` page federates login to Google (reusing the same ID-token verification the app itself uses), then issues its own short-lived authorization code and, after Amazon exchanges it, its own opaque access/refresh tokens — mirroring the atomic single-use, time-limited code pattern `SqliteInviteRepository` already implements for household invites, rather than adopting a full OAuth-server framework. Voice-list designation reuses the existing household/membership infrastructure from list-sharing (005) and multi-list (006) as-is: designating a list promotes it to server-authoritative through the same `IHouseholdRepository`/`IHouseholdShoppingDataFactory` path invite-generation already uses, and the signed-in Google identity becomes an additional `Membership` row on that household (populated with the user's Google name, satisfying the members-drawer display requirement) — no schema change to `Household`/`Membership` is needed, only a new caller. `AlexaController` swaps its single global repositories for the existing per-household factory, resolving which household from the caller's OAuth access token instead of a fixed path. `GoogleController` (the unrelated Google Actions webhook integration) and the existing device/invite-code sharing flow are untouched.

## Technical Context

**Language/Version**: C# / .NET 10 (`FoodManager.Api`, `FoodManager.Shared`); Dart 3.3+ / Flutter (`FoodManager.Flutter`)

**Primary Dependencies**: **New** — `Google.Apis.Auth` (.NET, official Google client library: ID-token validation via `GoogleJsonWebSignature.ValidateAsync` and the authorization-code↔token exchange via `GoogleAuthorizationCodeFlow`, research.md §1) on the server; `google_sign_in` (Flutter, official package) on the client for in-app Google sign-in. Existing, reused unchanged: `sqlite-net-pcl` (three new tables via the same pattern as `Household`/`Membership`/`Invite`); `Alexa.NET` (`Session.User.AccessToken`, `TellWithLinkAccountCard` — both already present in the package, research.md §2); `IHouseholdShoppingDataFactory`/`IHouseholdRepository`/`IMembershipRepository` (005/006, unchanged interfaces); existing `AppServices` constructor-injection bundle client-side.

**Storage**: Server: three new SQLite tables in the existing `households.db` (`UserAccount`, `AuthorizationCode`, `AlexaOAuthToken` — data-model.md) via the same `sqlite-net-pcl` pattern as `Household`/`Membership`/`Invite`; no schema change to those three existing tables. A voice-designated local-only list is promoted to server-authoritative through the existing per-household JSON directory (`Data/households/{householdId}/`) — same mechanism as sharing, not a new storage path. Client: a new small `google_account.json` document (via existing `JsonStore`) holds the signed-in Google identity (id token / refresh state managed by the `google_sign_in` plugin itself, not hand-rolled).

**Testing**: xUnit (`tests/FoodManager.Api.Tests`), Moq-mocked dependencies — matching `AlexaControllerTests`'/`SqliteInviteRepositoryTests`' existing style (no `WebApplicationFactory`/integration host is used anywhere in this test project today; not introduced here either). `flutter_test` (`src/FoodManager.Flutter/test`) for the new sign-in service and settings/list-actions UI, mirroring `test/` structure. Test-first per constitution Principle III.

**Target Platform**: Existing targets, unchanged — ASP.NET Core server (any .NET 10 host) and Android (Flutter, v1 scope).

**Project Type**: Mobile app (Flutter) + coordinating API (ASP.NET Core), matching the repo's existing three-project layout — not a fresh structural choice.

**Performance Goals**: Sign-in-to-linked-Alexa-account completes in under 3 minutes (SC-001). A disconnected/reset link stops accepting voice requests within 1 minute (SC-004) — checked synchronously against `AlexaOAuthToken.RevokedAt` on every intent request, no propagation delay to design for.

**Constraints**: Zero server/network calls for a list that stays local-only and is never voice-designated or shared (constitution Principle IV, unchanged). Voice-list designation MUST NOT require sharing with another person (FR-003) — reuses the promote-to-household path, not the invite/redeem path. Access and refresh tokens are stored hashed (SHA-256), never in plaintext (a deliberate departure from the invite code's plaintext storage — an invite code is a short-lived, low-value, single-redemption secret; a bearer token is long-lived and directly grants ongoing write access, so it gets the stronger treatment, research.md §4). `GoogleController`/its webhook shared-secret auth is a same-named but otherwise unrelated integration (Google *Actions* voice webhook, not Google *Sign-In*) — explicitly not touched, and called out to avoid confusion between the two uses of "Google" in this codebase (research.md §5).

**Scale/Scope**: Single-user-account scale (each `UserAccount` designates exactly one list) — no need for token-store sharding or a heavier auth framework. 5 user stories, roughly 3 new server-side tables, 2 new controllers (`OAuthController`, `UserAccountsController`), 1 changed controller (`AlexaController`), 2 changed Flutter pages (`settings_page.dart`, `list_actions_sheet.dart`), 1-2 new Flutter services.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Flutter, Android-First** — PASS. All new UI (Google sign-in entry point, "Set as Alexa voice list" action, disconnect control) is Flutter/Android. `FoodManager.Api` gains only the coordination this feature needs (OAuth endpoints, voice-list designation, token-scoped `AlexaController` routing) — it does not become a second client, matching the constitution's explicit carve-out for voice-assistant integrations.
- **II. Repository/Service Separation** — PASS. New client logic lives in `lib/services` (a Google sign-in wrapper, extended `household_repository.dart` for voice-list designation and disconnect); `lib/pages` (`settings_page.dart`, `list_actions_sheet.dart`) bind only, calling those services. No state-management or DI package is introduced — `google_sign_in` is a plugin, not a state-management framework, and slots into the existing constructor-built `AppServices` bundle. Server-side, new `IUserAccountRepository`/`IAuthorizationCodeRepository`/`IAlexaOAuthTokenRepository` (SQLite-backed) mirror the existing repository-interface convention exactly.
- **III. Test-First** — PASS (process gate, enforced at `/speckit.tasks` + `/speckit.implement`): OAuth authorize/token endpoints (including the atomic single-use code redemption and expired/revoked-token rejection cases), voice-list designation (including the "promote a never-shared list" and "attach to an already-shared household" branches from Clarifications), the token-scoped `AlexaController` routing (linked/unlinked/linked-but-no-list-yet cases per FR-016), and the new Flutter sign-in/designation UI all get failing tests before implementation.
- **IV. Local-First by Default, Opt-In Server Sync** — PASS. A list stays local-only and network-free until its owner takes an explicit action — either the existing "share with another person" (unchanged) or this feature's new "designate as voice list" — matching the principle's own language precisely; this feature is the second concrete instance of that opt-in trigger, not an exception to it. Categorisation stays on-device, untouched.
- **V. Simplicity and YAGNI** — **PASS, with two documented exceptions**: `Google.Apis.Auth` (.NET) and `google_sign_in` (Flutter) are new dependencies, justified by the same reasoning 005 used for `signalr_netcore` — ID-token cryptographic verification and OAuth code/token exchange are protocol machinery that should not be hand-rolled (research.md §1). Everything else reuses existing patterns: the OAuth authorization code is a SQLite table redeemed with the exact atomic-conditional-`UPDATE` technique `SqliteInviteRepository` already uses (research.md §3) rather than adopting a full OAuth-server framework (OpenIddict, evaluated and rejected — research.md §1); voice-list designation reuses `IHouseholdRepository`/`IHouseholdShoppingDataFactory`/`IMembershipRepository` unchanged; `AlexaController` reuses the per-household repository factory and the household-scoped `ShoppingHub` overloads 005 already built, rather than inventing a new sync path.

**Deviation flagged for review**: this is the first feature to give `FoodManager.Api` a real authentication/authorization surface (it has none today — membership is device-ID trust only, an accepted risk explicitly scoped to 005/FR-013). Building even a minimal OAuth authorization server is new-subsystem-level complexity and should get focused security review in code review, not treated as routine, the same way 005 flagged `ShoppingHub`'s shift to a real per-household role.

## Project Structure

### Documentation (this feature)

```text
specs/007-alexa-account-linking/
├── plan.md                          # This file (/speckit.plan command output)
├── research.md                      # Phase 0 output (/speckit.plan command)
├── data-model.md                    # Phase 1 output (/speckit.plan command)
├── quickstart.md                    # Phase 1 output (/speckit.plan command)
├── contracts/
│   ├── oauth-account-linking.md     # GET /oauth/authorize, GET /oauth/google-callback, POST /oauth/token
│   ├── user-voice-list-api.md       # POST /users/me/voice-list, DELETE /users/me/alexa-link, GET /users/me
│   └── alexa-intents-v2.md          # AlexaController behavior change: token-scoped household resolution
└── tasks.md                         # Phase 2 output (/speckit.tasks command - NOT created by /speckit.plan)
```

### Source Code (repository root)

```text
src/FoodManager.Shared/
└── Models/
    ├── UserAccount.cs                  # Id, GoogleSubject, Email, Name, DesignatedHouseholdId?, CreatedAt (sqlite-net-pcl attributes, mirrors Household.cs)
    ├── AuthorizationCode.cs            # Code, UserAccountId, RedirectUri, CreatedAt, ExpiresAt, RedeemedAt (mirrors Invite.cs)
    └── AlexaOAuthToken.cs              # Id, UserAccountId, AccessTokenHash, RefreshTokenHash, AccessTokenExpiresAt, CreatedAt, RevokedAt

src/FoodManager.Api/
├── Controllers/
│   ├── OAuthController.cs              # GET /oauth/authorize (redirects to Google), GET /oauth/google-callback (Google → our code), POST /oauth/token (Amazon-facing, authorization_code + refresh_token grants)
│   ├── UserAccountsController.cs       # POST /users/me/voice-list (Google-ID-token-authenticated), DELETE /users/me/alexa-link, GET /users/me
│   └── AlexaController.cs              # CHANGED — resolves householdId from the Bearer access token instead of using the fixed global repositories; FR-007/FR-016-distinct LinkAccount-card responses when unlinked / linked-with-no-list
├── Services/
│   ├── IUserAccountRepository.cs / SqliteUserAccountRepository.cs
│   ├── IAuthorizationCodeRepository.cs / SqliteAuthorizationCodeRepository.cs   # atomic conditional-redeem, mirrors SqliteInviteRepository
│   ├── IAlexaOAuthTokenRepository.cs / SqliteAlexaOAuthTokenRepository.cs      # hashed lookup, issue/rotate/revoke
│   ├── GoogleIdentityService.cs        # wraps Google.Apis.Auth: ValidateAsync (ID token) + GoogleAuthorizationCodeFlow (server-side code exchange)
│   └── HouseholdShoppingDataFactory.cs # unchanged — reused as-is for voice-list-designated households
└── Program.cs                          # registers the three new repositories + GoogleIdentityService; Google/Alexa OAuth client id+secret read from configuration (appsettings + user-secrets, same pattern as ApplicationInsights connection string)

tests/FoodManager.Api.Tests/
├── OAuthControllerTests.cs             # authorize redirect shape, google-callback → code issuance, token endpoint grant handling, code single-use/expiry (mirrors SqliteInviteRepositoryTests' race/expiry cases)
├── UserAccountsControllerTests.cs      # voice-list designation (never-shared list vs. already-shared household branches), disconnect
├── SqliteUserAccountRepositoryTests.cs
├── SqliteAuthorizationCodeRepositoryTests.cs
├── SqliteAlexaOAuthTokenRepositoryTests.cs
└── AlexaControllerTests.cs             # CHANGED — linked/unlinked/linked-no-list-yet cases replace the single-global-list assumptions

src/FoodManager.Flutter/lib/
├── models/
│   └── google_account.dart             # NEW — signed-in Google identity cache (email, name; id token itself stays in google_sign_in's own managed state, not duplicated here)
├── services/
│   ├── google_sign_in_service.dart     # NEW — thin wrapper around the google_sign_in plugin; exposes current account + signIn()/signOut()
│   ├── household_repository.dart       # CHANGED — adds designateVoiceList()/disconnectAlexa() calling the new user-voice-list-api endpoints with the current Google ID token
│   └── app_services.dart               # wires google_sign_in_service.dart alongside the existing services, same plain-constructor pattern
├── pages/
│   ├── settings_page.dart              # CHANGED — new "ALEXA" section: sign in/out with Google, shows link status, "Disconnect Alexa" when linked
│   └── list_actions_sheet.dart         # CHANGED — owner-only "Set as Alexa voice list" action alongside existing Share/Delete, only shown when signed in
└── ...

src/FoodManager.Flutter/test/
├── services/
│   ├── google_sign_in_service_test.dart
│   └── household_repository_test.dart  # CHANGED — designateVoiceList()/disconnectAlexa() coverage
└── pages/
    ├── settings_page_test.dart          # CHANGED — Alexa section states (signed out / signed in, no list / signed in, linked)
    └── list_actions_sheet_test.dart     # CHANGED — "Set as Alexa voice list" visibility (owner + signed-in only)
```

**Structure Decision**: Follows the existing three-project layout (`FoodManager.Shared` models, `FoodManager.Api` controllers/services, `FoodManager.Flutter` lib/services) — no new project or module. `UserAccount`/`AuthorizationCode`/`AlexaOAuthToken` live in `FoodManager.Shared/Models` alongside `Household`/`Membership`/`Invite` for consistency with the project's established model placement. `OAuthController` is deliberately separate from `UserAccountsController`: the former serves Amazon's browser/server-to-server OAuth exchange (unauthenticated except by the OAuth artifacts themselves — codes, client secret), the latter serves the Flutter app's own authenticated calls (Google ID token per request) — mixing the two into one controller would blur which endpoints are part of the public OAuth contract Amazon depends on versus which are free to evolve with the app.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|---------------------------------------|
| New .NET dependency: `Google.Apis.Auth` | Server must verify Google ID tokens (signature, issuer, audience, expiry) and perform the authorization-code↔token exchange with Google as an upstream identity provider — both are security-critical crypto/protocol operations. | Hand-rolling JWKS fetch/cache and JWT signature verification was considered — rejected as reimplementing exactly the class of protocol/crypto machinery 005 already declined to hand-roll for SignalR; a subtle bug here (e.g., skipping audience validation) is a real account-takeover risk, unlike routine CRUD code. |
| New Flutter dependency: `google_sign_in` | The app needs an in-app "Sign in with Google" flow producing a verifiable ID token, on Android. | Implementing Google's OAuth flow by hand via `dart:io`/a webview was considered — rejected for the same reason as the server-side pick: it's the officially maintained package for exactly this, actively used by essentially every Flutter app that needs Google sign-in, and avoids hand-rolling PKCE/redirect handling on-device. |

*Hand-rolling the OAuth authorization server itself (rather than adopting OpenIddict or similar) is a deliberate simplicity choice, not a violation — see research.md §1 for the full comparison.*
