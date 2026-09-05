# Phase 1 Contracts: Repository interfaces (unchanged, except one)

These are the **actual, verified** interface signatures from
`src/FoodManager.Api/Services/` and `src/FoodManager.Shared/Services/` (read directly,
not assumed) — the contract every DynamoDB implementation must satisfy identically to
its existing Sqlite/JSON counterpart, per FR-001.

## IShoppingListRepository (unchanged)
```csharp
Task<IReadOnlyList<ShoppingItem>> GetAllAsync();
Task<ShoppingItem> AddAsync(ShoppingItem item);
Task<ShoppingItem> AddWithIdAsync(ShoppingItem item);
Task<ShoppingItem> UpdateAsync(ShoppingItem item);
Task DeleteAsync(Guid id);
Task ClearPurchasedAsync();
```
One instance per household, created via `IHouseholdShoppingDataFactory` — the DynamoDB
implementation must preserve this per-household-instance-with-shared-lock semantic
(today's JSON impl caches one repository instance per household in a
`ConcurrentDictionary` specifically so concurrent requests for the same household
serialize through the same lock — "last write wins by receipt order"). A DynamoDB
implementation doesn't need the in-process lock (DynamoDB's own conditional writes
handle concurrency), but must not change the observable last-write-wins ordering
behavior real clients depend on.

## ICategoryRepository (unchanged)
```csharp
Task<IReadOnlyList<Category>> GetAllAsync();
Task<Category?> GetByNameAsync(string name);
Task<Category?> GetByIdAsync(Guid id);
```
Also per-household via `IHouseholdShoppingDataFactory`.

## IHouseholdRepository (unchanged)
```csharp
Task<Household> CreateAsync(string name, string ownerDeviceId);
Task<Household?> GetByIdAsync(Guid id);
Task UpdateNameAsync(Guid id, string name);   // any member may rename
Task DeleteAsync(Guid id);                     // idempotent
```

## IMembershipRepository (unchanged)
```csharp
Task<Membership> CreateAsync(Guid householdId, string deviceId, string label);
Task<bool> ExistsAsync(Guid householdId, string deviceId);
Task<IReadOnlyList<Membership>> GetAllForHouseholdAsync(Guid householdId);
Task DeleteAsync(Guid householdId, string deviceId);   // idempotent
```

## IInviteRepository — ONE METHOD ADDED (see data-model.md, atomicity fix)
```csharp
Task<Invite> GenerateAsync(Guid householdId, string label, TimeSpan? validFor = null);

// EXISTING — kept for callers that still need redemption without membership creation
// (none currently exist, but kept to avoid an unnecessary interface break beyond what
// the atomicity fix requires):
Task<InviteRedemptionResult> RedeemAsync(string code, string deviceId);

// NEW — replaces the controller's two-call sequence (RedeemAsync + IMembershipRepository
// .CreateAsync) with one atomic operation. DynamoDB impl: single TransactWriteItems.
// Sqlite impl: NOT implemented for the old stack (Azure is being decommissioned, not
// worth adding a real SQLite transaction there) — this method exists on the interface
// so the contract test can assert the DynamoDB impl's atomicity, and so
// HouseholdsController.RedeemInvite has one call site to switch during T4.
Task<InviteRedemptionResult> RedeemAndCreateMembershipAsync(string code, string deviceId);
```
**Controller change (small, deliberate exception to "controllers unchanged"):**
`HouseholdsController.RedeemInvite` (line ~117) switches from
`_invites.RedeemAsync(...)` + `_memberships.CreateAsync(...)` to one call to
`_invites.RedeemAndCreateMembershipAsync(...)`.

## IUserAccountRepository (unchanged)
```csharp
Task<UserAccount> GetOrCreateByGoogleSubjectAsync(string googleSubject, string email, string name);
Task<UserAccount?> GetByIdAsync(Guid id);
Task SetDesignatedHouseholdAsync(Guid userAccountId, Guid householdId);
Task ClearDesignatedHouseholdAsync(Guid userAccountId);
```

