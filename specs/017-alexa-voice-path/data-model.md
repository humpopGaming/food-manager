# Phase 1 Data Model: Production Alexa Voice Path

**None.** Per spec.md's "Key Entities" section and FR-009 ("no change to the
household/designation model or `AlexaController`/`AlexaLambda` request handling beyond
confirmation wording and the new query intent"), this feature introduces no new entities,
fields, or state transitions.

- `ShoppingItem`, `Category`, `UserAccount`, `AlexaOAuthToken` — all unchanged.
- The new list-query intent is a **read** over the existing
  `IShoppingListRepository.GetAllAsync()` / `ICategoryRepository` already used by
  `HandleEditItemAsync`/`HandleDeleteItemAsync` — no new repository method, no new DTO
  beyond the speech string it composes.
- Household/voice-list designation resolution (`ResolveLinkedUserAccountAsync`,
  `userAccount.DesignatedHouseholdId`) is reused as-is for the query intent, identical to
  add/edit/delete.
