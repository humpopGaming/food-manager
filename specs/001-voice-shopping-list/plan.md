# Implementation Plan: Voice-Powered Home Shopping List

**Branch**: `001-voice-shopping-list` | **Date**: 2026-05-18 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/001-voice-shopping-list/spec.md`

## Summary

Build a voice-powered home shopping list application using .NET MAUI (Android) and an ASP.NET Core Web API backend. Users can add, edit, and delete shopping list items via Amazon Alexa or Google Home voice commands; items appear in the MAUI app within 5 seconds via SignalR push. Items are automatically categorized by an AI categorization service (mock rule-based for v1). All data is stored as embedded JSON documents (no database). Manual CRUD and category customization are available in-app.

## Technical Context

**Language/Version**: C# 13 / .NET 10

**Primary Dependencies**:
- .NET MAUI 10 (net10.0-android) — cross-platform mobile UI
- CommunityToolkit.Mvvm 8.4.0 — MVVM source generators (ObservableProperty, RelayCommand)
- Microsoft.AspNetCore.SignalR.Client — real-time push from API to MAUI
- Alexa.NET 1.18.1 — Alexa Skills Kit webhook request/response handling
- Microsoft.AspNetCore.Mvc.NewtonsoftJson 10.0.9 — required because Alexa.NET uses Newtonsoft.Json attributes; switches ASP.NET Core's JSON pipeline to Newtonsoft for the API project
- System.Text.Json — JSON serialization in MAUI app (built-in)
- Swashbuckle.AspNetCore 7.3.1 — Swagger UI for the API
- ASP.NET Core Web API (controller-based)
- xUnit + Moq — unit testing

**Storage**: Embedded JSON files (no database). MAUI reads/writes `FileSystem.AppDataDirectory/shopping-list.json` and `categories.json`; initial data seeded from embedded resources on first launch. API uses its own writable JSON store for voice-triggered mutations.

**Testing**: xUnit + Moq for ViewModels, services, and API controllers

**Target Platform**: Android 10+ / API 29+ (tested on API 35 x86_64 emulator; iOS deferred per user decision; see Complexity Tracking)

**Project Type**: Mobile app (.NET MAUI) + Web API (ASP.NET Core)

**Performance Goals**: Voice-added items reflected in the MAUI app ≤5 seconds after Alexa/Google processes the command (SC-001)

**Constraints**:
- No database — JSON files only for v1 mock data
- Internet required for voice sync and AI categorization
- Offline mode: read-only list display with offline indicator
- Android only for v1; iOS shell project created but not targeted

**Scale/Scope**: Single-user household, single shopping list, ~5 screens

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Principle | Status | Notes |
|-----------|--------|-------|
| I. Cross-Platform First (iOS + Android) | ⚠️ DEVIATION JUSTIFIED | iOS deferred; Android only for v1. MAUI project targets Android; iOS target added later with zero code changes needed. See Complexity Tracking. |
| II. MVVM Architecture (NON-NEGOTIABLE) | ✅ PASS | CommunityToolkit.Mvvm with ObservableProperty + RelayCommand throughout |
| III. Test-First (NON-NEGOTIABLE) | ✅ PASS | xUnit + Moq; every ViewModel and service has tests written before implementation |
| IV. Shell Navigation | ✅ PASS | AppShell.xaml with registered routes; GoToAsync for all navigation |
| V. Local-First Processing | ✅ PASS | JSON read/write on-device; API called only for voice webhook receipt and SignalR push |
| VI. Simplicity and YAGNI | ✅ PASS | No database, no auth complexity for v1, rule-based categorization as mock |
| SQLite (Constitution default) | ⚠️ DEVIATION JUSTIFIED | User explicitly chose JSON files for mock data phase. SQLite will be introduced when real persistence is needed. See Complexity Tracking. |

## Project Structure

### Documentation (this feature)

```text
specs/001-voice-shopping-list/
├── plan.md              # This file
├── research.md          # Phase 0 output
├── data-model.md        # Phase 1 output
├── quickstart.md        # Phase 1 output
├── contracts/           # Phase 1 output
│   ├── alexa-webhook.md
│   ├── google-webhook.md
│   └── signalr-hub.md
└── tasks.md             # Phase 2 output (created by /speckit.tasks)
```

### Source Code (repository root)

```text
src/
├── FoodManager.Mobile/                  # .NET MAUI Android app
│   ├── FoodManager.Mobile.csproj
│   ├── AppShell.xaml
│   ├── MauiProgram.cs
│   ├── Models/
│   │   ├── ShoppingItem.cs
│   │   └── Category.cs
│   ├── ViewModels/
│   │   ├── ShoppingListViewModel.cs
│   │   ├── AddEditItemViewModel.cs
│   │   └── CategoryManagementViewModel.cs
│   ├── Views/
│   │   ├── ShoppingListPage.xaml
│   │   ├── AddEditItemPage.xaml
│   │   └── CategoryManagementPage.xaml
│   ├── Services/
│   │   ├── IShoppingListService.cs
│   │   ├── JsonShoppingListService.cs
│   │   ├── ICategoryService.cs
│   │   ├── JsonCategoryService.cs
│   │   ├── IAiCategorizationService.cs
│   │   ├── MockAiCategorizationService.cs
│   │   ├── ISignalRService.cs
│   │   └── SignalRService.cs
│   └── Resources/
│       └── Data/
│           ├── shopping-list.json       # Embedded seed data
│           └── categories.json          # Embedded seed categories
│
├── FoodManager.Api/                     # ASP.NET Core Web API
│   ├── FoodManager.Api.csproj
│   ├── Program.cs
│   ├── Controllers/
│   │   ├── AlexaController.cs
│   │   ├── AlexaRequestValidator.cs
│   │   ├── GoogleController.cs
│   │   └── GoogleWebhookAuthFilter.cs
│   ├── Hubs/
│   │   └── ShoppingHub.cs
│   ├── Models/
│   │   ├── ShoppingItem.cs
│   │   └── Category.cs
│   ├── Services/
│   │   ├── IShoppingListRepository.cs
│   │   ├── JsonShoppingListRepository.cs
│   │   ├── IAiCategorizationService.cs
│   │   └── MockAiCategorizationService.cs
│   └── Data/
│       ├── shopping-list.json           # API-side writable JSON store
│       └── categories.json
│
└── FoodManager.Shared/                  # Shared DTOs (referenced by both projects)
    ├── FoodManager.Shared.csproj
    └── Dtos/
        ├── ShoppingItemDto.cs
        └── CategoryDto.cs

tests/
├── FoodManager.Mobile.Tests/            # xUnit — ViewModels + services
│   └── FoodManager.Mobile.Tests.csproj
└── FoodManager.Api.Tests/              # xUnit — API controllers + services
    └── FoodManager.Api.Tests.csproj
```

**Structure Decision**: Option 3 (Mobile + API) selected. The MAUI app is the primary client; the ASP.NET Core API acts as the voice webhook receiver and real-time push coordinator. A `Shared` class library holds DTOs used by both to avoid duplication.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|--------------------------------------|
| Android-only target (Constitution I requires both) | iOS explicitly deferred by product decision to accelerate Android delivery | Targeting both simultaneously doubles the QA surface with no current iOS users; MAUI ensures zero code changes needed when iOS is added |
| JSON storage instead of SQLite (Constitution default) | User explicitly chose JSON for mock data phase to keep setup zero-friction | SQLite requires schema migrations; for throw-away mock data, JSON seeding is faster and equally valid at this scale |
