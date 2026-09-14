# Feature Specification: MVP Polish & Test-Readiness

**Feature Branch**: `014-mvp-polish`

**Created**: 2026-09-09

**Status**: Draft

**Input**: User description: "We have an MVP. Before inviting external testers we need a
pass of polish and the small details that make an app feel finished and professional.
Document every detail in priority order so none of it is lost, and define a spec for each
so we can hold the work to a bar."

## Context

The shopping-list flow, on-device categorisation, multi-list, sharing, and the Alexa
connect experience are all built (specs 002–013). The app is functionally an MVP. What
separates it from a product a stranger will trust is craft: response timing, feedback,
recoverability, consistent spacing and colour, honest empty states, and the operational
plumbing (crash reports, a feedback channel) that makes a test cohort useful.

This feature was originally **perceived-quality and craft only**, scoped against the old
design source of truth (`DESIGN.md`, itself derived from the Claude Design prototype
`766524e8`). That framing is now superseded (2026-09-14): a full visual + functional
redesign against a new set of Google Stitch designs has been folded into this spec (see
"App Redesign (Stitch)" below), and `DESIGN.md`/`766524e8` are historical. The original
P1–P3 craft items below remain a valid backlog in their own right, independent of the
redesign, but any of their acceptance criteria that reference the old prototype/DESIGN.md
are superseded by whatever the Stitch design specifies for that screen once it is
redesigned.

Explicit non-goals — **for the P1–P3 craft backlog specifically** (the redesign below has
its own, separate scope):

- No new user-facing capability, beyond what a redesigned unit's gap analysis requires (see
  below) — that exception applies only to units going through the redesign process, not to
  the craft backlog items.
- No change to any model in `lib/models` or `FoodManager.Shared`.
- No change to `FoodManager.Api`, infra, or the sync/voice contracts.
- No new heavy dependency beyond the two named below (`url_launcher`,
  `firebase_crashlytics`), each justified against Constitution Principle V in its story.

The priority-ordered checklist is [polish-backlog.md](polish-backlog.md). This document is
the requirements contract: each polish item is a **User Story** below, tagged **P1/P2/P3**,
independently testable and independently shippable.

## App Redesign (Stitch)

**Added**: 2026-09-14, via a grilling session establishing process before any design work
started. **Revised**: 2026-09-14, same day, after a live browser session against the real
Stitch project confirmed what's actually extractable and the user chose to hand Claude more
control. **Status**: process agreed; screens have been *looked at* (verifying extraction
fidelity) but no screen has actually been redesigned yet. This section is the handoff for
whichever session picks up the actual redesign work.

**What**: the whole app gets a new look and feel from designs the user built in Google
Stitch (project "FreshList Shopping App", `stitch.withgoogle.com/projects/5506409629029201803`),
matched 1:1 per screen, sheet, and popup. `DESIGN.md` is superseded as of this spec; Stitch
is the new design source of truth. The existing `lib/design/` component library is being
rebuilt — the old one "never did what was wanted" — using the same in-repo location (see
`docs/adr/0004-redesign-component-library-stays-in-repo.md`: kept in-repo rather than
extracted to a cross-project package, deliberately, since a prior extraction attempt didn't
pay off).

**Verified Stitch extraction capability** (2026-09-14, via a logged-in browser session —
see terminology note below on how to reconnect):
- The Stitch canvas is real DOM inside an iframe, not a flat image — colors, font family
  names, screen pixel dimensions, and icon names are all readable directly from the page,
  not just visually inspectable. Confirmed values already read from the "Botanical Market &
  Pantry" token board: Primary `#3A7D44`, Secondary `#52B788`, Tertiary `#E8F5E9`, Neutral
  `#1E293B`; a single type family, **Plus Jakarta Sans**, for headline/body/label (this
  replaces `DESIGN.md`'s Bricolage Grotesque + Hanken Grotesk pairing).
- The project's screens seen so far: Botanical Market & Pantry (token board), Share List
  Sheet, Delete List Confirmation, Shopping List (incl. a "Context Menu Open" state),
  Manage Categories, Customize Category Sheet, Settings, My Lists (All Lists Directory),
  Edit List Sheet, and a Prototype entry point. More may exist off-canvas.
- Stitch keeps its own AI-chat revision history per project, which is also readable —
  it already contains real design decisions the user made *before* this spec existed (e.g.
  on the Delete List Confirmation sheet: keep the crimson "Yes, Delete List" / neutral pill
  "Keep List (Cancel)" button treatment, match the Share List Sheet's scrim/overlay
  standard, remove the confirmation checkbox). Read this history for a screen before
  redesigning it — it's a source of prior intent, not just the static frame.
- **Export panel** (select a screen on canvas → Export): real formats are offered — AI
  Studio, Figma, **MCP**, Netlify, Lovable, Bolt, **.zip**, **Code to Clipboard**, Project
  Brief. `.zip` and Code to Clipboard produce real HTML/CSS/image files per screen with no
  MCP dependency — prefer these for extraction; verification can compare actual computed
  styles, not just pixels.
- **Confirmed limitation**: selecting all screens at once (Ctrl+A) disables the MCP export
  option — MCP export only works with a single screen (or a small subset) selected, not the
  whole project at once. So MCP is not a viable path to an upfront bulk token pass; use
  `.zip`/Code to Clipboard per screen (or a manual multi-screen export pass) for that
  instead, reserving MCP (when connected) for pulling one screen's live design during that
  screen's own unit of work.
- Never trigger an actual export/build action (e.g. "Build with AI Studio") without the
  user's go-ahead — it sends the user's project data to a third-party Google service under
  their account.

**Terminology**:
- **Unit** — one screen, one sheet, or one popup. Still the smallest thing that gets its
  own gap analysis and its own entry in `tasks.md`, but see the control model below for how
  units are now grouped for review.
- **Gap analysis** — for a unit, before implementation: identify (a) design elements the
  app doesn't yet have, and (b) functionality gaps needed to support the new design.
  Written inline in `tasks.md` directly above that unit's implementation tasks.
- **Library promotion** — moving a component built and approved inline inside a page's unit
  into the shared `lib/design/` location, once confirmed reusable.

**Control model** (revised 2026-09-14 — supersedes the original one-unit-at-a-time,
ask-before-proceeding model): the user has handed Claude control of the redesign process.
Claude drives it end-to-end and checks in for direction only at the points below or when
genuinely blocked — not before every individual decision.
- A screen and all of its own sheets/popups are now built together as one reviewed
  increment (previously each was a separate sign-off gate). `tasks.md` still lists them as
  separate units for tracking, but they ship and get reviewed as a group.
- **Check-in cadence: after each full screen** (plus its sheets). Claude presents a
  side-by-side comparison (Stitch screenshot vs. the app on `FoodManager_API35`) and waits
  for the user to confirm they're happy before starting the next screen.
- **Fidelity rule (revised)**: where Stitch can't be matched 1:1 on real Android (dynamic
  text length, OS font scaling, back-gesture behaviour, keyboard insets, etc.), Claude uses
  its own judgement by default (documented Android/Material adaptation practice) rather
  than stopping immediately. Genuinely ambiguous or high-impact calls are still flagged —
  batched into that screen's check-in, not as a mid-build interruption.
