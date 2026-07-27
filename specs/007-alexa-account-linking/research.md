# Phase 0 Research: Alexa Account Linking

## §1. OAuth authorization server: hand-roll vs. framework

**Decision**: Hand-roll two focused endpoints (`/oauth/authorize`, `/oauth/token`) plus a Google-callback hop, backed by three small SQLite tables, reusing the exact atomic single-use-code pattern `SqliteInviteRepository` already implements (§3). Use `Google.Apis.Auth` only for the parts that are genuinely cryptographic: verifying Google's ID token and performing the code↔token exchange with Google.

**Rationale**:
- The actual OAuth surface this feature needs is narrow: one static client (Amazon's Alexa account-linking service, with fixed, published redirect URIs), two grant types (`authorization_code`, `refresh_token`), no dynamic client registration, no scopes negotiation beyond a single implicit scope. This is a small fraction of what a general-purpose authorization-server framework supports.
- `SqliteInviteRepository` already solved the structurally identical problem — a single-use, time-limited, server-issued code redeemed via an atomic conditional `UPDATE` (`WHERE Code = ? AND RedeemedAt IS NULL AND ExpiresAt > ?`, checking `rowsAffected == 1`) — for household invites. The OAuth authorization code needs exactly the same shape (single-use, ~5-minute TTL). Reusing a pattern the team has already built, tested, and reasoned about under concurrency is lower-risk than adopting new machinery for the same problem.
- `sqlite-net-pcl` (already the project's only relational-storage dependency, used for `Household`/`Membership`/`Invite`/`CategoryCorrection`) is sufficient for three more small tables; nothing about this feature's scale needs EF Core, which every mainstream OAuth-server framework for ASP.NET Core (OpenIddict, Duende IdentityServer) expects or strongly prefers.

**Alternatives considered**:
- **OpenIddict** — the natural "proper" choice for an ASP.NET Core OAuth/OIDC server. Rejected for this feature specifically: it's designed for multi-client, multi-scope scenarios and typically wants EF Core-backed stores (the project has zero prior EF Core usage — `sqlite-net-pcl` was deliberately chosen instead, per 005 research). Adopting it here would mean introducing both a new ORM and a framework sized for problems (dynamic client registration, consent screens, multiple scopes/audiences) this feature doesn't have, for a single static client whose entire flow is two round trips.
- **Duende IdentityServer** — same objection, plus a commercial license for anything beyond the smallest deployments; disproportionate for one integration.
- **Fully hand-rolled Google verification too** (no `Google.Apis.Auth`) — rejected per the Complexity Tracking table in plan.md: JWT/JWKS signature verification is exactly the kind of protocol/crypto code 005 already declined to hand-roll (there, for the SignalR hub protocol).

## §2. Alexa-side: reading the access token and prompting to link

**Decision**: Use `Alexa.NET`'s existing `IntentRequest.Session.User.AccessToken` (present in the already-referenced `Alexa.NET` 1.19.0 package — confirmed directly against the installed DLL) to read the Bearer token Amazon attaches to every request once a skill user has linked their account. For the "not linked" and "linked but no list yet" responses (FR-007, FR-016), use `Alexa.NET`'s built-in `TellWithLinkAccountCard` response builder, which renders Alexa's standard account-linking card/prompt in the companion app — the purpose-built mechanism for exactly this situation, not a generic text response.

**Rationale**: No new package or hand-rolled request parsing is needed — the existing dependency already exposes what this feature requires; using the standard `LinkAccount` card matches Amazon's own certification expectations for skills with account linking, versus a bespoke text-only prompt.

**Alternatives considered**: A custom "please visit the app" spoken-only response — rejected because Alexa's certification guidelines expect the standard account-linking card for this exact scenario, and Alexa.NET already supports it with no extra dependency.

## §3. Authorization code and token shape

**Decision**:
- **Authorization code**: cryptographically random opaque string (256 bits, base64url — `RandomNumberGenerator.GetBytes(32)`), 5-minute TTL, single-use, redeemed via the same atomic conditional-`UPDATE` technique as `Invite.RedeemAsync` (§1).
- **Access token / refresh token**: cryptographically random opaque strings (not JWTs — no need for self-contained claims when every request is a server round trip anyway; a database lookup is simpler and allows immediate revocation, which a stateless JWT would complicate). Access token TTL: 1 hour, refreshable via the `refresh_token` grant. Refresh token: long-lived (no fixed expiry short of explicit revocation), consistent with how Alexa skill account links are expected to behave — a user stays linked until they explicitly disconnect or disable the skill.

**Rationale**: Matches Amazon's account-linking documentation, which expects standard OAuth 2.0 authorization-code-with-refresh behavior and imposes no requirement that tokens be JWTs.

**Alternatives considered**: Self-contained signed JWT access tokens — rejected as unnecessary complexity (key management, rotation) for a server that already does a DB lookup per Alexa request regardless (to resolve the linked household), and because opaque+DB-lookup makes "disconnect invalidates immediately" (SC-004) trivial — a JWT would need a revocation list anyway, which is the same DB lookup this design already has.

## §4. Token storage: hashed, unlike the invite code

**Decision**: Store `AlexaOAuthToken.AccessTokenHash`/`RefreshTokenHash` as SHA-256 hashes of the actual token value, never the raw token. Look up incoming tokens by hashing the presented value and querying by hash.

**Rationale**: `Invite.Code` is stored in plaintext today — but an invite code is single-use, 1-hour-lived, and low-value (read access to one household's data for the redemption window). An OAuth access/refresh token is long-lived and, on its own, grants ongoing write access to a household's shopping list indefinitely. If the SQLite file were ever exposed, hashed storage means a leaked database alone doesn't hand out live bearer tokens the way plaintext storage would. This is a small, well-understood addition (one `SHA256.HashData` call) — not new infrastructure.

**Alternatives considered**: Plaintext storage, matching `Invite.Code` — rejected given the materially higher value and lifetime of these tokens versus a household invite code (see Rationale).

## §5. Naming collision: "Google" already means something else here

**Finding, not a decision**: This codebase already has a `GoogleController.cs` — the *Google Actions* voice-assistant webhook integration (shared-secret auth via `GoogleWebhookAuthFilter`, `appsettings.json`'s `GoogleWebhook:SharedSecret`), entirely unrelated to *Google Sign-In* (this feature's OAuth/OIDC identity provider for Alexa linking). The two features share the word "Google" but nothing else — no code, no config keys, no shared library beyond both ultimately being Google products. Flagging explicitly so implementation and code review don't conflate `GoogleController`/`GoogleWebhookAuthFilter` with the new `GoogleIdentityService`/Google Sign-In work. Configuration keys are kept unambiguous: `GoogleSignIn:ClientId`/`GoogleSignIn:ClientSecret` (new) vs. the existing `GoogleWebhook:SharedSecret`.

## §6. Membership reuse for the Google identity

**Decision**: No schema change to `Membership`. When a user designates a voice list, the server ensures a `Membership` row exists for that household with `DeviceId = "google:{googleSubject}"` (the `DeviceId` column is already just an opaque per-member identity string in the existing schema — nothing about it assumes a physical device) and `Label` set to the user's Google display name (falling back to email if no name is present on the Google profile). This is what makes FR-014 (members drawer shows the Google-linked member's name/email) work with zero data-model change — the members drawer already renders `Membership.Label`.

**Rationale**: Confirmed by reading `Membership.cs` directly: `DeviceId` is a bare `string` with a unique index on `(HouseholdId, DeviceId)`, and `Label` is a free-text display string already used for exactly "human-readable name shown in the members drawer instead of a raw identifier" (per 006/FR-030). Prefixing with `google:` avoids any collision with the UUID-shaped device IDs the existing sharing flow generates, while requiring no interface or table changes to `IMembershipRepository`/`SqliteMembershipRepository`.

**Alternatives considered**: A new `IdentityType` column on `Membership` (`Device` | `Google`) — rejected as unneeded: nothing in this feature's requirements needs to distinguish the two at read time (the members drawer just displays `Label` either way), so adding a column with no consuming logic would violate YAGNI.

## §7. Voice-list promotion reuses the existing share-to-household path

**Decision**: Designating a never-shared list as the voice list calls the same underlying operations `POST /households/invites`' "new household" branch already performs — `IHouseholdRepository.CreateAsync(name, ownerDeviceId)` (owner = the app's own local `deviceId`, exactly as today's share flow sets it) followed by `IHouseholdShoppingDataFactory.SeedAsync(...)` — just without generating a redeemable invite code, since no second human is joining. A `Membership` row is created for the local device (as sharing already does) and a second one for the Google identity (§6). Designating an already-shared list only needs the §6 step (the household already exists).

**Rationale**: Reuses 005/006 infrastructure verbatim rather than inventing a second "promote to server-authoritative" code path — directly satisfies the constitution's Principle V and keeps exactly one implementation of "what promoting a list means" in the codebase.
