# Feature Specification: Design System Component Library & On-Device Component Viewer

**Feature Branch**: `008-design-system-component-library`

**Created**: 2026-08-09

**Status**: Draft

**Input**: User description: "The current Android app's look does not match my designs. I have a component collection in a Claude Design project (Food Manager Design System). Build a Flutter component library from those designs, translated properly to Android (the web renditions did not translate well), viewable on an Android device in a Storybook-style viewer app before any component is consumed by the main app. The app must then use only components from this library. Agents must require a design before implementing UI. The viewer/library must add no bloat to the production build."

## Design Source of Truth *(read this first)*

The canonical design lives in the Claude Design project **"Food Manager Design System"**, project ID `13df384c-a51e-4ef4-8455-c1cfe75883ea` (https://claude.ai/design/p/13df384c-a51e-4ef4-8455-c1cfe75883ea). Agents access it with the **DesignSync** tool (`list_files` / `get_file`). Do not invent visual values — every color, size, radius, and behavior must trace to a file in that project.

Project layout (as of 2026-08-09):

- `readme.md` — overall visual language: voice, color, type, density, shape, borders, animation rules. **Read in full before any component work.**
- `tokens/` — `colors.css`, `fonts.css`, `typography.css`, `spacing.css`, `shape.css`. These are the tokens to port to Dart.
- `components/<group>/<Name>.prompt.md` — the authoritative per-component spec (anatomy, states, behavior). `.jsx`/`.d.ts` are web reference implementations and prop contracts — use for understanding, never port JSX literally.
- `guidelines/*.card.html` — foundation specimens (color, type, spacing, icons).
- `ui_kits/shopping-list/` — full-screen interactive reference of the target shopping-list screen.

Component inventory (13): `list/Checkbox`, `list/DragGrip`, `list/ItemRow`, `list/ListRow`, `list/ProgressBar`, `list/CategoryHeader`, `feedback/Toast`, `feedback/ConfirmDialog`, `forms/AddBar`, `forms/QuantityStepper`, `sheets/EditItemSheet`, `sheets/PickerSheet`, `settings/SettingsRow`.

Key token values (from `tokens/colors.css`, for orientation — always re-read the source): canvas `#0B0E11`, card `#1E2329`, hairline `#2B3139`, locked `#0D1013`, brand yellow `#FCD535`, active green `#1FD07A`, danger red `#F6465D`, text primary `#EAECEF` / secondary `#9AA3AF` / muted `#707A8A` / disabled `#454B54`, on-track `#0ECB81`. Dark-mode-only surface. Fonts: Inter (all UI text), JetBrains Mono (numerals only, tabular). Radii: 0px for rows/headers/dividers, full pill (stadium) for controls, 16px top corners on sheets — nothing in between.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Design tokens and component library exist in Flutter (Priority: P1)

As the app owner, I want the design system's tokens and components implemented as a Flutter library (`lib/design/`) inside `src/FoodManager.Flutter`, faithfully translated from the web designs to Android-native equivalents, so the app can be rebuilt on a consistent visual foundation.

**Why this priority**: everything else (viewer, exclusive consumption, migration) depends on the library existing.

**Independent Test**: `flutter test` passes for token and component tests; each component renders in a widget test with the exact token values from the design project.

**Acceptance Scenarios**:

1. **Given** the design project's `tokens/*.css`, **When** the library is built, **Then** `lib/design/tokens/` exposes the same values as Dart constants (colors, spacing, type scale, density scale, shape) with names matching the design token names.
2. **Given** a component's `.prompt.md` spec, **When** its Flutter widget is implemented, **Then** every documented state (e.g. ItemRow: unchecked/checked/locked/lifted; Toast: undo/info/error) is representable via constructor parameters and covered by a widget test.
3. **Given** the Android translation guide (see FR-004), **Then** each component file documents which web behaviors were translated and how (e.g. hover → ripple/press state, CSS transition → Flutter animation).

---

### User Story 2 - Component viewer app on Android (Priority: P2)

As the app owner, I want a Widgetbook-based component browser that runs **on an Android device/emulator**, showing every library component in all its states with adjustable knobs, so I can confirm the real Android look and feel and approve components before the app consumes them.

**Why this priority**: it is the approval gate for the library; without it components can't be signed off.

**Independent Test**: `flutter run -t lib/widgetbook_main.dart` on the `FoodManager_API35` AVD launches a browsable catalog containing every `lib/design/` component.

**Acceptance Scenarios**:

1. **Given** the viewer installed on Android, **When** browsing, **Then** every library component appears, grouped as in the design project (list / feedback / forms / sheets / settings), each with use-cases for its documented states.
2. **Given** a component use-case, **When** using knobs, **Then** at minimum text content, density (small/medium/large), and state variants can be toggled on-device.
3. **Given** a release build of the main app (`flutter build appbundle`), **Then** the AAB contains no Widgetbook code (see FR-008).

---

### User Story 3 - The app consumes only library components (Priority: P3)

As the app owner, I want the existing pages (shopping list, lists home, settings) migrated so all UI is composed from `lib/design/` components, and ad-hoc styling removed, so the shipped app matches the approved designs.

**Why this priority**: the end goal, but only safe after P1/P2 sign-off.

**Independent Test**: existing `flutter test` suite still passes; a grep of `lib/pages/` finds no hard-coded colors/text styles that bypass the design library.

**Acceptance Scenarios**:

1. **Given** a migrated page, **Then** it imports visual primitives only from `lib/design/` (pages may still use plain layout widgets: Column, Row, Padding, ListView, etc.).
2. **Given** the migrated shopping-list screen, **When** compared to `ui_kits/shopping-list/index.html`, **Then** structure, grouping, add bar, edit sheet, toast, and progress bar match the design.
3. **Given** any new UI work after this feature, **Then** CLAUDE.md instructs agents to use library components exclusively and to extend the library (design-first) when a needed component doesn't exist.

---

### Edge Cases

- A design exists on the web but has no Android-sensible equivalent (e.g. hover states): the translation guide's mapping applies; if unmapped, the agent must stop and record a `NEEDS CLARIFICATION` rather than improvise.
- The design project changes after components are built: the library file's header comment records the source path and the date it was read; drift is resolved by re-reading the source, never by guessing.
- Fonts: Inter and JetBrains Mono must be bundled as app assets (Google Fonts licensing permits); numerals must use tabular figures.
- Touch targets: any design element smaller than 48dp keeps its visual size but gains a ≥48dp hit area (Android accessibility requirement) — this is a mandated translation, not a deviation.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The library MUST live at `src/FoodManager.Flutter/lib/design/` with `tokens/`, and component subfolders mirroring the design project's groups (`list/`, `feedback/`, `forms/`, `sheets/`, `settings/`), plus a single barrel export `lib/design/design.dart`.
- **FR-002**: All 13 inventory components MUST be implemented as Flutter widgets whose visual values come only from `lib/design/tokens/` — no literal colors/sizes in component files.
- **FR-003**: Density (small/medium/large, large default) MUST be a first-class token concept driving row padding, gaps, checkbox size, grip size, and text sizes together, per the design readme, and wired to the existing `SettingsService` density setting if present.
- **FR-004**: A translation guide MUST be written at `src/FoodManager.Flutter/lib/design/ANDROID_TRANSLATION_GUIDE.md` before component implementation, mapping web idioms to Android/Flutter equivalents at minimum: hover → press/ripple, CSS transitions → explicit Flutter animations with the design's durations/easings, px → dp, web toast → design-system Toast widget (not SnackBar's default look), bottom sheet → `showModalBottomSheet` with the design's 16px top radius and drag-dismiss, 48dp minimum touch targets, back-gesture/system-navigation behavior for sheets and dialogs.
- **FR-005**: Implementation MUST be design-first and test-first: for each component, the agent (a) reads the component's `.prompt.md` via DesignSync, (b) records the translation decisions, (c) writes failing widget tests, (d) implements. A component without a design source in the project MUST NOT be implemented.
- **FR-006**: The Widgetbook viewer MUST be a second entrypoint (`lib/widgetbook_main.dart`) in the same Flutter project, with the `widgetbook` package as a normal dependency but imported **only** from viewer files, so tree-shaking excludes it from the production entrypoint. A `deploy/run-widgetbook.ps1` script MUST mirror `deploy/run.ps1` (boot emulator if needed, then run the viewer entrypoint).
- **FR-007**: Every component MUST have Widgetbook use-cases covering all documented states before it may be consumed by `lib/pages/`.
- **FR-008**: The production AAB MUST NOT grow by more than the fonts' size plus a small margin: verify by comparing `flutter build appbundle` output size before/after, and confirm no `widgetbook` classes ship (tree-shaking check). Fonts (Inter, JetBrains Mono) are the only intended asset additions.
- **FR-009**: CLAUDE.md MUST be updated with: the design project ID and DesignSync usage; the design-first rule (no UI implementation without a design source + translation notes); the library-exclusivity rule for pages; the Widgetbook approval gate.
- **FR-010**: Existing pages MUST be migrated to the library (P3) without changing domain behavior — repositories/services untouched; only `lib/pages/` and `main.dart` theming change.