- Ordering, exact component boundaries, and gap-analysis content are all Claude's call;
  outstanding open questions get raised at the next check-in rather than blocking progress.

**Process per screen** (a screen + its own sheets/popups, per the control model above):
1. Pull the screen's Stitch design: prefer `.zip`/Code to Clipboard export (real HTML/CSS,
   no MCP dependency) or live MCP for a single screen; read that screen's Stitch AI-chat
   history too, for prior decisions already made about it.
2. Write the gap analysis inline in `tasks.md` for each unit (the screen and each of its
   sheets/popups) it touches.
3. Branch off the long-lived `app-redesign` feature branch.
4. Build it in-app, bundling any new functionality the gap analysis found into the same
   branch — a reviewed screen must be fully functional, never a visual-only shell.
5. Verify: screenshot Stitch's own preview and screenshot the running app on
   `FoodManager_API35`, compare directly (supplementing, not replacing, the existing
   CLAUDE.md Definition-of-Done emulator/integration-test rules).
6. Once approved and confirmed reusable, promote components into `lib/design/`. Old
   components with zero remaining callers are deleted immediately; components still used
   by not-yet-redesigned screens are marked `@Deprecated` (noting the replacement) until
   their last caller converts, then deleted in a final cleanup pass. The app must never be
   left non-buildable mid-transition.
7. Check in with the user (see cadence above) with the comparison and any batched open
   questions; on approval, merge the sub-branch back into `app-redesign` and move to the
   next screen, starting with the most foundational (e.g. Shopping List — it already
   exercises list rows, category headers, add bar, and sheets) so the earliest promoted
   components are the highest-leverage ones.
8. Once every screen and the library are done, merge `app-redesign` into `main`.

**Branching**: `main` → long-lived `app-redesign` feature branch → one short-lived
sub-branch per screen (covering that screen and its own sheets), merged back into
`app-redesign` after each check-in, repeated until the whole app + library are redesigned,
then `app-redesign` merges to `main`. This spec (`014-mvp-polish`) covers both the craft
backlog and this redesign; `tasks.md` carries one task-group per unit alongside the P1–P3
craft tasks.

**Deliverable — a learning skill**: after the *first* screen ships (not before — no real
experience to encode yet), author a personal/global (not repo-scoped) Claude Code skill for
converting a Google Stitch design into working app functionality, asking clarifying
questions per project. Update it after every subsequent screen with process refinements and
the user's specific design likes/dislikes — a running taste profile, not just a mechanical
process doc.

**Not yet done**: no screen has actually been redesigned — the browser session on
2026-09-14 was purely to verify extraction fidelity (see above). Actual implementation
starts with the Shopping List screen.

## Clarifications

### Session 2026-09-09

- Q: Does "add crash reporting" widen the analytics consent surface? → A: Crashlytics is
  gated behind the **same** consent toggle as the existing Firebase Analytics
  (`AnalyticsService` consent gate, spec 012). Off = no crash uploads. Disclosure copy
  updated to name crash diagnostics. No new toggle.
- Q: What is "instant" for optimistic item insert? → A: The row is on screen within one
  frame (≤16ms) of the submit action; the category assignment settles within the existing
  spec 011 budget (~300ms) and animates rather than pops.
- Q: What text scale must the UI survive without clipping or overflow? → A: Up to and
  including Android's 200% font-size accessibility setting (`textScaler` 2.0).
- Q: Which motion duration is the house standard? → A: 150–250ms for in-place transitions
  (row insert/remove, category settle, tab content), standard `Curves.easeInOut` /
  `easeOutCubic`; anything longer is a bug unless it is a deliberate celebratory moment.
- Q: Does the feedback email count as sending user data off-device? → A: No — it opens the
  user's own mail client with a draft; the user chooses to send. Body contains app
  version, Android version, device model only. No list/item/category content, no email
  address auto-filled by us.

## User Scenarios & Testing *(mandatory)*

