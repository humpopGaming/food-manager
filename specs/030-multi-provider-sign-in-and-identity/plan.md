# Implementation Plan: Multi-provider sign-in and identity

**Branch**: `030-multi-provider-sign-in-and-identity` | **Date**: 2026-10-10 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/030-multi-provider-sign-in-and-identity/spec.md`

## Summary

Make the server account provider-independent with a `SignInMethod` record `(provider, subject) → UserAccountId` on both storage backends, migrate existing Google accounts (lazy read-through plus a re-runnable backfill), and add Microsoft (personal), Amazon (Login with Amazon) and email one-time-code sign-in. Every sign-in returns the existing app session token. Microsoft and Amazon run as a server-side OAuth flow shared by the app (browser tab + PKCE-bound handoff) and the Alexa linking page, which becomes a method chooser (Amazon first) behind the unchanged `/oauth/authorize`. The app checks the Alexa link by account (bearer on `POST /link-status/poll`). Adding a method that belongs to another account yields a merge ticket; `POST /users/me/merge` merges after proof of both. Settings gets "Linked sign-in methods". Everything is additive for the live app version. Details and alternatives: [research.md](research.md).

## Technical Context

**Language/Version**: C# / .NET 10 (`FoodManager.Api`, `FoodManager.Shared`); Dart ^3.3 / Flutter (`src/FoodManager.Flutter`)

**Primary Dependencies**: existing ASP.NET Core, AWSSDK.DynamoDBv2, sqlite-net-pcl, Google.Apis.Auth; **new** `AWSSDK.SimpleEmailV2` (server, SES send), `System.IdentityModel.Tokens.Jwt`/`Microsoft.IdentityModel.Protocols.OpenIdConnect` for Microsoft ID-token validation (check in T023 whether it is already referenced transitively; add the package only if missing); **new** `flutter_web_auth_2` (client, browser-tab OAuth with callback capture)

**Storage**: DynamoDB single table (prod/dev) and SQLite (local), selected by `Storage:Backend`; new items/tables per [data-model.md](data-model.md); no table or GSI changes

**Testing**: xUnit incl. `*ContractTests.cs` over both backends (DynamoDB Local); `flutter test`; new device suite `integration_test/multi_provider_sign_in_and_identity_test.dart` on `FoodManager_API35` against the branch API run locally

**Target Platform**: Android (Flutter app); AWS Lambda + API Gateway HTTP API (API)

**Project Type**: mobile app + API

**Performance Goals**: sign-in round trips feel immediate on a normal connection; every new client call times out at 15 s

**Constraints**: offline-capable list (no new network dependency in the list path); additive API only; no PII in logs/reports; infra applied by the maintainer only

**Scale/Scope**: tens of testers now; ~10 new endpoints, 4 new server repositories (both backends), 3 new app screens, 1 new device suite

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Principle | Status | Notes |
|---|---|---|
| I. Flutter, Android-first; API coordinates | PASS | Server handles identity, which a device cannot do alone; no iOS work (Apple deferred). |
| II. Repository/service separation; no DI/state package | PASS | `AuthService`, `AuthApi`, `WebAuthClient` in `lib/services`, wired in `AppServices`; pages bind only. |
| III. Test-first | PASS | tasks.md: device suite written red first (T002), then each unit/contract test before its implementation. |
| IV. Local-first, opt-in sync | PASS | Sign-in stays optional; no list data moves to the server because of sign-in; email address stored only for users who choose the email method (Gate 1 note 5). |
| V. YAGNI | PASS with justification | Two new dependencies (`flutter_web_auth_2`, `AWSSDK.SimpleEmailV2`), each the minimum for a required provider. No generic "identity provider" plugin framework: one small server class per provider. |

Re-check after Phase 1: PASS (no new violations; see Complexity Tracking for the one judgement call).

## Project Structure

### Documentation (this feature)

```text
specs/030-multi-provider-sign-in-and-identity/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/auth-api.md
├── checklists/requirements.md
├── market-research.md
└── tasks.md
```

### Source Code (repository root)

```text
src/FoodManager.Shared/Models/
├── UserAccount.cs                 # GoogleSubject -> string? (kept readable)
└── SignInMethod.cs                # new

