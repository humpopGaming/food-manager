# Research — 030 Multi-provider sign-in and identity

Phase 0 decisions. Market evidence is in `market-research.md`; this file records the technical choices. Each entry: decision, rationale, alternatives.

## R1. Where identity lives: a sign-in methods record, not more columns

- **Decision**: New `SignInMethod` record keyed by `(Provider, Subject)` → `UserAccountId`. `UserAccount.GoogleSubject` stays (read-only in practice, written only for brand-new Google accounts so an old-shape reader still works) until a later release removes it.
- **Rationale**: Issue's "identities table"; one lookup shape for every provider; per-method deletion is a row delete; merge is re-pointing rows.
- **Alternatives**: a column per provider on `UserAccount` (rejected: grows with every provider, no per-method email, awkward deletion).

## R2. DynamoDB layout (single table, no new GSI)

- **Decision**: Two items per method, written in one `TransactWriteItems`:
  - lookup item `PK = SIGNIN#{provider}#{subject}`, `SK = META`, attributes `UserAccountId`, `Email?`, `AddedAt` — written with `attribute_not_exists(PK)`.
  - listing item `PK = USER#{userAccountId}`, `SK = SIGNIN#{provider}#{subject}`, same attributes.
  First-time sign-in creates the `USER#…/META` account item in the same transaction. A `TransactionCanceledException` on the lookup condition means another request won the race: re-read the lookup item and return that account (FR-003, also fixes the `RELEASE-CHECKLIST.md` §0 race for new sign-ins).
- **Rationale**: `GetItem` lookup by method, `Query PK=USER#… begins_with(SK,'SIGNIN#')` to list an account's methods; no GSI change (Terraform for the core table is untouched).
- **Alternatives**: a GSI on `UserAccountId` (rejected: needs a table change applied by the maintainer and adds eventual consistency to the merge path).

## R3. SQLite layout

- **Decision**: New table `SignInMethod(Provider, Subject, UserAccountId, Email, AddedAt)` with a unique index on `(Provider, Subject)` and an index on `UserAccountId`. Insert in a transaction; on unique-constraint failure re-read and return the winner.
- **Rationale**: Mirrors DynamoDB semantics so the existing interface-level contract tests (`*ContractTests.cs`) cover both.

## R4. Migration of existing Google accounts

- **Decision**: Two parts, both idempotent:
  1. **Lazy read-through** in `GetOrCreateBySignInAsync(provider: google, …)`: if no `SignInMethod` exists for the Google subject, fall back to the existing Google-subject lookup (GSI3 / unique column); if found, write the `SignInMethod` (conditional put, ignore "already exists") and return that account. Guarantees no user is ever treated as new, even before the backfill runs.
  2. **Backfill command**: `tools/backfill-sign-in-methods` (a small console project in the solution, sharing the repository classes) that scans `UserAccount`s with a non-empty `GoogleSubject` and writes missing `SignInMethod` rows. Run by the maintainer against dev, then prod, after the API deploy (`RELEASE-CHECKLIST.md`). Safe to re-run.
- **Rationale**: The lazy path makes deploy order irrelevant; the backfill makes `GET /users/me/sign-in-methods` complete for accounts that have not signed in since.
- **Alternatives**: a startup migration inside the Lambda (rejected: a full scan on cold start in a Lambda is slow and repeated); backfill only (rejected: a window where an old user looks new).

## R5. App session token after sign-in

- **Decision**: Every successful sign-in returns the existing app session token (`IAppSessionTokenRepository.IssueAsync(accountId, deviceId)`), so all later calls use `Authorization: Bearer`. Google in the app also exchanges its ID token for a session token through `POST /auth/google` (new), while old apps keep sending `googleIdToken` on existing endpoints.
- **Rationale**: One credential type for every provider; `UserAccountsController.ResolveAccountAsync` already prefers the bearer.

## R6. Microsoft and Amazon: server-side web flow, app via browser tab

- **Decision**: The server runs the OAuth 2.0 authorization-code flow for Microsoft (consumers tenant, `openid email profile`, subject = ID-token `sub`) and Amazon (Login with Amazon, `profile`, subject = profile `user_id`), holding the client secrets. Both the Alexa linking page and the app use this one flow. The app opens `GET /auth/web/{provider}/start?purpose=app&code_challenge=…` in a browser tab via `flutter_web_auth_2`; the server's callback redirects to `com.humpopgaming.foodmanager.auth://callback?handoff=…`; the app redeems the handoff with `POST /auth/handoff` plus its PKCE `code_verifier`.
- **Rationale**: One provider integration per provider, used by both the linking page and the app, so Amazon ids come from one security profile through one code path (best chance the R8 spike passes). No provider SDK in the app. PKCE on the handoff stops another app that registers the same scheme from redeeming it. `flutter_web_auth_2` is the one new client dependency (justified: Constitution V; `url_launcher` cannot capture the redirect).
- **Alternatives**: native Microsoft MSAL and Amazon LWA Android SDKs (rejected: two SDKs, two reviews, and the Alexa linking page still needs the server flow); `flutter_appauth` with public clients (rejected: duplicates the server flow and still needs the server to verify tokens).