---

### User Story P1-1 — The add-item loop is frictionless (Priority: P1)

The single most-used path in the app. A user adding several items in a row should be able
to type, submit, type, submit — without the keyboard dismissing, without re-tapping the
field, and without fighting the app over whitespace or accidental duplicates.

**Why this priority**: Highest-frequency interaction; every tester exercises it dozens of
times in the first session. Friction here colours the whole impression.

**Independent Test**: On the emulator, add ten items in sequence using only the on-screen
keyboard's submit key. Confirm no tap other than typing was needed, all ten landed, and a
deliberate duplicate produced a nudge, not a second identical row.

**Acceptance Scenarios**:

1. **Given** the add-item field is focused and the user submits an item, **When** the item
   is added, **Then** the field clears, keeps focus, and the keyboard stays visible.
2. **Given** a user types `"  Milk  "` with leading/trailing spaces, **When** they submit,
   **Then** the stored item is `"Milk"`.
3. **Given** an item named `"milk"` is already on the active list, **When** the user
   submits `"Milk"` again, **Then** the app surfaces a brief, non-blocking "already on the
   list" indication and does not create a second row. (Existing `DuplicateItemException`
   path — this story only asserts the UX of it: quiet, in-place, non-modal.)
4. **Given** the user submits an item, **When** the row appears, **Then** it is visible
   within one frame; a category is not required for the row to render.
5. **Given** the field is empty or whitespace-only, **When** the user submits, **Then**
   nothing is added and no error is shown.

---

### User Story P1-2 — Every destructive action is undoable (Priority: P1)

Deleting an item, deleting a category, clearing checked items, and deleting a list each
offer an undo that is reachable (not off-screen), readable (long enough to act on), and
survives an incidental navigation.

**Why this priority**: Data loss with no recovery is the fastest way to lose a tester's
trust. The mechanism partly exists; the gap is consistency and reach.

**Independent Test**: For each of the four destructive actions, perform it, confirm an
undo affordance appears for at least 4 seconds, tap it, and confirm the exact prior state
is restored (including position/order and category).

**Acceptance Scenarios**:

1. **Given** a user deletes an item, **When** the confirmation feedback appears, **Then**
   it includes an "Undo" action visible for ≥ 4 seconds and positioned clear of the system
   nav bar and the add-item field.
2. **Given** the undo affordance is showing, **When** the user navigates to another tab
   and back within its lifetime, **Then** undoing still restores the item (or the
   affordance persists / re-presents).
3. **Given** a user deletes a category containing items, **When** they undo, **Then** the
   category and every item's category assignment is restored exactly.
4. **Given** a user clears checked items, **When** they undo, **Then** all cleared items
   return with their checked state intact.
5. **Given** a user deletes a list, **When** they undo within the affordance lifetime,
   **Then** the list and its full contents return.
6. **Given** a destructive action with a genuinely irreversible consequence (e.g. leaving a
   shared list), **When** invoked, **Then** it uses an explicit confirm dialog instead of
   optimistic-undo, and this distinction is documented in the story's design notes.

---

### User Story P1-3 — Haptic feedback is consistent and complete (Priority: P1)

A single light haptic on the physical-feeling moments: item added, item struck through /
un-struck, item deleted, reorder drop, pull-to-refresh trigger. Same intensity everywhere.
Honours the OS "touch feedback" / vibration setting.

**Why this priority**: On Android this is the cheapest, highest-return signal of quality,
and partial coverage (present in 4 files, absent elsewhere) reads as inconsistency.

**Independent Test**: Walk every interactive surface on a device with haptics on, then
again with system haptics off. Confirm the five named moments fire exactly one light
impact each with haptics on, and none fire with the system setting off.

**Acceptance Scenarios**:

1. **Given** haptics are enabled, **When** the user completes any of the five named
   moments, **Then** exactly one `HapticFeedback.lightImpact` (or `selectionClick` for
   strike-through) fires.
2. **Given** the OS touch-feedback / vibration setting is off, **When** any of those
   moments occur, **Then** no haptic fires.
3. **Given** a rapid sequence of adds, **When** items are added in quick succession,
   **Then** haptics do not stack into a buzz (debounced to one per discrete action).
4. **Given** a non-committal interaction (scrolling, opening a sheet), **When** it occurs,
   **Then** no haptic fires — haptics are reserved for state changes.

---

### User Story P1-4 — Optimistic UI, no blocking spinners (Priority: P1)

Actions land visually before their async work completes. Categorisation in particular
never blocks the row: the item appears immediately in an "uncategorised" position and
animates into its category when the on-device model settles.

**Why this priority**: Perceived speed is speed. A 300ms spinner on the core loop makes a
fast app feel slow.

**Independent Test**: With the ONNX model artificially slowed, add an item and record the
screen. Confirm the row is present and interactive immediately and its move into a
category is a 150–250ms animated transition, not a pop, with no spinner overlaying the
list at any point.

**Acceptance Scenarios**:

1. **Given** a user adds an item, **When** categorisation is still running, **Then** the
   row is already visible, tappable, strike-through-able, and deletable.
2. **Given** categorisation completes, **When** the category is assigned, **Then** the row
   animates to its grouped position over 150–250ms.
3. **Given** categorisation fails or the model is unavailable, **When** the timeout is
   reached, **Then** the item settles into "Uncategorised" silently — no error dialog.
4. **Given** any list mutation, **When** it is persisted to `json_store`, **Then** the
   write happens off the frame and a persistence failure surfaces as a non-blocking
   toast, not a spinner or a crash.

---

### User Story P1-5 — Crash and non-fatal error reporting (Priority: P1)

