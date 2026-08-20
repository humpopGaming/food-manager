# Feature Specification: Design System Component Library & On-Device Component Viewer

**Feature Branch**: `008-design-system-component-library`

**Created**: 2026-08-09

**Status**: Draft

**Input**: User description: "The current Android app's look does not match my designs. I have a component collection in a Claude Design project (Food Manager Design System). Build a Flutter component library from those designs, translated properly to Android (the web renditions did not translate well), viewable on an Android device in a Storybook-style viewer app before any component is consumed by the main app. The app must then use only components from this library. Agents must require a design before implementing UI. The viewer/library must add no bloat to the production build."

## Design Source of Truth *(read this first)*

The canonical design lives in the Claude Design project containing the **working prototype**, project ID `766524e8-d2c7-4bfd-afa8-538a20382724` (https://claude.ai/design/p/766524e8-d2c7-4bfd-afa8-538a20382724). Agents access it with the **DesignSync** tool (`list_files` / `get_file`). Do not invent visual values — every color, size, radius, and behavior must trace to a file in that project.

**Ground-truth hierarchy** (highest authority first):

1. `Food Manager.dc.html` — the live interactive prototype of every screen (shopping list, categories, settings, lists home, sharing, voice assistant). The project's own readme designates it "ground truth for every value in this system". What this file renders and does is the answer to any question.
2. `screenshots/*.png` and `uploads/*.png` — captured states of the prototype (checked, drag, categories, green states). Use these to visually verify a built component.
3. `components/<group>/<Name>.prompt.md` — per-component specs **extracted from the prototype** (anatomy, states, behavior). `.jsx`/`.d.ts` are web reference implementations and prop contracts — use for understanding, never port JSX literally.
4. `*Spec.dc.html` documents (`Food Manager Design Spec`, `Lists Home Design Spec`, `Lists Home Functional Spec`, `Settings Row Components Spec`, `Share List Drawer Spec`) — functional and visual spec printouts; use for behavior detail the component specs don't cover.
5. `readme.md`, `tokens/*.css`, `guidelines/*.card.html` — visual language, tokens to port to Dart, and foundation specimens.

**Conflict rule**: if any lower-numbered source disagrees with a higher one, the higher one wins (the prototype beats everything). If an agent cannot resolve a conflict, or the prototype shows something no spec describes, it MUST stop and record a `NEEDS CLARIFICATION` question for the owner instead of improvising.

**Superseded source — do not use**: the earlier project "Food Manager Design System" (`13df384c-a51e-4ef4-8455-c1cfe75883ea`) was generated from a prose description, not from the prototype, and diverges from it. It is retired from this workflow. A copy of it also sits inside the prototype project under `_ds/` — ignore that folder too.

Component inventory (from the prototype project's `components/`): `core/PillButton`, `core/Chip`, `lists/ItemRow`, `lists/CategoryRow`, `settings/SettingsRow`, `feedback/Toast`, `overlays/BottomSheet`. Screens in `Food Manager.dc.html` may reveal further recurring elements (add bar, progress indicators, drag grip, dialogs); when a needed element has no `components/` entry, derive its spec from the prototype + screenshots, record it as a translation decision, and flag it for the owner to confirm — do not silently invent it.

Key token values (from `tokens/colors.css`, for orientation — always re-read the source): canvas `#0B0E11`, card `#1E2329`, hairline `#2B3139` (dense-list inner divider `#1A1F24`), brand yellow `#FCD535`, action green `#1FD07A`, status green `#0ECB81` (voice-assistant "Enabled" only), danger red `#F6465D`. Dark-mode-only surface. Fonts: Inter (all UI text), JetBrains Mono (numerals only, tabular). Radii: 0px for rows/blocks, 6–8px for inputs/dialogs, full pill for round controls, 16px top corners on sheets. Icons are inline Lucide-style SVGs in the prototype — match their stroke weights.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Design tokens and component library exist in Flutter (Priority: P1)

As the app owner, I want the design system's tokens and components implemented as a Flutter library (`lib/design/`) inside `src/FoodManager.Flutter`, faithfully translated from the web designs to Android-native equivalents, so the app can be rebuilt on a consistent visual foundation.

**Why this priority**: everything else (viewer, exclusive consumption, migration) depends on the library existing.

**Independent Test**: `flutter test` passes for token and component tests; each component renders in a widget test with the exact token values from the design project.

**Acceptance Scenarios**:

1. **Given** the design project's `tokens/*.css`, **When** the library is built, **Then** `lib/design/tokens/` exposes the same values as Dart constants (colors, spacing, type scale, density scale, shape) with names matching the design token names.
2. **Given** a component's approved extraction spec (FR-005b), **When** its Flutter widget is implemented, **Then** every documented state AND behavior (e.g. ItemRow: unchecked/checked/locked/lifted, drag-reorder, cross-category drop; Toast: undo/info/error) is implemented and covered by a widget test.
3. **Given** the Android translation guide (see FR-004), **Then** each component file documents which web behaviors were translated and how (e.g. hover → ripple/press state, CSS transition → Flutter animation).

---

### User Story 2 - Component viewer app on Android (Priority: P2)

As the app owner, I want a Widgetbook-based component browser that runs **on an Android device/emulator**, showing every library component in all its states with adjustable knobs, so I can confirm the real Android look and feel and approve components before the app consumes them.

**Why this priority**: it is the approval gate for the library; without it components can't be signed off.

**Independent Test**: `flutter run -t lib/widgetbook_main.dart` on the `FoodManager_API35` AVD launches a browsable catalog containing every `lib/design/` component.

**Acceptance Scenarios**:

1. **Given** the viewer installed on Android, **When** browsing, **Then** every library component appears, grouped as in the design project (core / lists / feedback / overlays / settings), each with use-cases for its documented states.
2. **Given** a component use-case, **When** using knobs, **Then** at minimum text content, density (small/medium/large), and state variants can be toggled on-device.
3. **Given** a release build of the main app (`flutter build appbundle`), **Then** the AAB contains no Widgetbook code (see FR-008).

---

### User Story 3 - The app consumes only library components (Priority: P3)

As the app owner, I want the existing pages (shopping list, lists home, settings) migrated so all UI is composed from `lib/design/` components, and ad-hoc styling removed, so the shipped app matches the approved designs.

**Why this priority**: the end goal, but only safe after P1/P2 sign-off.

**Independent Test**: existing `flutter test` suite still passes; a grep of `lib/pages/` finds no hard-coded colors/text styles that bypass the design library.

**Acceptance Scenarios**:

1. **Given** a migrated page, **Then** it imports visual primitives only from `lib/design/` (pages may still use plain layout widgets: Column, Row, Padding, ListView, etc.).
2. **Given** the migrated shopping-list screen, **When** compared to the same screen in `Food Manager.dc.html`, **Then** structure, grouping, add bar, edit sheet, toast, and progress indicators match the prototype.
3. **Given** any new UI work after this feature, **Then** CLAUDE.md instructs agents to use library components exclusively and to extend the library (design-first) when a needed component doesn't exist.

---

### Edge Cases

- A design exists on the web but has no Android-sensible equivalent (e.g. hover states): the translation guide's mapping applies; if unmapped, the agent must stop and record a `NEEDS CLARIFICATION` rather than improvise.
- The design project changes after components are built: the library file's header comment records the source path and the date it was read; drift is resolved by re-reading the source, never by guessing.
- Fonts: Inter and JetBrains Mono must be bundled as app assets (Google Fonts licensing permits); numerals must use tabular figures.
- Touch targets: any design element smaller than 48dp keeps its visual size but gains a ≥48dp hit area (Android accessibility requirement) — this is a mandated translation, not a deviation.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The library MUST live at `src/FoodManager.Flutter/lib/design/` with `tokens/`, and component subfolders mirroring the design project's groups (`core/`, `lists/`, `feedback/`, `overlays/`, `settings/`), plus a single barrel export `lib/design/design.dart`.
- **FR-002**: All inventory components MUST be implemented as Flutter widgets whose visual values come only from `lib/design/tokens/` — no literal colors/sizes in component files.
- **FR-003**: Density (small/medium/large, large default) MUST be a first-class token concept driving row padding, gaps, checkbox size, grip size, and text sizes together, per the design readme, and wired to the existing `SettingsService` density setting if present.
- **FR-004**: A translation guide MUST be written at `src/FoodManager.Flutter/lib/design/ANDROID_TRANSLATION_GUIDE.md` before component implementation, mapping web idioms to Android/Flutter equivalents at minimum: hover → press/ripple, CSS transitions → explicit Flutter animations with the design's durations/easings, px → dp, web toast → design-system Toast widget (not SnackBar's default look), bottom sheet → `showModalBottomSheet` with the design's 16px top radius and drag-dismiss, 48dp minimum touch targets, back-gesture/system-navigation behavior for sheets and dialogs.
- **FR-005**: Implementation MUST be design-first and test-first: for each component, the agent (a) reads the component's `.prompt.md` AND locates the component in `Food Manager.dc.html` via DesignSync, (b) cross-checks the two and raises `NEEDS CLARIFICATION` on any disagreement (prototype wins where the answer is visually unambiguous), (c) records the translation decisions, (d) writes failing widget tests, (e) implements, (f) compares the Widgetbook rendering against the prototype/screenshots before declaring the component done. A component with no traceable source in the prototype project MUST NOT be implemented.
- **FR-005a (pipeline)**: The owner's approval flow is: owner iterates the prototype until happy → agent extracts/refreshes the component spec from the prototype → owner approves the extraction spec (FR-005b) → Flutter component built per FR-005 → owner reviews it in the Widgetbook viewer on Android → only after that sign-off may pages consume it. When the prototype changes after a component is built, the component is re-verified against the new prototype before further use.
- **FR-005b (behavior extraction — the critical step)**: The `.prompt.md` files describe visual anatomy only; **the component's behavior exists only in the prototype's implementation** — the HTML/CSS/JS inside `Food Manager.dc.html` (and the `*Spec.dc.html` functional docs). Before implementing a component, the agent MUST read the prototype's source for that component and write an extraction spec at `specs/008-design-system-component-library/extractions/<Name>.md` covering every row of this checklist (writing "none observed in prototype" where genuinely absent — never silently skipping a row):
  1. **Anatomy & layout** — parts, sizes, spacing, token usage.
  2. **Visual states** — default, checked, disabled/locked, lifted, error, empty.
  3. **Gestures** — tap, long-press (incl. hold duration), swipe left/right (incl. reveal colors and thresholds), drag (how it starts, what lifts, what happens at release).
  4. **Drag & drop semantics** — reorder within a group, moving between groups (e.g. an Item dragged into a different Category adopts it, and lands exactly where released), auto-scroll while dragging, drop-target feedback.
  5. **Data behavior** — how the component's data is grouped/sorted/derived (e.g. Items grouped by Category; uncategorised fallback; counts), what mutations an interaction causes.
  6. **Motion** — durations, easings, lift/scale, slide distances, from the prototype's CSS/JS.
  7. **Feedback loops** — toasts fired, undo affordances, haptics-equivalent cues.
  8. **Composition** — which other library components it contains or triggers (sheets, toasts, steppers).
  The extraction spec is presented to the owner for approval BEFORE any Dart is written. This is where gaps like "drag-and-drop missing" get caught — in a one-page document, not in a built component.
- **FR-005c (demo data)**: Widgetbook use-cases MUST use realistic demo data mirroring the prototype's own examples (e.g. "Whole milk" and "Free range eggs" under DAIRY, "Sourdough" under BAKERY, an overflowing-name item under UNCATEGORISED) and MUST be interactive: behavior documented in the extraction spec (checking, drag-reorder, cross-category drop, swipe) must be exercisable live in the viewer, not shown as static states only.
- **FR-006**: The Widgetbook viewer MUST be a second entrypoint (`lib/widgetbook_main.dart`) in the same Flutter project, with the `widgetbook` package as a normal dependency but imported **only** from viewer files, so tree-shaking excludes it from the production entrypoint. A `deploy/run-widgetbook.ps1` script MUST mirror `deploy/run.ps1` (boot emulator if needed, then run the viewer entrypoint).
- **FR-007**: Every component MUST have Widgetbook use-cases covering all states AND behaviors documented in its extraction spec (per FR-005c, interactive with realistic demo data) before it may be consumed by `lib/pages/`.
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

- **SC-001**: All inventory components render on an Android emulator in the viewer, each with all documented states browsable, and each visually matching its prototype counterpart (owner sign-off per component).
- **SC-002**: 100% of visual constants in `lib/design/` components resolve to tokens; zero literal color values in component files.
- **SC-003**: `flutter test` passes with new widget tests for every component (≥1 test per documented state and per documented behavior in its extraction spec).
- **SC-007**: Every implemented component has an owner-approved extraction spec in `specs/008-design-system-component-library/extractions/`; no component exists without one.
- **SC-004**: Release AAB contains no Widgetbook code; size increase attributable only to bundled fonts.
- **SC-005**: After migration, each app screen is visually consistent with its counterpart in `Food Manager.dc.html` (owner sign-off on device).
- **SC-006**: CLAUDE.md contains the design-first, exclusivity, and viewer-gate rules.

## Assumptions

- **Light + dark mode (updated 2026-08-15, supersedes the line below)**: the prototype (`Food Manager.dc.html` / `tokens/colors.css`) defines only a single dark palette — no light-mode treatment exists anywhere in the design project to trace. Owner decision (2026-08-15): dark mode still traces 1:1 to the prototype as ground truth; light mode is designed by the agent following the same design language (same radii, spacing, motion, type roles, density scale — only the color token *values* differ) since no prototype source exists for it. Record the derived light palette in `lib/design/tokens/colors.dart` alongside the ported dark one, both as first-class `ThemeData` (light/dark), not just color swaps.
- ~~Dark mode only — the design system defines a single dark surface; no light theme is built.~~ (superseded above)
- The design project is stable during implementation; if it changes, re-read via DesignSync before continuing.
- Icons: the prototype inlines Lucide-style SVGs per use (24×24, 1.8–1.9px stroke, heavier for checks/deletes). In Flutter, use the `lucide_icons`-style outlined set or port the exact SVG paths; match stroke weights to the prototype. Record this as a translation decision.
- Widgetbook (pub.dev `widgetbook`) is the viewer package; no cloud/Widgetbook-Hub account is needed — on-device browsing only.
- P3 migration covers the existing three tabs (shopping list, lists, settings); no new screens are designed in this feature.
- The .NET API and server are untouched by this feature.