## IAlexaOAuthTokenRepository (unchanged)
```csharp
Task<(string AccessToken, string RefreshToken, DateTimeOffset AccessTokenExpiresAt)> IssueAsync(Guid userAccountId);
Task<AlexaOAuthToken?> FindByAccessTokenAsync(string rawAccessToken);
Task<(string AccessToken, DateTimeOffset AccessTokenExpiresAt)?> RotateAccessTokenAsync(string rawRefreshToken);
Task RevokeAllForAccountAsync(Guid userAccountId);
Task<bool> HasActiveTokenAsync(Guid userAccountId);
```
Only token hashes are persisted (never plaintext) — the DynamoDB implementation must
preserve this; plaintext tokens exist only transiently in the method return value.

## IAppSessionTokenRepository (unchanged)
```csharp
Task<string> IssueAsync(Guid userAccountId, string? deviceId = null);
Task<Guid?> ResolveAccountAsync(string rawToken);
Task RevokeAsync(string rawToken);
```
Must preserve: issuing a new token for a `(userAccountId, deviceId)` pair revokes that
pair's other live tokens first (GSI4 in data-model.md is what makes this query
possible in DynamoDB).

## IAuthorizationCodeRepository (unchanged)
```csharp
Task<AuthorizationCode> GenerateAsync(Guid userAccountId, string redirectUri, TimeSpan? validFor = null, string? connectNonce = null);
Task<AuthorizationCodeRedemptionResult> RedeemAsync(string code);
```
`connectNonce` parameter is vestigial (dead `ConnectAttempt` path, design doc decision
3) — the DynamoDB implementation accepts it for interface compatibility but never
persists or reads it back, matching the "delete the dead branch, keep the call site
compiling" scope already agreed.

## IHouseholdShoppingDataFactory (unchanged interface, new backing)
```csharp
IShoppingListRepository CreateShoppingListRepository(Guid householdId);
ICategoryRepository CreateCategoryRepository(Guid householdId);
Task SeedAsync(Guid householdId, IReadOnlyList<ShoppingItemDto> items, IReadOnlyList<CategoryDto> categories);
Task DeleteDataAsync(Guid householdId);
```
DynamoDB implementation doesn't need the JSON impl's `ConcurrentDictionary`-per-household
caching for correctness (DynamoDB handles the concurrency), but SHOULD keep some form of
per-household repository object reuse for efficiency — verify no behavior depends on
identity/reference equality of the returned repository instance before removing the cache.

## Removed from server-side scope entirely (see data-model.md)
`ICorrectionService`, `IConnectAttemptRepository` — dead code, not migrated, tracked
in TODOS.md.

## Lambda event contracts (new)

### `FoodManager.AlexaLambda` entrypoint
Input: the raw Alexa `SkillRequest` JSON (via `Alexa.NET`'s `SkillRequest` deserialization —
same type `AlexaController` already uses today). Output: `SkillResponse`. No HTTP
envelope — this is a direct Lambda-ARN skill invocation, not an API-Gateway-fronted
HTTP request. Internally calls the same `FoodManager.Shared` services
`AlexaController` calls today (`IShoppingListService`/`ICategoryService` equivalents),
not `FoodManager.Api`'s HTTP controllers.

### `FoodManager.Api` Lambda entrypoint (`LambdaEntryPoint.cs`)
Input: API Gateway HTTP API's Lambda proxy integration payload format 2.0. Output:
the corresponding proxy response format. `Amazon.Lambda.AspNetCoreServer`'s
`APIGatewayHttpApiV2ProxyFunction` base class handles the translation to/from
`HttpContext` — every existing controller action is invoked exactly as it is under
Kestrel today; no controller code changes for this reason alone.

### `FoodManager.SmokeTest` entrypoint
Input: EventBridge scheduled-rule event (no meaningful payload). Output: none (side
effect only — calls the API health endpoint + `ask smapi simulate-skill`, publishes a
CloudWatch metric/alarm on failure). Runs on a schedule, not in response to a deploy
event directly — CodeDeploy's own alarm-based rollback (design doc §9) is what gates
the canary shift, using the same alarm this Lambda feeds.