Before external testers, wire `firebase_crashlytics` so that a crash or a caught
unexpected exception is reported with stack trace, app version, and device model —
gated behind the existing analytics consent toggle.

**Why this priority**: Without it, "the app crashed" from a tester is unactionable and the
testing cohort is wasted. `firebase_core` is already integrated; the incremental cost is
small and bounded.

**Constitution note (Principle V / IV)**: One new dependency, `firebase_crashlytics`.
Justified: external testing is the concrete present need and manual repro from tester
prose is not viable. No new consent surface — reuses `AnalyticsService`'s gate and the
spec 012 disclosure (copy amended to name crash diagnostics). No user data (no list/item
/category content, no identifier) is attached to reports.

**Independent Test**: With consent ON, trigger a deliberate debug-only crash and a caught
test exception; confirm both appear in the Crashlytics console with correct version and
device. Toggle consent OFF, repeat; confirm nothing is uploaded.

**Acceptance Scenarios**:

1. **Given** analytics/diagnostics consent is ON, **When** the app crashes (uncaught) or
   an unexpected exception is caught by the app's error handler, **Then** a report reaches
   Crashlytics with stack trace, `pubspec` version+build, and device model.
2. **Given** consent is OFF, **When** a crash or caught exception occurs, **Then** no
   report is transmitted and nothing is queued for later upload.
3. **Given** the app is a local debug build without `google-services.json`, **When** it
   starts, **Then** Crashlytics init is guarded exactly as `Firebase.initializeApp`
   already is and the app runs normally.
4. **Given** a report is generated, **When** its payload is inspected, **Then** it
   contains no list names, item names, category names, email, or account id.
5. **Given** Flutter framework errors, **When** one occurs, **Then** `FlutterError.onError`
   and `PlatformDispatcher.instance.onError` both route to the reporter.

---

### User Story P1-6 — In-app feedback channel (Priority: P1)

A "Send feedback" row in Settings opens the user's mail client with a pre-addressed draft
whose body is pre-filled with app version+build, Android version, and device model, plus a
prompt for what they were doing.

**Why this priority**: Testers will not leave the app to file a structured issue. A
one-tap pre-filled email is the difference between feedback and silence, and it feeds the
Notion "Work items" board.

**Constitution note (Principle V)**: One new dependency, `url_launcher` (was previously in
the project, dropped 2026-09-04 with the Alexa hand-off). Re-justified: `mailto:` launch
is the minimal mechanism; no in-app form/backend is built. If `url_launcher` is judged too
heavy for one `mailto:`, the fallback is a platform channel / `Share` intent — decided in
`plan.md`.

**Independent Test**: Tap "Send feedback" on a device with a mail app; confirm the
compose screen opens with the correct recipient and a body containing the live version,
Android version, and device model. On a device with no mail app, confirm a graceful
"no email app found — here's the address" message.

**Acceptance Scenarios**:

1. **Given** the user is in Settings, **When** they tap "Send feedback", **Then** their
   mail client opens with recipient pre-filled and a subject like
   `Food Manager feedback (v0.1.011+6)`.
2. **Given** the draft opens, **When** the user reads the body, **Then** it contains app
   version+build, Android version, device model, and a `--- what were you doing? ---`
   prompt line, and nothing else auto-filled.
3. **Given** no email client is installed, **When** the user taps the row, **Then** a
   dialog shows the address as selectable text and does not crash.
4. **Given** the user has an unsent draft item in the add field elsewhere, **When** they
   open feedback, **Then** nothing in their list data is included in the email.

---

### User Story P2-1 — Spacing snaps to the token scale (Priority: P2)

Every screen's outer padding, inter-element gaps, and list insets are drawn from
`design/tokens/spacing.dart` (4 / 8 / 12 / 16 / 24 …). No literal `EdgeInsets` with
off-scale values.

**Why this priority**: Misaligned padding is the thing users feel but cannot name; it is
the largest single contributor to "looks slightly off". High visibility, low risk.

**Independent Test**: Static audit — grep `lib/` for `EdgeInsets` / `SizedBox` literals
not sourced from a spacing token; the list is empty or every exception is annotated with a
one-line justification. Visual: overlay an 8pt grid screenshot on each screen; primary
edges align.

**Acceptance Scenarios**:

1. **Given** any screen widget, **When** its layout constants are inspected, **Then**
   spacing values reference spacing tokens, not raw numbers.
2. **Given** the four main surfaces (Lists Home, Shopping List, Category Management,
   Settings), **When** compared side by side, **Then** outer horizontal padding is
   identical.
3. **Given** a list row, **When** measured across Lists Home and Shopping List, **Then**
   vertical rhythm (row height, separator inset) matches the unified row component
   (spec 010).
4. **Given** a new off-scale value is genuinely needed, **When** it is introduced, **Then**
   it is added as a named token, not inlined.

---

### User Story P2-2 — One accent colour, applied consistently (Priority: P2)

The primary action on every screen (add, save, connect, confirm) uses the same accent
treatment from the theme. Secondary/tertiary actions never use the accent. Destructive
actions use the one designated danger colour.

**Why this priority**: Colour consistency is a strong, cheap professionalism signal;
inconsistency reads as "assembled from parts".

**Independent Test**: Screenshot every screen; the accent colour appears on exactly one
primary control per screen and nowhere decorative. Destructive actions use exactly one
colour app-wide.

**Acceptance Scenarios**:

1. **Given** any screen with a primary action, **When** inspected, **Then** that control
   uses `fmColors` accent and is the only accent-coloured interactive element.
