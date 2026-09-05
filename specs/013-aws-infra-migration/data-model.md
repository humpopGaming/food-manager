# Phase 1 Data Model: AWS infrastructure migration

Restates design doc §10 in spec-kit form. Single DynamoDB table
`ddb-foodmgr-core-prod-euw1` (see `NAMING.md` for the naming convention this follows).

## Entities

### Household
- **Represents**: A shared context containing a shopping list, categories, and membership.
- **Key**: PK `HOUSEHOLD#{id}`, SK `META`.
- **Fields**: id, name, createdAt.
- **Relationships**: has many Membership, Invite, ShoppingItem, Category, CategoryCorrection (all under the same PK).

### Membership
- **Represents**: Links a UserAccount to a Household.
- **Key**: PK `HOUSEHOLD#{id}`, SK `MEMBER#{userAccountId}`.
- **GSI1**: PK `USER#{userAccountId}` → list a user's households.
- **Validation**: created only as part of the atomic invite-accept transaction (FR-004) — never created standalone.

### Invite
- **Represents**: A single-use code granting Household membership when redeemed.
- **Key**: PK `HOUSEHOLD#{id}`, SK `INVITE#{code}`.
- **GSI2**: PK `INVITECODE#{code}` → direct lookup without knowing the household.
- **State transitions**: `active` → `consumed` (one-way, atomic with Membership creation — see Transactional Operations below) or `active` → `expired` (TTL, no state change needed — a consumed invite is never redeemable regardless of expiry).

### ShoppingItem
- **Represents**: A single shopping-list entry (unchanged meaning from current JSON model).
- **Key**: PK `HOUSEHOLD#{id}`, SK `ITEM#{itemId}`.

### Category
- **Represents**: A user-defined categorisation bucket (unchanged meaning).
- **Key**: PK `HOUSEHOLD#{id}`, SK `CATEGORY#{categoryId}`.

### CategoryCorrection — REMOVED FROM SCOPE (verified finding, corrects the design doc)

**The design doc's §10 and the outside-voice review both assumed `ICorrectionService`/
`SqliteCorrectionService` is live server-side data needing migration. It is not.**
Verified directly: `grep` across `src/FoodManager.Api/` for `ICorrectionService`/
`SqliteCorrectionService` finds zero registrations in `Program.cs` and zero controller
usage — only a comment in `SqliteHouseholdRepository.cs` citing it as a *pattern*
precedent. Per CLAUDE.md's Flutter architecture section, category corrections that
actually drive on-device categorisation live entirely client-side (Flutter's own JSON
store, feeding `AiCategorizationService`'s k-NN pool) — `FoodManager.Shared`'s
`ICorrectionService`/`SqliteCorrectionService`/`CategoryCorrection` model is dead code
on the server, just like `ConnectAttempt`.

**Action**: `CategoryCorrection` is dropped from the DynamoDB schema entirely — there
is nothing server-side to migrate. `ICorrectionService`/`SqliteCorrectionService` is
added to TODOS.md as a second dead-code deletion candidate (parallel to
`ConnectAttempt`), not deleted in this migration to keep this PR scoped to
infrastructure, not an unrelated code-cleanup sweep.

### UserAccount
- **Represents**: A signed-in identity (Google-linked).
- **Key**: PK `USER#{userAccountId}`, SK `META`.
- **GSI3**: PK `GOOGLESUB#{googleSub}` → lookup by Google identity.

### AuthorizationCode
- **Represents**: A short-lived code issued during Alexa account-linking OAuth.
- **Key**: PK `AUTHCODE#{code}`, SK `META`.
- **Expiry**: native DynamoDB TTL attribute — no cleanup job needed.

### AlexaOAuthToken
- **Represents**: Issued OAuth token for the linked Alexa skill.
- **Key**: PK `USER#{userAccountId}`, SK `ALEXATOKEN`.

### AppSessionToken
- **Represents**: The app's own long-lived opaque bearer session token.
- **Key**: PK `SESSIONTOKEN#{hashedToken}`, SK `META`.
- **GSI4**: PK `USER#{userAccountId}` → revoke-by-user-on-sign-out (must preserve existing behavior: issuing a new token for a `(user, device)` pair revokes the old one first).

### (Removed) ConnectAttempt
Not migrated — confirmed dead code (CLAUDE.md, design doc decision 3). Deleted, not represented in the new schema.

## Transactional Operations

### Invite acceptance (atomicity requirement — FR-004, SC-007)

**Verified finding, corrects the design doc's framing:** `HouseholdsController.RedeemInvite`
(src/FoodManager.Api/Controllers/HouseholdsController.cs:111-136) calls
`IInviteRepository.RedeemAsync` and `IMembershipRepository.CreateAsync` as two
**separate** calls, and `SqliteInviteRepository`/`SqliteMembershipRepository` each open
their own independent `SQLiteAsyncConnection` (no shared transaction). **This means
today's production system does NOT get atomicity "for free" as originally assumed —
a crash between these two lines is a pre-existing bug in the current system, not a
regression this migration introduces.** Worth knowing regardless of this migration,
but not a new problem to solve for the old stack (Azure is being decommissioned).

**Fix for the new DynamoDB implementation:** collapse the two calls into one new
method, `IInviteRepository.RedeemAndCreateMembershipAsync(string code, string
deviceId)`, replacing the controller's two separate calls with one. Internally, the
DynamoDB implementation issues a single `TransactWriteItems`:
1. `Update` on the Invite item: `ConditionExpression: attribute_exists(PK) AND #status = :active`, setting `#status = :consumed`.
2. `Put` on the new Membership item: `ConditionExpression: attribute_not_exists(SK)` (idempotent — a retry of the same accept never double-creates).

If either condition fails, the whole transaction rolls back — the invite stays active
and no membership is created, so a client retries safely. **This is a small,
deliberate interface change** (not "controllers unchanged" for this one path) —
`HouseholdsController.RedeemInvite` calls the new combined method instead of two
repository calls. This must be asserted directly by a contract test that simulates
concurrent redemption (two accept calls for the same invite code) and confirms
exactly one succeeds.

## Contract test coverage (Phase 1 → tasks.md)

Every entity above except `ConnectAttempt` and `CategoryCorrection` (both removed from
scope — see above) gets one abstract contract test base class, run against both the
existing implementation (Sqlite for households.db-backed entities, JSON-file for
ShoppingItem/Category) and the new DynamoDB implementation. See
`contracts/repository-contracts.md`.
