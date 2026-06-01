# Food Manager Constitution

## Core Principles

### I. Cross-Platform First
All UI, logic, and data layers must be implemented in shared code targeting iOS and Android only via .NET MAUI; Platform-specific code is only permitted inside `Platforms/` folders and only when no MAUI abstraction exists; Every feature must be verified to build on both targets before merging.

### II. MVVM Architecture (NON-NEGOTIABLE)
Every page must have a corresponding ViewModel; Views contain zero business logic — only data bindings and UI event forwarding; ViewModels expose `ObservableProperty` fields and `RelayCommand` methods via the CommunityToolkit.Mvvm source generators; Direct code-behind manipulation of UI controls is forbidden.

### III. Test-First (NON-NEGOTIABLE)
TDD mandatory: Tests written → approved → fail → implement; ViewModels and services are unit-tested with xUnit; MAUI-specific UI code that cannot be unit-tested must have explicit justification; Red-Green-Refactor cycle strictly enforced.

### IV. Shell Navigation
All navigation is handled exclusively through .NET MAUI Shell (`AppShell.xaml`); Routes are registered at startup; Pages must not navigate to other pages directly — navigation is triggered through ViewModel commands using `Shell.Current.GoToAsync`; Query parameters are passed via `[QueryProperty]`.

### V. Local-First Processing
All processing that can be done on-device must be done on-device; The server handles only what the client genuinely cannot — coordination, persistence across devices, or operations requiring authoritative data; Business logic lives in shared ViewModel/service layers so it can be moved between client and server without rewriting; Server load is minimized by default, and any decision to shift work server-side requires explicit justification.

### VI. Simplicity and YAGNI
Start with the minimum viable implementation; No premature abstractions or over-engineering; Dependencies are added only when a concrete need arises; Complexity must be justified by a real, present requirement.

## Technology Stack

- **Framework**: .NET MAUI (latest LTS)
- **Language**: C# 12+
- **Architecture**: MVVM via CommunityToolkit.Mvvm
- **Local Storage**: SQLite via sqlite-net-pcl
- **Testing**: xUnit + Moq
- **Target Platforms**: Android 10+, iOS 15+
- **Minimum SDK**: .NET 8

## Development Workflow

- All new pages require a corresponding ViewModel and at least one unit test before implementation begins.
- Platform-specific code must be isolated in the `Platforms/` directory with a shared interface abstraction.
- The app must build and run without errors on both Android and iOS in CI before a feature branch is merged.
- Breaking changes to navigation routes or shared data models require updating all affected pages and tests in the same commit.

## Governance

This constitution supersedes all other practices and decisions; Amendments require a written rationale and must be reflected in the version and amendment date below; All code reviews must verify compliance with MVVM separation, Shell navigation, and cross-platform build rules.

**Version**: 1.0.0 | **Ratified**: 2026-05-18 | **Last Amended**: 2026-05-18
