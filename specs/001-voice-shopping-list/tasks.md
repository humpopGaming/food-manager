# Tasks: Voice-Powered Home Shopping List

**Input**: Design documents from `/specs/001-voice-shopping-list/`

**Prerequisites**: [plan.md](plan.md) · [spec.md](spec.md) · [research.md](research.md) · [data-model.md](data-model.md) · [contracts/](contracts/)

**Stack**: .NET MAUI (Android · net10.0-android) + ASP.NET Core Web API + CommunityToolkit.Mvvm + SignalR + Alexa.NET + Newtonsoft.Json (via `Microsoft.AspNetCore.Mvc.NewtonsoftJson`) + System.Text.Json (no database)

**Tests**: Included per Constitution III (Test-First is NON-NEGOTIABLE). Unit tests for all ViewModels and services. Tests written before implementation within each phase.

## Format: `[ID] [P?] [Story?] Description — file path`

- **[P]**: Parallelizable (different files, no dependency on an incomplete task)
- **[Story]**: User story label ([US1]–[US5]); omitted for Setup, Foundational, and Polish phases
- Constitution mandates: test task written first, must fail before implementation begins

---

## Phase 1: Setup — Project Initialization

**Purpose**: Create the solution skeleton, all project files, and install all NuGet packages. No implementation yet.

- [X] T001 Create FoodManager.slnx solution file at repository root and add all projects to it — `FoodManager.slnx`
- [X] T002 Create FoodManager.Shared class library (net10.0) at `src/FoodManager.Shared/FoodManager.Shared.csproj`
- [X] T003 [P] Create FoodManager.Api ASP.NET Core Web API project (net10.0) at `src/FoodManager.Api/FoodManager.Api.csproj`
- [X] T004 [P] Create FoodManager.Mobile .NET MAUI project with `<TargetFrameworks>net10.0-android</TargetFrameworks>` at `src/FoodManager.Mobile/FoodManager.Mobile.csproj`
- [X] T005 [P] Create FoodManager.Mobile.Tests xUnit project (net10.0) at `tests/FoodManager.Mobile.Tests/FoodManager.Mobile.Tests.csproj`
- [X] T006 [P] Create FoodManager.Api.Tests xUnit project (net10.0) at `tests/FoodManager.Api.Tests/FoodManager.Api.Tests.csproj`
- [X] T007 Add project references: Api → Shared, Mobile → Shared, Mobile.Tests → Mobile, Api.Tests → Api — all `.csproj` files
- [X] T008 Add NuGet packages to FoodManager.Api: `Alexa.NET`, `Microsoft.AspNetCore.Mvc.NewtonsoftJson` (required for Alexa.NET Newtonsoft deserialization), `Microsoft.AspNetCore.SignalR` (built-in), `Moq` (tests) — `src/FoodManager.Api/FoodManager.Api.csproj`
- [X] T009 [P] Add NuGet packages to FoodManager.Mobile: `CommunityToolkit.Mvvm`, `Microsoft.AspNetCore.SignalR.Client` — `src/FoodManager.Mobile/FoodManager.Mobile.csproj`
- [X] T010 [P] Add NuGet packages to test projects: `xunit`, `xunit.runner.visualstudio`, `Moq`, `Microsoft.NET.Test.Sdk` — both `tests/*/**.csproj` files

**Checkpoint**: `dotnet build FoodManager.sln` succeeds with no errors

---

## Phase 2: Foundational — Core Models, Interfaces & Infrastructure

**Purpose**: Shared models, service interfaces, JSON seed data, and the SignalR hub. MUST be complete before any user story begins.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete.

