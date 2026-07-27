# Contract: OAuth Account Linking (`OAuthController`)

Amazon-facing endpoints implementing the OAuth 2.0 Authorization Code Grant (RFC 6749 §4.1) that Alexa's account-linking mechanism requires, federating authentication to Google (research.md §1, §2). No `[Authorize]`/cookie-session auth on these routes — they're gated entirely by the OAuth artifacts themselves (client id/secret, authorization codes, tokens).

## `GET /oauth/authorize`

Called by Amazon (opened in a webview inside the Alexa app) when the user chooses "Enable" then "Link Account" for the Food Manager skill.

**Query parameters** (all from Amazon, per its account-linking configuration): `client_id`, `redirect_uri`, `response_type=code`, `state`, `scope` (ignored — this skill has exactly one implicit scope).

**Behavior**: Validates `client_id` against the configured Alexa OAuth client id and `redirect_uri` against the configured allow-list of Amazon's published redirect URIs (`pitangui.amazon.com`, `layla.amazon.com`, `alexa.amazon.co.jp`, per Amazon's account-linking documentation). On success, redirects (302) to Google's OAuth consent screen (`accounts.google.com/o/oauth2/v2/auth`) with `scope=openid email profile`, our own `redirect_uri=/oauth/google-callback`, and a `state` value that encodes (server-side, keyed by a short-lived correlation id — not trusted client-side) the original Amazon `redirect_uri` + `state`, so they can be recovered after the Google hop.

**Failure**: Unrecognized `client_id` or `redirect_uri` → 400, does not redirect to Google (prevents open-redirect abuse).

## `GET /oauth/google-callback`

Google's redirect target after the user completes (or cancels) Google sign-in.

**Query parameters**: `code`, `state` (from Google); on cancellation, `error` instead of `code`.

**Behavior**:
1. `error` present → redirect to the original Amazon `redirect_uri` with `?error=access_denied&state={original Amazon state}` (US2 Acceptance Scenario 2).
2. Otherwise, exchange `code` with Google for tokens (`GoogleIdentityService`, using `GoogleAuthorizationCodeFlow`), then validate the returned ID token (`GoogleJsonWebSignature.ValidateAsync`) to extract `sub`/`email`/`name`.
3. Upsert `UserAccount` by `GoogleSubject` (create on first sign-in; update `Email`/`Name` on subsequent sign-ins in case the user's Google profile changed).
4. Mint a new `AuthorizationCode` (research.md §3) for this `UserAccount`, bound to the *original* Amazon `redirect_uri` recovered from `state`.
5. Redirect (302) to that Amazon `redirect_uri` with `?code={our code}&state={original Amazon state}`.

## `POST /oauth/token`

Called server-to-server by Amazon (not a browser redirect), per RFC 6749 §4.1.3 / §6.

**Body** (`application/x-www-form-urlencoded`, standard OAuth token-request shape):
- `grant_type=authorization_code`: `code`, `redirect_uri`, `client_id`, `client_secret`.
- `grant_type=refresh_token`: `refresh_token`, `client_id`, `client_secret`.

**Behavior (`authorization_code`)**:
1. Validate `client_id`/`client_secret` against configuration.
2. Redeem `code` via the atomic conditional update (research.md §1/§3); reject if already redeemed, expired, or not found → `400 { error: "invalid_grant" }`.
3. Reject if the redeemed code's stored `RedirectUri` ≠ the request's `redirect_uri` → `400 { error: "invalid_grant" }`.
4. Revoke any existing non-revoked `AlexaOAuthToken` for this `UserAccountId` (FR-005 — replaced, not duplicated), issue a new access token (1h TTL) + refresh token, store both hashed.
5. `200 { access_token, refresh_token, token_type: "Bearer", expires_in: 3600 }`.

**Behavior (`refresh_token`)**:
1. Validate `client_id`/`client_secret`.
2. Look up `AlexaOAuthToken` by hash of `refresh_token`; reject if not found or `RevokedAt` is set → `400 { error: "invalid_grant" }`.
3. Rotate the access token in place (new hash, new 1h expiry) on the same row (data-model.md).
4. `200 { access_token, token_type: "Bearer", expires_in: 3600 }` (refresh token unchanged — not rotated on every use, matching typical long-lived-refresh-token skill behavior).

**Errors**: All failures return the RFC 6749 §5.2 error-response shape (`error` field: `invalid_client`, `invalid_grant`, `unsupported_grant_type`), not the codebase's usual RFC 7807 problem-details shape — Amazon's OAuth client expects the standard OAuth error format on this specific endpoint, not this project's general API convention.