2. **Given** any destructive control, **When** inspected, **Then** it uses the single
   danger token, in both light and dark themes.
3. **Given** a disabled primary action, **When** rendered, **Then** it uses the defined
   disabled-accent token, not opacity-hacked accent.
4. **Given** the current design source of truth for that screen (the Stitch design once
   the screen is redesigned; `DESIGN.md`/prototype `766524e8` before that, now historical),
   **When** accent usage is compared, **Then** it matches.

---

### User Story P2-3 — Honest, helpful empty and error states (Priority: P2)

First launch teaches rather than showing a blank screen. An empty list and an empty
category are visually distinct and labelled. The local shopping-list path never surfaces a
network/connectivity error because it has no network dependency.

**Why this priority**: Empty states are a tester's first screen. A blank canvas says
"unfinished"; a one-line hint says "designed".

**Independent Test**: Fresh install → first screen shows a teaching empty state with a
concrete next action. Create a category, leave it empty → its empty state differs from the
whole-list empty state. Enable airplane mode → add/strike/delete/categorise all work with
zero error surfaces.

**Acceptance Scenarios**:

1. **Given** a fresh install with no lists, **When** the app opens, **Then** the screen
   shows a short teaching line and a single obvious call to action (e.g. "Add your first
   list").
2. **Given** a list with no items, **When** viewed, **Then** the empty state invites
   adding an item and hints that categorisation is automatic.
3. **Given** a category with no items, **When** viewed within a non-empty list, **Then**
   its empty state is a quiet inline hint, distinct from the whole-list empty state.
4. **Given** the device is offline, **When** the user performs any local shopping-list
   action, **Then** no error, banner, or retry prompt referencing the network appears.
5. **Given** an offline action that genuinely needs the server (share, join, designate
   voice list), **When** attempted, **Then** it fails gracefully with a specific,
   plain-language message and a retry, per the Constitution's slow/no-connection rule.
6. **Given** the offline glyph is shown (spec 012 `ConnectivityService`), **When** the
   user is on a purely local list, **Then** it does not imply anything is broken.

---

### User Story P2-4 — Survives 200% font scale and full dark mode (Priority: P2)

No screen clips, truncates unexpectedly, or overflows at Android's 200% font size setting.
Every screen, sheet, dialog, and empty state is correct in dark mode.

**Why this priority**: Accessibility settings and dark mode are table stakes for a
"professional" verdict and are commonly broken by MVPs.

**Independent Test**: Golden/widget tests at `textScaler` 1.0 and 2.0 for every screen and
sheet; no `RenderFlex overflow` and no clipped text. Manual dark-mode walk of every
surface.

**Acceptance Scenarios**:

1. **Given** system font size at 200%, **When** any screen renders, **Then** there is no
   overflow error and all interactive labels remain fully visible (wrap or scroll, not
   clip).
2. **Given** dark mode, **When** each screen/sheet/dialog is viewed, **Then** contrast is
   adequate (WCAG AA for text) and no light-theme colour leaks through.
3. **Given** a long item or category name, **When** displayed at large text scale, **Then**
   it truncates with an ellipsis in constrained rows and shows in full where space allows,
   never overlapping adjacent controls.
4. **Given** the app respects `MediaQuery.textScaler`, **When** it is applied, **Then** it
   is not globally clamped to 1.0 anywhere.

---

### User Story P2-5 — Real app icon and splash screen (Priority: P2)

The launcher icon (adaptive) and the launch/splash screen are intentional branding, not
the Flutter default and not the checklist placeholder currently noted in `pubspec.yaml`.

**Why this priority**: The icon is the first and most-repeated impression; a default icon
signals "prototype" before the app even opens.

**Independent Test**: Install on device; home-screen icon is the branded mark on both
adaptive-icon backgrounds (light/dark shells); the splash matches the app's first frame
with no white flash or letterbox.

**Acceptance Scenarios**:

1. **Given** the app is installed, **When** viewed on the launcher, **Then** the icon is
   the final branded design at all densities, with a correct adaptive foreground/background
   split.
2. **Given** the app is launched cold, **When** the splash shows, **Then** its background
   matches the app's initial background and transitions without a flash of unstyled white.
3. **Given** the branded assets, **When** `flutter_launcher_icons` is regenerated, **Then**
   the derived files are committed in the same commit as the source art (per the existing
   `pubspec.yaml` note).
4. **Given** a themed launch screen is available on Android 12+, **When** on such a device,
   **Then** the platform splash API is used rather than a custom first-frame hack.

---

### User Story P2-6 — Build/version discoverable in Settings (Priority: P2)

Settings shows the exact `version+build` string (and ideally a long-press to copy) so a
tester can tell you precisely which build reproduced an issue.

**Why this priority**: Directly multiplies the value of every P1-6 feedback email and
every P1-5 crash report.

**Independent Test**: Open Settings; the footer/about row shows e.g. `v0.1.011+6`
matching `pubspec.yaml`; long-press copies it to the clipboard.

**Acceptance Scenarios**:

1. **Given** the user is in Settings, **When** they scroll to the about/footer area,
   **Then** the app version and build number are shown, read from `package_info_plus`.
2. **Given** the version row, **When** long-pressed, **Then** the string is copied and a
   brief confirmation toast appears.
3. **Given** a release vs debug build, **When** viewed, **Then** the build channel is
   distinguishable (e.g. a "debug" suffix in non-release builds).

---

### User Story P3-1 — State restoration across navigation and process death (Priority: P3)

Returning to the app restores the selected bottom-nav tab, the scroll position of the
active list, and any half-typed text in the add field — including after Android kills the
process in the background.

**Why this priority**: A felt "it remembered where I was" quality; lower frequency than P1
but a clear polish signal.

**Independent Test**: Scroll mid-list, switch tabs, type a partial item, background the
app, force-stop it, relaunch — tab, scroll offset, and partial text are restored.

**Acceptance Scenarios**:

1. **Given** the user is on tab 2 with a scrolled list, **When** they background and
   relaunch the app, **Then** tab 2 and the scroll offset are restored.
2. **Given** partially typed text in the add field, **When** the app is process-killed and
   relaunched, **Then** the text is restored and the field is focused.
3. **Given** an open bottom sheet, **When** the app is backgrounded and resumed (not
   killed), **Then** the sheet and its input state are preserved.
4. **Given** Flutter state restoration APIs, **When** used, **Then** a `restorationScopeId`
   is set and screens use `RestorationMixin` rather than ad-hoc `shared_preferences`
   writes on every scroll.

---

### User Story P3-2 — Predictable back and gesture navigation (Priority: P3)

System back and the edge-swipe gesture behave identically to the in-app back affordance.
Back from a sub-screen returns to the parent; the app only exits from the root of the
selected tab, and a double-back-to-exit or equivalent guard prevents accidental exits
mid-task.

**Why this priority**: Accidental app exit mid-list is a jarring, trust-eroding moment.

**Independent Test**: From every sub-screen and sheet, press system back and separately
use the edge gesture; confirm both dismiss one level. From a tab root, confirm back
behaviour is intentional (exit, or switch to first tab, per design decision).

**Acceptance Scenarios**:

1. **Given** any sheet or sub-page, **When** system back is pressed, **Then** it dismisses
   exactly one level, matching the visible back/close control.
2. **Given** the user is on a non-first tab at its root, **When** back is pressed, **Then**
   the app follows one documented rule (either switch to tab 1, or exit) consistently.
3. **Given** a text field is focused with the keyboard up, **When** back is pressed,
   **Then** the first back dismisses the keyboard, not the screen.
4. **Given** an in-progress destructive confirm dialog, **When** back is pressed, **Then**
   it cancels the dialog (no-op on data), never confirms it.

---

### User Story P3-3 — Just-in-time permissions and prompts (Priority: P3)

Nothing requests an account, a runtime permission, notification access, or a consent
decision until the feature that needs it is actively invoked.

**Why this priority**: Front-loaded prompts are a known trust and conversion killer; the
Alexa flow already models the right pattern and it should hold app-wide.

**Independent Test**: Fresh install walkthrough of the core loop (add, strike, delete,
categorise, manage categories) — zero prompts for sign-in, permissions, or consent. Each
prompt that does exist is traced to an immediately-preceding user action that requires it.

**Acceptance Scenarios**:

1. **Given** a fresh install, **When** the user only uses the local shopping list, **Then**
   no Google sign-in, permission, or account prompt ever appears.
2. **Given** the analytics/diagnostics disclosure, **When** it is shown, **Then** it is
   non-blocking and dismissible and never gates a screen.
3. **Given** a feature needing the server or a permission (share, voice list), **When** and
   only when invoked, **Then** the relevant prompt appears, with context for why.
4. **Given** the user declines a prompt, **When** they return to the core loop, **Then**
   nothing is degraded or re-prompted until they retry that feature.

---

### User Story P3-4 — One consistent, quick motion language (Priority: P3)

Row insert/remove, category settle, tab-content change, sheet present/dismiss, and reorder
lift/drop all use a shared set of durations (150–250ms) and curves. No screen uses a
noticeably different speed or an easing that fights the others.

**Why this priority**: Inconsistent motion is subconsciously read as instability; unifying
it is cheap once the values are centralised.

**Independent Test**: Record each transition; measured durations fall in 150–250ms (or the
one documented celebratory exception) and curve constants come from a single motion-token
source.

**Acceptance Scenarios**:

1. **Given** any implicit or explicit animation in `lib/`, **When** its duration/curve is
   inspected, **Then** both come from a shared motion token, not a local literal.
2. **Given** a list item is added or removed, **When** it animates, **Then** the
   enter/exit uses `AnimatedList`/`AnimatedSwitcher` semantics at the standard duration,
   not an abrupt rebuild.
3. **Given** a bottom sheet, **When** it presents and dismisses, **Then** timing matches
   the app standard and is identical across all sheets.
4. **Given** reduced-motion is enabled at the OS level, **When** animations would play,
   **Then** they are shortened/disabled per `MediaQuery.disableAnimations`.

---

### User Story P3-5 — Calm loading states for anything over ~300ms (Priority: P3)

Operations that can exceed ~300ms (first on-device model load, a sync round-trip, Google
sign-in, link-status poll) show an inline, non-janky progress or skeleton — never a frozen
frame, and never a full-screen modal spinner where an inline indicator would do.

**Why this priority**: The remaining "slow" perception after optimistic UI (P1-4) comes
from the genuinely-async edges; handling them calmly is the last 10%.

**Independent Test**: Force each slow operation (throttle model load, add network latency);
confirm an inline indicator appears within 300ms, the UI stays responsive, and completion
transitions smoothly.

**Acceptance Scenarios**:

1. **Given** the on-device model is still loading on first launch, **When** the user adds
   items, **Then** items are added and queued for categorisation with a subtle
   "categorising…" hint, not a blocked screen.
2. **Given** a sync or sign-in call is in flight, **When** it exceeds 300ms, **Then** an
   inline progress indicator appears on the relevant control only.
3. **Given** any such operation, **When** it is running, **Then** the rest of the screen
   remains scrollable and interactive.
4. **Given** an operation fails or times out, **When** it ends, **Then** the indicator is
   replaced by a specific message with a retry, consistent with P2-3 scenario 5.

---

### Edge Cases (cross-cutting)

- Undo affordance while another undo is already showing → the newer action's undo replaces
  the older; the older action is committed.
- Haptics on an emulator with no vibrator → calls are no-ops, no crash.
- Feedback email on a device with multiple mail apps → OS chooser appears; not our concern
  to disambiguate.
- Crashlytics when offline → reports queue on-device (Crashlytics default) and upload on
  next launch **only if consent is still ON at that time**.
- 200% font scale + long category name + narrow device → row truncates, sheet scrolls.
- Process death during a bottom sheet with unsaved input → on relaunch, return to the
  parent screen; do not attempt to restore a half-filled destructive sheet.
- Reduced-motion + optimistic categorisation settle → the row still moves to its category,
  instantly rather than animated.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The add-item field MUST retain focus and keep the keyboard visible after a
  successful submit, and MUST trim surrounding whitespace before persisting. *(P1-1)*
- **FR-002**: Duplicate-item submission MUST be surfaced non-modally and MUST NOT create a
  second row. *(P1-1)*
- **FR-003**: A newly added item MUST render within one frame of submission, independent of
  categorisation. *(P1-1, P1-4)*
- **FR-004**: Deleting an item, deleting a category, clearing checked items, and deleting a
  list MUST each provide an undo affordance that is on-screen clear of system chrome,
  visible ≥ 4 seconds, and restores exact prior state including order and category
  assignment. *(P1-2)*
- **FR-005**: Genuinely irreversible actions MUST use an explicit confirm dialog rather
  than optimistic undo, and the classification of each destructive action MUST be recorded
  in design notes. *(P1-2)*
- **FR-006**: The five defined state-change moments (add, strike-through toggle, delete,
  reorder drop, pull-to-refresh trigger) MUST each fire exactly one light haptic, MUST be
  debounced against rapid repeats, and MUST respect the OS touch-feedback setting.
  Non-committal interactions MUST NOT fire haptics. *(P1-3)*
- **FR-007**: Categorisation MUST NOT block the item row; the row MUST be fully interactive
  while categorisation runs and MUST animate (150–250ms) into its category on completion,
  or settle silently into "Uncategorised" on failure/timeout. *(P1-4)*
- **FR-008**: Persistence writes MUST occur off the UI frame; a persistence failure MUST
  surface as a non-blocking toast, never a spinner or crash. *(P1-4)*
- **FR-009**: The app MUST report uncaught crashes and app-handled unexpected exceptions
  (via `FlutterError.onError` and `PlatformDispatcher.onError`) to Crashlytics, including
  stack trace, app version+build, and device model. *(P1-5)*
- **FR-010**: Crash/diagnostic reporting MUST be gated by the existing analytics consent
  toggle, MUST transmit and queue nothing when consent is OFF, and MUST attach no user
  data or personal identifier. *(P1-5)*
- **FR-011**: Crashlytics initialisation MUST be guarded for builds without
  `google-services.json`, matching the existing `Firebase.initializeApp` guard. *(P1-5)*
- **FR-012**: Settings MUST provide a "Send feedback" action that opens the device mail
  client with recipient and subject pre-filled and a body containing app version+build,
  Android version, and device model, plus a free-text prompt — and nothing else. *(P1-6)*
- **FR-013**: If no mail client is available, the feedback action MUST show the address as
  selectable text without crashing. *(P1-6)*
- **FR-014**: All layout spacing in `lib/` MUST derive from spacing tokens; any exception
  MUST be a named token, not an inline literal. The four primary screens MUST share
  identical outer horizontal padding. *(P2-1)*
- **FR-015**: Each screen MUST have exactly one accent-coloured primary control; secondary
  controls MUST NOT use the accent; destructive controls MUST use a single danger token;
  all MUST hold in light and dark themes. *(P2-2)*
- **FR-016**: First launch MUST present a teaching empty state with one concrete call to
  action. Empty-list and empty-category states MUST be visually distinct. *(P2-3)*
- **FR-017**: No local shopping-list action (add, strike, delete, categorise, reorder,
  category management) MUST ever surface a network/connectivity error or retry prompt.
  *(P2-3)*
- **FR-018**: Server-dependent actions performed offline MUST fail gracefully with a
  specific plain-language message and a retry. *(P2-3, P3-5)*
- **FR-019**: Every screen, sheet, and dialog MUST render without overflow or clipped
  interactive labels at `textScaler` 2.0, and MUST be visually correct with WCAG AA text
  contrast in dark mode. The app MUST NOT globally clamp `textScaler`. *(P2-4)*
- **FR-020**: The launcher icon (adaptive, both shell backgrounds) and the launch/splash
  screen MUST be final branding; regenerated icon assets MUST be committed with their
  source art; Android 12+ themed splash API MUST be used where available. *(P2-5)*
- **FR-021**: Settings MUST display the app version+build from `package_info_plus`, with
  long-press-to-copy and a distinguishable debug channel. *(P2-6)*
- **FR-022**: The app MUST restore the selected tab, active-list scroll position, and
  half-typed add-field text across navigation and process death, using Flutter restoration
  APIs (`restorationScopeId` + `RestorationMixin`). *(P3-1)*
- **FR-023**: System back and edge-swipe gestures MUST dismiss exactly one level and match
  the visible back/close control; the keyboard MUST be dismissed before any screen; a
  documented single rule MUST govern back from a tab root; back MUST never confirm a
  destructive dialog. *(P3-2)*
- **FR-024**: No account, permission, or consent prompt MUST appear until the user invokes
  a feature that requires it; declining MUST not degrade or re-prompt the core loop.
  *(P3-3)*
- **FR-025**: All animation durations and curves in `lib/` MUST come from a shared motion
  token source, sit within 150–250ms (bar one documented celebratory exception), be
  identical across equivalent transitions, and honour `MediaQuery.disableAnimations`.
  *(P3-4)*
- **FR-026**: Operations that can exceed ~300ms MUST show an inline (not full-screen-modal)
  progress/skeleton within 300ms, keep the rest of the screen interactive, and resolve
  into either content or a specific retry message. *(P3-5)*

### Key Entities

None. This feature introduces no new entity and modifies no existing model. All work is in
`lib/pages`, `lib/design`, `lib/services` wiring, `assets/`, `android/`, and `pubspec.yaml`.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A user can add 10 items in sequence using only the keyboard submit key, with
  zero extra taps, and every item is stored trimmed and de-duplicated. *(P1-1)*
- **SC-002**: All four destructive actions are recoverable via undo in usability testing;
  0 reports of unrecoverable accidental data loss across the internal test cohort.
  *(P1-2)*
- **SC-003**: Every defined state-change moment produces exactly one haptic; a walkthrough
  with system haptics off produces none. *(P1-3)*
- **SC-004**: Adding an item shows the row in ≤ 16ms; the category settle is a visible
  150–250ms animation; no spinner ever overlays the list. *(P1-4)*
- **SC-005**: A deliberate crash and a caught exception both appear in Crashlytics with
  correct version and device within 5 minutes (consent ON); nothing appears with consent
  OFF. No report contains user data. *(P1-5)*
- **SC-006**: "Send feedback" opens a correctly pre-filled mail draft on a standard test
  device; the flow is documented in the tester onboarding guide. *(P1-6)*
- **SC-007**: A static audit finds 0 unjustified off-scale spacing literals; the four main
  screens share identical outer padding to the pixel. *(P2-1)*
- **SC-008**: Screenshot review of all screens shows one accent primary control per screen
  and a single danger colour app-wide, in both themes. *(P2-2)*
- **SC-009**: Fresh install shows a teaching empty state; offline core-loop walkthrough
  surfaces 0 network errors. *(P2-3)*
- **SC-010**: Widget/golden tests at `textScaler` 1.0 and 2.0 pass for every screen and
  sheet with 0 overflow errors; dark-mode walkthrough finds 0 contrast failures or colour
  leaks. *(P2-4)*
- **SC-011**: Installed app shows the branded adaptive icon at all densities and a
  flash-free splash on a device running Android 12+ and one older. *(P2-5)*
- **SC-012**: Settings shows the correct `version+build`; long-press copies it. *(P2-6)*
- **SC-013**: Scroll position, tab, and half-typed text survive a force-stop/relaunch
  cycle. *(P3-1)*
- **SC-014**: From every sub-screen and sheet, system back and edge-swipe each dismiss one
  level; from a tab root the documented rule holds; 0 accidental app exits in the test
  cohort. *(P3-2)*
- **SC-015**: Fresh-install core-loop walkthrough triggers 0 account/permission/consent
  prompts. *(P3-3)*
- **SC-016**: All measured transition durations fall in 150–250ms (or the one documented
  exception); curve/duration constants resolve to a single source. *(P3-4)*
- **SC-017**: Each slow operation shows an inline indicator within 300ms with the screen
  still interactive; failures resolve to a specific retry message. *(P3-5)*

## Out of Scope

- For the P1–P3 craft backlog: any new feature, screen, or capability beyond what a
  redesigned unit's own gap analysis calls for (that exception belongs to the redesign
  process, not the craft backlog).