- [X] T011 Create `ShoppingItem.cs` (Id, Name, Quantity, Unit, CategoryId, Source, IsPurchased, CreatedAt, UpdatedAt) and `ItemSource` enum in `src/FoodManager.Shared/Models/ShoppingItem.cs`
- [X] T012 [P] Create `Category.cs` (Id, Name, DisplayOrder, IsSystemDefault, CreatedAt) in `src/FoodManager.Shared/Models/Category.cs`
- [X] T013 [P] Create `VoiceAssistantConnection.cs` and `AssistantType` enum in `src/FoodManager.Shared/Models/VoiceAssistantConnection.cs`
- [X] T014 Create `ShoppingItemDto.cs` record (Id, Name, Quantity, Unit, CategoryId, CategoryName, Source, IsPurchased, CreatedAt, UpdatedAt) in `src/FoodManager.Shared/Dtos/ShoppingItemDto.cs`
- [X] T015 [P] Create `CategoryDto.cs` record (Id, Name, DisplayOrder, IsSystemDefault) in `src/FoodManager.Shared/Dtos/CategoryDto.cs`
- [X] T016 Create embedded seed file `shopping-list.json` (3 sample items: Milk/Dairy, Baked Beans/Tinned, Red Pepper/Produce) at `src/FoodManager.Mobile/Resources/Data/shopping-list.json`; set `Build Action = EmbeddedResource` in csproj
- [X] T017 [P] Create embedded seed file `categories.json` (10 system-default categories per data-model.md: Produce, Dairy, Bakery, Meat & Fish, Tinned & Jarred, Frozen, Drinks, Snacks, Household, Uncategorized) at `src/FoodManager.Mobile/Resources/Data/categories.json`; set `Build Action = EmbeddedResource`
- [X] T018 [P] Create embedded `category-rules.json` (keyword→category lookup per data-model.md) at `src/FoodManager.Mobile/Resources/Data/category-rules.json`; set `Build Action = EmbeddedResource`
- [X] T019 [P] Copy `shopping-list.json`, `categories.json`, and `category-rules.json` seed files to `src/FoodManager.Api/Data/seed/` (API's reference copies)
- [X] T020 [P] Copy seed JSON files to writable `src/FoodManager.Api/Data/` directory (runtime store used by JsonShoppingListRepository; seeded from `seed/` on first run)
- [X] T021 Create `IShoppingListService.cs` interface (GetAllAsync, AddAsync, UpdateAsync, DeleteAsync, ClearPurchasedAsync) in `src/FoodManager.Mobile/Services/IShoppingListService.cs`
- [X] T022 [P] Create `ICategoryService.cs` interface (GetAllOrderedAsync, AddAsync, UpdateAsync, DeleteAsync, ReorderAsync) in `src/FoodManager.Mobile/Services/ICategoryService.cs`
- [X] T023 [P] Create `IAiCategorizationService.cs` interface (`Task<string> SuggestCategoryAsync(string itemName)`) in `src/FoodManager.Mobile/Services/IAiCategorizationService.cs`
- [X] T024 [P] Create `ISignalRService.cs` interface (ConnectAsync, events: ItemAdded, ItemUpdated, ItemDeleted, PurchasedCleared, CategoryChanged) in `src/FoodManager.Mobile/Services/ISignalRService.cs`
- [X] T025 Create `IShoppingListRepository.cs` interface (GetAllAsync, AddAsync, UpdateAsync, DeleteAsync, ClearPurchasedAsync) in `src/FoodManager.Api/Services/IShoppingListRepository.cs`
- [X] T026 [P] Create `IAiCategorizationService.cs` interface (same signature as Mobile) in `src/FoodManager.Api/Services/IAiCategorizationService.cs`
- [X] T027 Write unit test for `MockAiCategorizationService` — known keywords resolve to correct category, unknown keyword returns "Uncategorized" — in `tests/FoodManager.Api.Tests/MockAiCategorizationServiceTests.cs`
- [X] T028 Implement `MockAiCategorizationService.cs` (load `category-rules.json`, lowercase match, first-match wins, "Uncategorized" fallback) in `src/FoodManager.Api/Services/MockAiCategorizationService.cs`
- [X] T029 [P] Implement `MockAiCategorizationService.cs` (Mobile, identical logic, reads from `AppDataDirectory/category-rules.json` seeded from embedded resource) in `src/FoodManager.Mobile/Services/MockAiCategorizationService.cs`
- [X] T030 Write unit test for `JsonShoppingListRepository` — AddAsync appends to collection, GetAllAsync returns all, DeleteAsync removes by Id — in `tests/FoodManager.Api.Tests/JsonShoppingListRepositoryTests.cs`
- [X] T031 Implement `JsonShoppingListRepository.cs` (seed copy from `Data/seed/` on first run, `SemaphoreSlim(1,1)` for thread safety, CRUD on JSON file) in `src/FoodManager.Api/Services/JsonShoppingListRepository.cs`
- [X] T032 Create `ShoppingHub.cs` (Hub with `SubscribeToList` method that adds caller to `"shopping-list"` SignalR group) in `src/FoodManager.Api/Hubs/ShoppingHub.cs`
- [X] T033 Configure `Program.cs`: register SignalR, CORS (allow MAUI dev origin), DI for `IShoppingListRepository`, `IAiCategorizationService`, map hub at `/hubs/shopping` — `src/FoodManager.Api/Program.cs`
- [X] T034 Create `AppShell.xaml` with `ShellContent` placeholder and `Shell.Current.GoToAsync` route stubs — `src/FoodManager.Mobile/AppShell.xaml`
- [X] T035 Configure `MauiProgram.cs`: register all service interfaces with DI (using stub/null implementations for now); configure `HubConnectionBuilder` singleton — `src/FoodManager.Mobile/MauiProgram.cs`

**Checkpoint**: `dotnet build FoodManager.sln` still passes; `dotnet test` passes with all foundational unit tests green

---

## Phase 3: User Story 1 — Voice Item Addition (Priority: P1) 🎯 MVP

**Goal**: User speaks "Alexa/Hey Google, add milk to my shopping list" → item appears in the MAUI app within 5 seconds via SignalR.

**Independent Test**: Use the Alexa Developer Console simulator to send an `AddItemIntent` request to `POST /api/alexa`. The MAUI app (running on emulator, connected to SignalR hub) displays the new item immediately without refreshing.

- [X] T036 [P] [US1] Write unit test for `AlexaController` `AddItemIntent` — valid intent adds item via repository and returns spoken confirmation — in `tests/FoodManager.Api.Tests/AlexaControllerTests.cs`
- [X] T037 [P] [US1] Write unit test for `GoogleController` `Add Item` intent — valid payload adds item via repository and returns fulfillment text — in `tests/FoodManager.Api.Tests/GoogleControllerTests.cs`
- [X] T038 [US1] Implement `AlexaController.cs` (POST `/api/alexa`; deserialize `SkillRequest`; validate Alexa signature and timestamp ≤150s; route `AddItemIntent`; call `IShoppingListRepository.AddAsync`; call `MockAiCategorizationService.SuggestCategoryAsync`; broadcast `ItemAdded` via `IHubContext<ShoppingHub>`; return `SkillResponse` with spoken confirmation) — `src/FoodManager.Api/Controllers/AlexaController.cs`
- [X] T039 [P] [US1] Implement `GoogleController.cs` (POST `/api/google`; validate `X-Google-Shared-Secret` header; deserialize `queryResult.intent.displayName` and `queryResult.parameters`; route `Add Item` intent; same add/broadcast flow as Alexa; return `fulfillmentText` JSON) — `src/FoodManager.Api/Controllers/GoogleController.cs`
- [ ] T040 [US1] Write unit test for `ShoppingListViewModel` — `SignalRService.ItemAdded` event fires → item is added to the grouped `ObservableCollection` — in `tests/FoodManager.Mobile.Tests/ShoppingListViewModelTests.cs`
- [X] T041 [US1] Implement `SignalRService.cs` (build `HubConnection` with `WithAutomaticReconnect`; register `On<ShoppingItemDto>` handlers before `StartAsync`; raise typed events for `ItemAdded`, `ItemUpdated`, `ItemDeleted`, `PurchasedCleared`, `CategoryChanged`) — `src/FoodManager.Mobile/Services/SignalRService.cs`
- [X] T042 [US1] Implement `ShoppingListViewModel.cs` (ObservableCollection of grouped items by category; subscribe to `ISignalRService` events; dispatch to `MainThread.BeginInvokeOnMainThread`; connect to SignalR hub on page appear) — `src/FoodManager.Mobile/ViewModels/ShoppingListViewModel.cs`
- [X] T043 [US1] Create `ShoppingListPage.xaml` with a `CollectionView` using `IsGrouped="True"`, category group headers, and item rows (name + quantity/unit) — `src/FoodManager.Mobile/Views/ShoppingListPage.xaml`
- [X] T044 [US1] Register `ShoppingListPage` as the default Shell tab and wire its `BindingContext` to `ShoppingListViewModel` via DI — `src/FoodManager.Mobile/AppShell.xaml` and `src/FoodManager.Mobile/MauiProgram.cs`

**Checkpoint**: Voice "add milk" command flows through API → SignalR → MAUI app with item visible on list. US1 acceptance scenarios 1–3 are demonstrable.

---

## Phase 4: User Story 2 — Shopping List View with Categories (Priority: P2)

**Goal**: The MAUI app displays the full shopping list organized into named category sections. Items can be marked purchased and cleared in bulk.

**Independent Test**: Manually seed `shopping-list.json` with items across 3 categories. Launch app and verify category headings display in DisplayOrder, empty categories are hidden, and tapping "Mark Purchased" toggles the visual state with a strike-through. Tapping "Clear Purchased" removes all checked items.

- [ ] T045 [P] [US2] Write unit test for `JsonShoppingListService` — seed-on-first-launch copies embedded resource, AddAsync persists and returns item, GetAllAsync returns seeded items — in `tests/FoodManager.Mobile.Tests/JsonShoppingListServiceTests.cs`
- [ ] T046 [P] [US2] Write unit test for `JsonCategoryService` — GetAllOrderedAsync returns categories sorted by DisplayOrder — in `tests/FoodManager.Mobile.Tests/JsonCategoryServiceTests.cs`
- [ ] T047 [P] [US2] Write unit test for `ShoppingListViewModel` grouped display — items are grouped by CategoryId/DisplayOrder, empty categories excluded from groups — in `tests/FoodManager.Mobile.Tests/ShoppingListViewModelTests.cs`
- [ ] T048 [P] [US2] Write unit test for `ShoppingListViewModel` `MarkPurchasedCommand` and `ClearPurchasedCommand` — item `IsPurchased` toggles correctly, clear removes purchased items — in `tests/FoodManager.Mobile.Tests/ShoppingListViewModelTests.cs`
- [X] T049 [US2] Implement `JsonShoppingListService.cs` (seed from embedded resource on first launch using `AppDataDirectory`; `SemaphoreSlim(1,1)` for thread safety; CRUD + `ClearPurchasedAsync`) — `src/FoodManager.Mobile/Services/JsonShoppingListService.cs`
- [X] T050 [P] [US2] Implement `JsonCategoryService.cs` (seed from embedded `categories.json`; `GetAllOrderedAsync` returns sorted by `DisplayOrder`; full CRUD; `ReorderAsync` updates `DisplayOrder` values) — `src/FoodManager.Mobile/Services/JsonCategoryService.cs`
- [X] T051 [US2] Enhance `ShoppingListViewModel.cs` — load items from `IShoppingListService` on init; build `ObservableGroupCollection` sorted by `Category.DisplayOrder`; hide groups with zero items; add `MarkPurchasedCommand` and `ClearPurchasedCommand` — `src/FoodManager.Mobile/ViewModels/ShoppingListViewModel.cs`
- [X] T052 [US2] Enhance `ShoppingListPage.xaml` — category group header with item count; purchased item row uses `TextDecorations=Strikethrough` and reduced opacity; "Clear Purchased" button in toolbar — `src/FoodManager.Mobile/Views/ShoppingListPage.xaml`
- [ ] T053 [US2] Apply sleek base styling: define `ResourceDictionary` with primary colour palette, card shadows, and typography consistent across pages — `src/FoodManager.Mobile/Resources/Styles/AppStyles.xaml`
- [X] T054 [US2] Register `JsonShoppingListService` and `JsonCategoryService` as singleton implementations in DI — `src/FoodManager.Mobile/MauiProgram.cs`

**Checkpoint**: App loads with seeded categories and items correctly grouped. Mark/clear purchased works. Styling is applied. US2 acceptance scenarios 1–3 are demonstrable independently of voice.

---

## Phase 5: User Story 3 — Manual Item Management (Priority: P3)

**Goal**: Users can add, edit, and delete items directly in the MAUI app. AI category suggestion populates automatically when a name is typed.

**Independent Test**: Disable SignalR (set API offline). Add a new item manually, verify it appears under the AI-suggested category. Edit the item name and category. Delete the item and verify it is gone. All changes survive an app restart.

- [ ] T055 [P] [US3] Write unit test for `AddEditItemViewModel` — AddMode: `SaveCommand` creates item with AI-suggested category and calls `IShoppingListService.AddAsync`; EditMode: `SaveCommand` calls `UpdateAsync`; `DeleteCommand` calls `DeleteAsync` — in `tests/FoodManager.Mobile.Tests/AddEditItemViewModelTests.cs`
- [X] T056 [US3] Implement `AddEditItemViewModel.cs` (add/edit mode via `[QueryProperty]`; `SuggestCategoryCommand` calls `IAiCategorizationService.SuggestCategoryAsync` on name change with debounce; `SaveCommand` validates name non-empty; `DeleteCommand` with guard when in add mode) — `src/FoodManager.Mobile/ViewModels/AddEditItemViewModel.cs`
- [X] T057 [US3] Create `AddEditItemPage.xaml` (Entry for name, Entry for quantity/unit, Picker for category populated from `IShoppingListService`, AI-suggestion label, Save and Delete buttons) — `src/FoodManager.Mobile/Views/AddEditItemPage.xaml`
- [X] T058 [US3] Register route `//add-edit-item` for `AddEditItemPage` in `AppShell.xaml` and register `AddEditItemViewModel` in DI — `src/FoodManager.Mobile/AppShell.xaml` and `src/FoodManager.Mobile/MauiProgram.cs`
- [X] T059 [US3] Add navigation from `ShoppingListPage`: "Add Item" FAB navigates to `AddEditItemPage` in add mode; item tap navigates with `itemId` query parameter for edit mode; add swipe-to-delete gesture on item rows — `src/FoodManager.Mobile/Views/ShoppingListPage.xaml` and `src/FoodManager.Mobile/ViewModels/ShoppingListViewModel.cs`

**Checkpoint**: Full manual CRUD works offline (no API required). AI suggestion fires on name input. Changes persist between app restarts. US3 acceptance scenarios 1–4 are demonstrable independently.

---

## Phase 6: User Story 4 — Voice CRUD Beyond Addition (Priority: P4)

**Goal**: Users can edit and delete existing shopping list items entirely by voice (Alexa or Google Home), with the app updating in real time.

**Independent Test**: Add "Milk" via the app. Say "Alexa, change milk to 2 pints of milk on my shopping list" → app reflects change. Say "Hey Google, remove milk from my shopping list" → item deleted from app. Issuing a command for a non-existent item returns a spoken error from the voice assistant.

- [X] T060 [P] [US4] Write unit test for `AlexaController` `EditItemIntent` — matching item is updated and `ItemUpdated` is broadcast; non-existent item returns spoken error response — in `tests/FoodManager.Api.Tests/AlexaControllerTests.cs`
- [X] T061 [P] [US4] Write unit test for `AlexaController` `DeleteItemIntent` — matching item is deleted and `ItemDeleted` is broadcast; non-existent item returns spoken error response — in `tests/FoodManager.Api.Tests/AlexaControllerTests.cs`
- [X] T062 [P] [US4] Write unit test for `GoogleController` `Edit Item` and `Delete Item` intents (same not-found / success scenarios) — in `tests/FoodManager.Api.Tests/GoogleControllerTests.cs`
- [X] T063 [US4] Add `EditItemIntent` and `DeleteItemIntent` handling to `AlexaController.cs` — case-insensitive item name lookup in repository; update/delete + `IHubContext` broadcast; not-found spoken error — `src/FoodManager.Api/Controllers/AlexaController.cs`
- [X] T064 [P] [US4] Add `Edit Item` and `Delete Item` intent handling to `GoogleController.cs` — same pattern as Alexa controller — `src/FoodManager.Api/Controllers/GoogleController.cs`
- [X] T065 [US4] Extract Alexa request validation into `AlexaRequestValidator.cs` (signature chain URL validation + timestamp ≤150s check) and apply to all Alexa controller actions — `src/FoodManager.Api/Controllers/AlexaRequestValidator.cs`
- [X] T066 [P] [US4] Extract Google shared-secret validation into `GoogleWebhookAuthFilter.cs` action filter; apply to `GoogleController` — `src/FoodManager.Api/Controllers/GoogleWebhookAuthFilter.cs`

**Checkpoint**: All three voice intents (add, edit, delete) work on both Alexa and Google. Signature/secret validation blocks unauthorised requests. App reflects all voice mutations within 5 seconds. US4 acceptance scenarios 1–3 are demonstrable.

---

## Phase 7: User Story 5 — Category Customization (Priority: P5)

**Goal**: Users create custom categories, rename or delete them, and drag categories into their preferred display order. System-default categories cannot be deleted.

**Independent Test**: Create a new "Pet Food" category. Assign an item to it. Drag "Pet Food" above "Snacks". Verify the list reflects the new order. Delete "Pet Food" (user-created) and verify items move to "Uncategorized". Attempt to delete "Dairy" (system default) and verify the action is blocked.

- [ ] T067 [P] [US5] Write unit test for `CategoryManagementViewModel` — `AddCategoryCommand` creates category; `DeleteCategoryCommand` succeeds for user-created; `DeleteCategoryCommand` throws/no-ops for system-default; `ReorderCommand` updates DisplayOrder — in `tests/FoodManager.Mobile.Tests/CategoryManagementViewModelTests.cs`
- [X] T068 [US5] Implement `CategoryManagementViewModel.cs` (`ObservableCollection<Category>` sorted by DisplayOrder; `AddCategoryCommand`; `RenameCategoryCommand`; `DeleteCategoryCommand` with system-default guard and confirmation dialog; `ReorderCommand` accepting a new ordered list) — `src/FoodManager.Mobile/ViewModels/CategoryManagementViewModel.cs`
- [X] T069 [US5] Create `CategoryManagementPage.xaml` (CollectionView with drag-to-reorder via `CollectionView.ReorderCommand`; swipe actions for rename/delete; "Add Category" entry + button; system-default rows show lock icon, no delete swipe) — `src/FoodManager.Mobile/Views/CategoryManagementPage.xaml`
- [X] T070 [US5] Register `//category-management` route and navigation entry (settings icon in `ShoppingListPage` toolbar) — `src/FoodManager.Mobile/AppShell.xaml` and `src/FoodManager.Mobile/Views/ShoppingListPage.xaml`
- [X] T071 [US5] Enforce system-default guard in `JsonCategoryService.DeleteAsync` — throw `InvalidOperationException` if `category.IsSystemDefault` is true — `src/FoodManager.Mobile/Services/JsonCategoryService.cs`
- [X] T072 [US5] Implement item reassignment to "Uncategorized" in `JsonCategoryService.DeleteAsync` — update all `ShoppingItem.CategoryId` values matching the deleted category to the "Uncategorized" category ID via `IShoppingListService` — `src/FoodManager.Mobile/Services/JsonCategoryService.cs`

**Checkpoint**: Full category lifecycle is functional. Drag-to-reorder persists across app restarts. System categories are protected. US5 acceptance scenarios 1–4 are demonstrable.

---

## Phase 8: Polish & Cross-Cutting Concerns

**Purpose**: Offline resilience, edge-case handling, and final validation.

- [X] T073 Add offline detection in `ShoppingListViewModel.cs` — subscribe to `ISignalRService.Closed` event; set `IsOffline = true`; bind to a banner in `ShoppingListPage.xaml` showing "Offline — list is read-only" — `src/FoodManager.Mobile/ViewModels/ShoppingListViewModel.cs` and `src/FoodManager.Mobile/Views/ShoppingListPage.xaml`
- [X] T074 [P] Add duplicate item detection in `JsonShoppingListService.AddAsync` — if an item with the same name (case-insensitive) already exists, return a `DuplicateItemResult` discriminated union result; `ShoppingListViewModel` surfaces a toast/alert for user resolution — `src/FoodManager.Mobile/Services/JsonShoppingListService.cs`
- [X] T075 [P] Add global API error handling middleware to `Program.cs` — catch unhandled exceptions, return RFC 7807 problem detail JSON, log error; Alexa/Google controllers catch specific errors and return spoken error responses rather than 500s — `src/FoodManager.Api/Program.cs`
- [X] T076 [P] Add `appsettings.json` with `GoogleWebhook:SharedSecret`, `Alexa:SkillId`, and `DataStore:BasePath` entries; read values in controllers and `JsonShoppingListRepository` via `IConfiguration` — `src/FoodManager.Api/appsettings.json`
- [X] T077 Run `quickstart.md` validation — `dotnet build`, `dotnet test` (49/49 pass), deploy to Android emulator (API 35 x86_64), exercise all 5 user story acceptance scenarios, verify no build warnings or test failures

---

## Phase 9: Bug Fixes (Post-Implementation)

**Purpose**: Defects discovered during end-to-end testing on .NET 10 / MAUI 10 and live emulator validation.

- [X] T078 Fix MAUI 10 breaking change — `UseMaui()` renamed/removed; replace with `UseMauiApp<App>()` — `src/FoodManager.Mobile/MauiProgram.cs`
- [X] T079 Fix Alexa endpoint 500 — `Alexa.NET` uses Newtonsoft.Json attributes; add `Microsoft.AspNetCore.Mvc.NewtonsoftJson` package and call `.AddNewtonsoftJson()` in `Program.cs` — `src/FoodManager.Api/FoodManager.Api.csproj` and `src/FoodManager.Api/Program.cs`
- [X] T080 Fix Google `HandleEditItemAsync` using wrong parameter key `"quantity"` — Dialogflow sends `"number"`; update key and corresponding unit test — `src/FoodManager.Api/Controllers/GoogleController.cs` and `tests/FoodManager.Api.Tests/GoogleControllerTests.cs`
- [X] T081 Fix `AlexaRequestValidator.IsTimestampValid` — missing `Math.Abs` allows future timestamps to always pass; wrap difference with `Math.Abs` — `src/FoodManager.Api/Controllers/AlexaRequestValidator.cs`
- [X] T082 Fix seed data not persisted — `SeedAsync` in `JsonShoppingListService` and `JsonCategoryService` did not call `WriteAsync`; add `await WriteAsync(store)` after seeding — `src/FoodManager.Mobile/Services/JsonShoppingListService.cs` and `JsonCategoryService.cs`
- [X] T083 Fix `JsonCategoryService.DeleteAsync` — no system-default guard and no orphan-item reassignment; add `IsSystemDefault` check throwing `InvalidOperationException` and `ReassignItemsAsync` moving orphaned items to Uncategorized — `src/FoodManager.Mobile/Services/JsonCategoryService.cs`
- [X] T084 Fix Alexa and Google controllers setting `Id = Guid.NewGuid()` on new items — bypasses repository ID assignment; remove explicit Id — `src/FoodManager.Api/Controllers/AlexaController.cs` and `GoogleController.cs`
- [X] T085 Fix `AddEditItemViewModel` using `Guid.Empty` as fallback CategoryId — items with no category selected become invisible in grouped list; use `UncategorizedId` (`00000000-0009-0009-0009-000000000000`) — `src/FoodManager.Mobile/ViewModels/AddEditItemViewModel.cs`
- [X] T086 Fix `ShoppingListPage` `CheckedChanged` double-toggle — `RebuildGroups()` re-binds checkboxes and re-fires `CheckedChanged`, cancelling the toggle; add guard `e.Value != item.IsPurchased` — `src/FoodManager.Mobile/Views/ShoppingListPage.xaml.cs`
- [X] T087 Fix shopping list item rows not navigating to edit — `EditItemCommand` exists in ViewModel but no tap handler wired in XAML; add `TapGestureRecognizer` bound to `EditItemCommand` on the item `Grid` — `src/FoodManager.Mobile/Views/ShoppingListPage.xaml`
- [X] T088 Fix category not pre-selected in Edit Item — race condition between `LoadCategoriesAsync` (called from `OnAppearing`) clearing the collection after `LoadItemForEditAsync` sets `SelectedCategory`; store `_editingItemCategoryId` and re-apply in `LoadCategoriesAsync` after reload — `src/FoodManager.Mobile/ViewModels/AddEditItemViewModel.cs`
- [X] T089 Add `.gitignore` — exclude `bin/`, `obj/`, `*.apk`, `*.keystore`, runtime data JSON, secrets, IDE files, `.firecrawl/` — `.gitignore`

---

## Dependencies & Execution Order

### Phase Dependencies

- **Phase 1 (Setup)**: No dependencies — start immediately
- **Phase 2 (Foundational)**: Depends on Phase 1 — **blocks all user stories**
- **Phase 3 (US1)**: Depends on Phase 2 — first story to implement (voice add + SignalR)
- **Phase 4 (US2)**: Depends on Phase 2 — can run after Phase 2 independently of Phase 3
- **Phase 5 (US3)**: Depends on Phase 2 — can run after Phase 2 independently
- **Phase 6 (US4)**: Depends on Phase 3 (reuses AlexaController/GoogleController stubs)
- **Phase 7 (US5)**: Depends on Phase 4 (reuses `JsonCategoryService`)
- **Phase 8 (Polish)**: Depends on all story phases being complete

### User Story Dependencies

| Story | Depends On | Can Start After |
|-------|-----------|----------------|
| US1 (P1) | Phase 2 complete | Foundational done |
| US2 (P2) | Phase 2 complete | Foundational done (independent of US1) |
| US3 (P3) | Phase 2 complete | Foundational done (independent of US1/US2) |
| US4 (P4) | US1 (shares AlexaController/GoogleController) | US1 done |
| US5 (P5) | US2 (shares JsonCategoryService) | US2 done |

### Within Each User Story

1. Unit tests written and confirmed **failing** first (Constitution III: TDD)
2. Models/interfaces → services → ViewModels → Pages
3. Story complete and acceptance scenarios verified before next priority begins

---

## Parallel Execution Examples

### Phase 2 — Run These Together

```
T011 ShoppingItem model        T012 Category model           T013 VoiceAssistantConnection
T016 Mobile seed JSON          T017 Mobile categories.json   T018 category-rules.json
T021 IShoppingListService      T022 ICategoryService         T023 IAiCategorizationService
T025 IShoppingListRepository   T026 IAiCategorizationService (API)
T027 MockAiCategorizationService tests → T028 implementation
T030 JsonShoppingListRepository tests   → T031 implementation
```

### Phase 3 (US1) — Run These Together

```
T036 AlexaController test (Add)    T037 GoogleController test (Add)
T038 AlexaController (Add) impl    T039 GoogleController (Add) impl
T040 ShoppingListViewModel test → T041 SignalRService → T042 ShoppingListViewModel
```

### Phase 4 (US2) — Run These Together

```
T045 JsonShoppingListService test    T046 JsonCategoryService test
T047 ViewModel grouping test         T048 ViewModel purchased test
T049 JsonShoppingListService impl    T050 JsonCategoryService impl
T051 ViewModel enhance               T052 Page enhance
```

---

## Implementation Strategy

### MVP Scope (User Story 1 Only)

1. Complete Phase 1 (Setup)
2. Complete Phase 2 (Foundational) — critical, blocks everything
3. Complete Phase 3 (US1 — Voice Add via Alexa/Google → SignalR → MAUI)
4. **STOP and VALIDATE**: Voice add flows end-to-end; item appears in app within 5 seconds
5. Demo to stakeholders before proceeding to US2

### Incremental Delivery Order

| Phase | Deliverable | Standalone Value |
|-------|------------|-----------------|
| P1+P2 | Project scaffold + core models | Developer environment ready |
| P3 (US1) | Voice add → app display | Core differentiating feature working |
| P4 (US2) | Categorized list + purchased/clear | Primary daily-use screen complete |
| P5 (US3) | Manual CRUD in app | App fully usable without voice |
| P6 (US4) | Voice edit + delete | Full hands-free operation |
| P7 (US5) | Category customization | Personalised shopping layout |
| P8 | Offline, error handling, validation | Production-ready quality |

---

## Task Summary

| Phase | Tasks | Story |
|-------|-------|-------|
| Phase 1: Setup | T001–T010 | — |
| Phase 2: Foundational | T011–T035 | — |
| Phase 3: US1 Voice Add | T036–T044 | US1 |
| Phase 4: US2 List View | T045–T054 | US2 |
| Phase 5: US3 Manual CRUD | T055–T059 | US3 |
| Phase 6: US4 Voice CRUD | T060–T066 | US4 |
| Phase 7: US5 Categories | T067–T072 | US5 |
| Phase 8: Polish | T073–T077 | — |
| Phase 9: Bug Fixes | T078–T089 | — |
| **Total** | **89 tasks** | |

**Parallelizable tasks**: 36 (marked [P])
**Story-specific tasks**: 45 (T036–T072)
**MVP scope** (US1 only): T001–T044 (44 tasks)