### Key Entities

- **Design token**: named visual constant (color, spacing step, type style, density scale, radius) ported 1:1 from `tokens/*.css`.
- **Component**: a Flutter widget in `lib/design/`, traceable to one `components/<group>/<Name>.prompt.md`, with states as parameters.
- **Use-case**: a Widgetbook entry demonstrating one component state combination.
- **Translation decision**: a recorded mapping from a web behavior to its Android equivalent, kept in the component file header or the translation guide.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: All 13 components render on an Android emulator in the viewer, each with all documented states browsable.
- **SC-002**: 100% of visual constants in `lib/design/` components resolve to tokens; zero literal color values in component files.
- **SC-003**: `flutter test` passes with new widget tests for every component (≥1 test per documented state).
- **SC-004**: Release AAB contains no Widgetbook code; size increase attributable only to bundled fonts.
- **SC-005**: After migration, the shopping-list screen is visually consistent with `ui_kits/shopping-list/` (owner sign-off on device).
- **SC-006**: CLAUDE.md contains the design-first, exclusivity, and viewer-gate rules.

## Assumptions

- Dark mode only — the design system defines a single dark surface; no light theme is built.
- The design project is stable during implementation; if it changes, re-read via DesignSync before continuing.
- Icons: the design flags its icons as stroke-style substitutes, not a final icon set. Use Material Symbols outlined icons matching the spec's stroke feel; swap later if a real icon set is provided. Record this as a translation decision.
- Widgetbook (pub.dev `widgetbook`) is the viewer package; no cloud/Widgetbook-Hub account is needed — on-device browsing only.
- P3 migration covers the existing three tabs (shopping list, lists, settings); no new screens are designed in this feature.
- The .NET API and server are untouched by this feature.
