# Contract: `AlexaController` Behavior Change

`POST /api/alexa` (unchanged route/request shape — Alexa's standard skill request envelope). What changes is entirely internal: which household's data `AddItemIntent`/`EditItemIntent`/`DeleteItemIntent` read and write, and two new response branches.

## Household resolution (replaces the current fixed global repositories)

On every `IntentRequest`:

1. Read `intentRequest.Session.User.AccessToken` (Alexa.NET, research.md §2). Missing/blank → **unlinked** (FR-007).
2. Hash it (SHA-256) and look up `AlexaOAuthToken` where `AccessTokenHash` matches, `RevokedAt IS NULL`, `AccessTokenExpiresAt > now`. No match → **unlinked** (FR-007) — this also covers a disconnected/reset link (SC-004) and an access token past its 1-hour TTL that the Alexa client hasn't refreshed yet (Amazon's client is expected to refresh proactively; a lapsed one simply gets treated as unlinked until refreshed).
3. Match found → load `UserAccount` by `UserAccountId`. `DesignatedHouseholdId` is null → **linked, no list yet** (FR-016, distinct from unlinked).
4. Otherwise, resolve `IShoppingListRepository`/`ICategoryRepository` via `IHouseholdShoppingDataFactory.CreateShoppingListRepository(DesignatedHouseholdId.Value)` / `CreateCategoryRepository(...)` — the same per-household factory `HouseholdItemsController` already uses — instead of the constructor-injected fixed global repositories the controller uses today.

## Response branches (new)

| State | Response |
|---|---|
| Unlinked (steps 1-2 above) | `TellWithLinkAccountCard` (research.md §2) — Alexa's standard "please link your account" prompt, not a plain-text `Tell` |
| Linked, no voice list designated (step 3) | Plain-text `Tell`: distinct wording directing the user to open the app and choose a list (FR-016) — no `LinkAccount` card, since the account *is* linked |
| Linked, list designated | Existing add/edit/delete behavior (unchanged wording), operating against the resolved household's data |

## Broadcast change

`AddItemIntent`/`EditItemIntent`/`DeleteItemIntent` currently call the legacy no-householdId `ShoppingHub.NotifyItemAdded/Updated/Deleted(hub, dto)` overloads (the "single legacy global list" group, per `ShoppingHub.cs`'s own comment). Once household-scoped, they call the existing household-scoped overloads instead (`NotifyItemAdded(hub, householdId, dto)`, etc.) — the same ones `HouseholdItemsController` already uses — so a voice change reaches other online household members exactly like any other member's change (FR-013). No `ShoppingHub` changes needed; only which overload `AlexaController` calls.

## Non-goals

`GoogleController` and its request/response shape are entirely untouched (FR-012). The legacy no-householdId `ShoppingHub` overloads remain in place (harmless dead code from this feature's perspective, still referenced by `GoogleController` until/unless a future feature addresses that integration too — out of scope here).