## R7. Email one-time code

- **Decision**: `POST /auth/email/start {email, requestId}` → 202 (always the same body whether or not the address is known, to avoid enumeration); `POST /auth/email/verify {email, code, deviceId}` → session token. 6 digits from a CSPRNG, stored as HMAC-SHA256 (keyed with a server secret) of `normalisedEmail|code`, 10 min expiry, 5 attempts, single use. Rate limits: 5/address/hour, 20/IP/hour (source IP from API Gateway's `X-Forwarded-For` first hop / `RequestContext`), 60 s resend cooldown; counters are TTL'd items (`RATE#…`). Same `requestId` within 10 min returns 202 without sending. Sender abstraction `IEmailCodeSender` with `SesEmailCodeSender` (AWS SDK `AmazonSimpleEmailServiceV2`) and `DevCodeSink` (in-memory, Development only) exposing `GET /dev/email-codes/latest?email=` — the controller is registered only when `IHostEnvironment.IsDevelopment()`.
- **Daily wrong-guess caps (review round 3)**: wrong guesses are counted per (address, client IP or IPv6 /64) at 15 a day and per address across all sources at 50 a day. Per source, so one caller who spends its budget only locks **itself** out of that address, never the address's owner; the 50/day backstop keeps the overall guessing bound small (about 1.8% a year to hit a six-digit code) for an attacker rotating IP addresses. A caller whose IP cannot be resolved skips the per-source cap (never one shared bucket) and is held by the backstop. At either cap even the right code is refused until the UTC day rolls over, and the app and the Alexa linking page say "Too many tries. Try again tomorrow, or use another sign-in method."
- **Accepted residual risk**: an attacker with many IP addresses (more than 3 sources, each at its 15) who targets one address can still reach the 50/day backstop and lock that address out of **email** sign-in for the rest of the UTC day, repeatedly. The owner can still sign in with any other linked method (Google, Microsoft, Amazon) and Alexa tokens already issued are unaffected. Accepted because the alternative (no backstop) lets such an attacker keep guessing, and because the cost to the attacker is real (a send plus 50 verifies per day per target); revisit if it is ever seen in the logs (`Email code verify: address locked for the day.`). Also in `RELEASE-CHECKLIST.md` section 2c.
- **Rationale**: Gate 1 note 5. HMAC rather than plain hash so a leaked table does not let 10⁶ guesses recover codes trivially. The dev sink is the only way the device suite can sign in with no real inbox.
- **Alternatives**: magic links (rejected: need app links/verified domain, harder on slow networks), passwords (rejected by the issue).

## R8. LWA user_id stability spike (task T001, time-boxed one day)

- **Question**: Is LWA `user_id` the same for one Amazon customer when obtained (a) from the Alexa app's in-app browser during skill linking and (b) from the phone browser tab used by the app, both through our server with one security profile?
- **Method**: Create a throwaway LWA security profile (dev), run the server flow twice for the same Amazon login from the two contexts, log `user_id` hash prefixes, record the result here.
- **Design impact**: none required. Same → Amazon on both sides lands in one account directly. Different → the user merges (User Story 4), and the troubleshooting copy already covers it.
- **Result** (T001, 2026-10-10): **could not determine** by desk research. Method: web search of Amazon's Login with Amazon and account-linking documentation. It describes `user_id` as the unique id per customer under the `profile:user_id` scope (a customer id scoped to the security profile / vendor), and says nothing either way about the Alexa app's in-app browser versus a phone browser tab. No real Amazon login or Alexa app was used (the agent cannot run one), so the comparison itself is left to manual check M2. The design does not depend on it: if ids differ, the user merges (User Story 4). Troubleshooting copy already covers the different-sign-in case, so T034 needs no extra Amazon line yet.

## R9. Alexa linking page

- **Decision**: `GET /oauth/authorize` keeps its validation and pending-authorization step, then returns a server-rendered chooser page (`LinkingPage` HTML from an embedded template, styled with DESIGN.md tokens, no JS required) listing Amazon, Google, Microsoft, Email. Each option goes to `GET /auth/web/{provider}/start?purpose=alexa&pending={correlationId}`; the email option goes to a two-step form posted to `/auth/email/start` and `/auth/email/verify` with `purpose=alexa`. On success the server resolves the account via `GetOrCreateBySignInAsync` and finishes exactly as `GoogleCallback` does today (authorization code → redirect to Amazon). `/oauth/google-callback` stays as is (Google goes through it).
- **Rationale**: Gate 1 note 2. Existing tokens are untouched, so no re-link.

## R10. Polling by account

- **Decision**: `POST /link-status/poll` accepts `Authorization: Bearer <session token>` when `googleIdToken` is absent (bearer → account → same `BuildLinkedResponseAsync`). A request with `googleIdToken` behaves exactly as now. When the account is not linked but the caller is signed in, the response stays `not_linked` (no new field needed); the troubleshooting page's "linked to a different sign-in" hint is shown for `not_linked` after a user-initiated check.
- **Client**: `AlexaConnectionService.confirmLink` uses the bearer path when it has a session token, the Google path otherwise. Background refresh retries with exponential backoff (5 s → 5 min cap) on connectivity failure and never surfaces a message.

## R11. Merge

- **Decision**: Adding a method while signed in (`POST /users/me/sign-in-methods/…` variants: Google ID token, web handoff, email verify, each with Bearer) returns `201` when attached, or `409 {error: "belongs_to_other_account", mergeTicket, otherAccount: {email, methods:[provider…], alexaLinked, hasVoiceList}}`. The merge ticket is a 256-bit random value, stored hashed with `(currentAccountId, otherAccountId)`, 10-minute TTL, single use. `POST /users/me/merge {mergeTicket}` (Bearer must be the same current account) runs `AccountMergeService.MergeAsync(target, source)`: re-point sign-in methods, session tokens, Alexa tokens (only if target has none, else delete source's), voice-list designation (only if target has none), memberships (re-key `google:{sub}`/`account:{id}` keys of the source to the target's key); copy `GoogleSubject` to the target if the target has none; delete the source account. Idempotent per step so a retry after a partial failure completes the merge.
- **Rationale**: Gate 1 note 4: proof of both = current bearer + fresh sign-in of the other account. No email matching anywhere.

## R12. Membership key for non-Google accounts

- **Decision**: `VoiceMembershipKey(account)` = `google:{GoogleSubject}` when the account has one (unchanged for every existing account), else `account:{UserAccountId}`. Used by `EnsureGoogleMembershipAsync` (renamed `EnsureAccountMembershipAsync`) and `DeleteAccount`.

## R13. Client structure

- **Decision**: New `AuthService` (`lib/services/auth_service.dart`) owns sign-in state for all methods (`ValueNotifier<SignedInAccount?>`), session token storage via existing `SessionTokenStore`, and `signInWith(provider)`, `startEmailCode/verifyEmailCode`, `listMethods/addMethod/removeMethod`, `merge`. `GoogleSignInService` stays as the Google adapter used by `AuthService`. A `WebAuthClient` seam wraps `flutter_web_auth_2` so tests inject a fake; an `AuthApi` HTTP class (like `HouseholdRepository`) takes an injectable `http.Client` so the offline scenario can use a client that throws `SocketException`. Pages: `SignInPage` (method chooser + email steps), `LinkedSignInMethodsPage`, merge confirmation dialog; Settings swaps "Sign in with Google" for "Sign in". `AlexaConnectionService._ensureSignedIn` calls `AuthService` instead of Google directly.
- **Rationale**: Constitution II (pages bind; services own logic), no DI package.

## R14. Timeouts and error reporting

- **Decision**: All new client HTTP calls use a 15 s timeout. `SocketException`/`TimeoutException`/`http.ClientException` map to an `AuthOffline` result (message + Retry, not reported). Any other caught exception is reported via `ErrorReporter` with areas `auth.sign_in`, `auth.email_code`, `auth.methods`, `auth.merge`, `alexa.poll_by_account`, with no email/code/token in the report. Server logs use hashed method subjects and never log addresses or codes.

## R15. Infrastructure (written by the factory, applied by the maintainer)

- **Decision**: `infra/ses.tf` (SES v2 email identity for the sender, configuration set, IAM `ses:SendEmail` on the API Lambda role scoped to that identity); `infra/secrets.tf` adds `secret-foodmgr-microsoft-oauth-<env>`, `secret-foodmgr-amazon-lwa-<env>`, `secret-foodmgr-email-code-hmac-<env>` containers (values pushed by the maintainer, never via Terraform state); Lambda env vars `EmailCode__FromAddress`, `EmailCode__SesConfigurationSet`. `AwsSecretsConfiguration` folds the new secrets into config. The factory never runs `terraform apply`; the steps go in `RELEASE-CHECKLIST.md`.