- Model/entity changes, server changes, infra changes, sync/voice contract changes.
- iOS.
- Localisation / i18n (tracked separately; large text scale IS in scope, translated
  strings are not).
- Onboarding tutorial / coach marks beyond the single first-launch teaching empty state.
- Play Store listing assets (screenshots, feature graphic) — separate release task.

## Dependencies & Assumptions

- `firebase_core`, `firebase_analytics`, `package_info_plus`, `device_info_plus`,
  `connectivity_plus` are already in `pubspec.yaml`.
- New: `firebase_crashlytics` (P1-5), `url_launcher` (P1-6, re-adding). Both justified in
  their stories against Constitution Principle V; `plan.md` confirms or substitutes.
- `google-services.json` is maintainer-supplied and absent from CI/debug — all Firebase
  init stays guarded.
- The design source of truth is the Google Stitch designs (per-screen, 1:1), superseding
  `DESIGN.md` and the earlier Claude Design prototype `766524e8`, both now historical.
- Emulator `FoodManager_API35` is the target for the `integration_test/` gates referenced
  in each story; per CLAUDE.md definition-of-done, P1-3/P1-4 and any story touching the
  categorisation pipeline require those suites run on-emulator before the work is
  PR-ready, and the Alexa-adjacent parts (P2-3 scenario 6, P3-3) require the real-device
  Alexa check.

## Execution Notes

- Recommended sequence = priority order: land **P1** as one increment, cut an internal
  internal-track AAB, invite testers, then land **P2** and **P3** as follow-on increments.
- Each P# story is independently testable and independently shippable — priority is
  sequence guidance, not a dependency graph.
- Next command: `/speckit.plan` → then `/speckit.clarify` if any `[NEEDS CLARIFICATION]`
  arises → `/speckit.tasks`.