src/FoodManager.Api/
├── Controllers/
│   ├── AuthController.cs          # new: /auth/google, /auth/email/*, /auth/web/*, /auth/handoff
│   ├── SignInMethodsController.cs # new: /users/me/sign-in-methods*, /users/me/merge
│   ├── DevEmailCodesController.cs # new, Development only
│   ├── LinkStatusController.cs    # + bearer path
│   ├── OAuthController.cs         # /oauth/authorize -> chooser; Google resolves via SignInMethod
│   └── UserAccountsController.cs  # Google path via SignInMethod; membership key helper; delete removes methods
├── Services/
│   ├── ISignInMethodRepository.cs + Sqlite*/DynamoDb*      # new
│   ├── IEmailCodeRepository.cs + Sqlite*/DynamoDb*          # new (codes + rate counters)
│   ├── IWebAuthHandoffRepository.cs + Sqlite*/DynamoDb*     # new (handoffs, web state, merge tickets)
│   ├── IUserAccountRepository.cs  # + GetOrCreateBySignInAsync (race-safe), legacy Google fallback
│   ├── IAppSessionTokenRepository.cs / IAlexaOAuthTokenRepository.cs / IMembershipRepository.cs  # + Reassign/Rekey
│   ├── EmailCodeService.cs, IEmailCodeSender.cs, SesEmailCodeSender.cs, DevCodeSink.cs
│   ├── MicrosoftIdentityProvider.cs, AmazonIdentityProvider.cs  # server-side OAuth code exchange + subject
│   ├── AccountMergeService.cs
│   └── LinkingPage.cs             # chooser + email form HTML (DESIGN.md tokens)
tools/backfill-sign-in-methods/    # new console project (in FoodManager.slnx)
infra/ses.tf, infra/secrets.tf, infra/lambda.tf, infra/iam.tf   # written here, applied by the maintainer

tests/FoodManager.Api.Tests/
├── SignInMethodRepositoryContractTests.cs, EmailCodeRepositoryContractTests.cs, WebAuthHandoffRepositoryContractTests.cs
├── UserAccountRepositoryContractTests.cs (+ race, legacy fallback), BackfillTests.cs
├── AuthControllerTests.cs, SignInMethodsControllerTests.cs, AccountMergeServiceTests.cs
├── EmailCodeServiceTests.cs, DevEmailCodesRegistrationTests.cs
└── LinkStatusControllerTests.cs, OAuthControllerTests.cs, UserAccountsControllerTests.cs (extended; existing tests unchanged = compat proof)

src/FoodManager.Flutter/
├── lib/services/auth_api.dart, auth_service.dart, web_auth_client.dart   # new
├── lib/services/alexa_connection_service.dart, app_services.dart, household_repository.dart  # wire AuthService; poll by account
├── lib/models/signed_in_account.dart                                     # new
├── lib/pages/sign_in_page.dart, linked_sign_in_methods_page.dart, merge_accounts_dialog.dart  # new
├── lib/pages/settings_page.dart, alexa_connect_flow.dart, alexa_troubleshooting_page.dart     # updated
├── android/app/src/main/AndroidManifest.xml   # flutter_web_auth_2 callback activity
├── integration_test/multi_provider_sign_in_and_identity_test.dart        # new device suite
└── test/services/*, test/pages/*                                         # mirrors lib/
```

**Structure Decision**: Existing mobile + API layout; no new projects except the small backfill tool.

## Phases (implementation order, mirrored in tasks.md)

0. **Spike** (T001): LWA `user_id` stability, recorded in research.md R8. No production code.
1. **Red device suite** (T002): the five quickstart scenarios, failing.
2. **Server identity core**: SignInMethod repos (both backends) → race-safe `GetOrCreateBySignInAsync` with legacy fallback → Google paths switched to it (existing tests prove compat) → backfill tool.
3. **Email code**: repos + service + dev sink + SES sender + endpoints.
4. **Session-based identity endpoints**: `/auth/google`, link-status bearer path, sign-in methods list/add/remove, account deletion removes methods, membership key helper.
5. **Merge**: tickets + `AccountMergeService` + endpoint.
6. **Web providers + linking page**: handoff/state repos, Microsoft and Amazon providers, `/auth/web/*`, `/auth/handoff`, chooser on `/oauth/authorize`, email form.
7. **Client**: `AuthApi` → `AuthService` → `SignInPage` → Settings → `LinkedSignInMethodsPage` + merge dialog → Alexa connect by account + new copy + troubleshooting hint → offline/backoff.
8. **Infra (written, not applied)** + `RELEASE-CHECKLIST.md` entries.
9. **Green**: device suite + all existing suites + `dotnet test` + `flutter test`.

## Risks

- LWA ids differ between contexts → merge covers it (spike records which).
- SES sandbox and missing custom domain (spec Open question 1) → dev works with verified addresses; prod email sign-in blocked until the maintainer finishes SES setup. The release checklist marks this as a release blocker for the email method only.
- Provider app registrations (Open question 6) are maintainer steps; until done, the Microsoft/Amazon buttons show "Not available yet" from a server config check (`GET /auth/providers` is not added; instead the start endpoint returns 503 and the app shows "This sign-in method isn't available right now").

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|---|---|---|
| Server-side OAuth for Microsoft/Amazon plus a browser-tab handoff, instead of native SDKs | The Alexa linking page must run these flows server-side anyway; sharing one flow keeps one integration per provider and one Amazon security profile | Native SDKs would add two Android SDKs and still need the server flow for linking |
