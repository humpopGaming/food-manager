# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Food Manager: a .NET MAUI mobile app (Android-only for v1) for a single-device shopping list with on-device AI categorisation of items into user-defined categories. A parallel Flutter rewrite (`src/FoodManager.Flutter`) also exists — check which one a task actually targets before editing, since they duplicate the same domain (shopping list, categories, on-device embedding categorisation) in different stacks.

See `CONTEXT.md` for the project's ubiquitous language (Shopping List, Item, Category, Categorisation, Strike-through, Delete) — use these exact terms, and avoid the listed synonyms, in code, comments, and commit messages.

## Commands

.NET solution (`FoodManager.slnx`) covers `src/FoodManager.Api`, `src/FoodManager.Mobile`, `src/FoodManager.Shared`, and their test projects under `tests/`.

```powershell
dotnet restore FoodManager.slnx
dotnet build FoodManager.slnx -c Release
dotnet test FoodManager.slnx                                    # all tests
dotnet test tests/FoodManager.Mobile.Tests                       # one project
dotnet test tests/FoodManager.Mobile.Tests --filter "FullyQualifiedName~ShoppingListViewModelDeleteTests"  # one class
```

Run on the Android emulator (`FoodManager_API35` AVD):
```powershell
./run.ps1             # boots emulator if needed, then builds/installs/launches the MAUI app
./deploy-maui.ps1     # MAUI: build + install + launch only, assumes emulator already running
./deploy-flutter.ps1  # Flutter: build + install + launch only, assumes emulator already running
```

Both scripts are independent and use distinct package IDs (`com.foodmanager.mobile` vs `com.example.food_manager_poc`), so both apps can be installed and run side by side on the same emulator for comparison.

Flutter app (`src/FoodManager.Flutter`) is a standard Flutter project — `flutter pub get`, `flutter test`, `flutter run` from that directory.

CI (`.github/workflows/pr-check.yml`) requires `ApplicationDisplayVersion` in `FoodManager.Mobile.csproj` to be bumped (major/minor/patch) above `main` on every PR, and runs `dotnet build`/`dotnet test` on `windows-latest` with the `maui-android` workload. Release workflow publishes a signed `.aab` to the Play Store internal track on push to `main`.

## Architecture (.NET side)

- **FoodManager.Shared** — cross-platform models (`ShoppingItem`, `Category`, `CategoryCorrection`) and services consumed by both Mobile and Api: `IShoppingListService`, `ICategoryService`, `IAiCategorizationService`/`EmbeddingCategorizationService` (on-device sentence-embedding categorisation via `IEmbedder`), `ICorrectionService`/`SqliteCorrectionService` (persists user category overrides), `UndoDeleteService`.
- **FoodManager.Mobile** — MAUI app. Strict MVVM (see Constitution below): every `Views/*.xaml` page has a matching `ViewModels/*ViewModel.cs`; views contain only bindings, no business logic; ViewModels use CommunityToolkit.Mvvm `ObservableProperty`/`RelayCommand` source generators. Navigation is exclusively via `AppShell.xaml` Shell routes and `Shell.Current.GoToAsync` from ViewModel commands — never direct page-to-page navigation. All DI registration (services, ViewModels, pages) happens in `MauiProgram.cs`. Categorisation runs fully on-device via ONNX Runtime (`OnnxEmbedder` implementing `IEmbedder`); there is no network dependency in the shopping-list path. `Popups/` holds CommunityToolkit popup views (e.g. edit-item bottom sheet) paired with their own ViewModels.
- **FoodManager.Api** — ASP.NET server, currently only for voice-assistant integrations (`Controllers/AlexaController.cs`, `Controllers/GoogleController.cs`) and a SignalR `Hubs/ShoppingHub.cs`; not used by the core local-only shopping list flow. Local `IShoppingListRepository`/`ICategoryRepository` (JSON-file backed) mirror the Shared interfaces for the server side.
- Storage: shopping items/categories persist as JSON files (`IShoppingListService`/`ICategoryService` implementations use injectable file paths, not hardcoded `FileSystem.AppDataDirectory`, so they're testable); `CategoryCorrection` records persist in SQLite (`sqlite-net-pcl`) — a deliberately separate, narrower store than the JSON data.

## Constitution (`.specify/memory/constitution.md`)

This repo follows a spec-driven workflow (spec-kit: `.specify/`, `specs/00N-*/{spec,plan,tasks}.md`). Non-negotiable project rules, enforced in review:
- **MVVM**: every page has a ViewModel; views bind only, zero business logic in code-behind.
- **Test-first**: tests before implementation, red-green-refactor.
- **Shell navigation only**: no direct page navigation; routes registered at startup; `[QueryProperty]` for params.
- **Local-first processing**: anything doable on-device stays on-device; server only for cross-device coordination — categorisation, corrections, and the shopping list itself must never require a network call.
- **YAGNI**: no dependencies or abstractions without a present, concrete need.

When starting a new feature, follow the existing `specs/00N-feature-name/` pattern (spec.md → plan.md → tasks.md) rather than inventing a different structure.