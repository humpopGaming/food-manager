# Extraction Spec: Edit category sheet (`FmEditCategorySheet`)

**Source read**: `Food Manager.dc.html` (local mirror,
`specs/008-design-system-component-library/design-source/Food Manager.dc.html`),
read 2026-08-15 — the `<!-- EDIT CATEGORY SHEET -->` markup block (lines
427-442) and the `openEditCatSheet`/`closeCatSheet`/`onCatSheetBackdropClick`/
`onCatSheetNameInput`/`onCatSheetDone`/`onCatSheetDragDown`/`onCatSheetDragMove`/
`onCatSheetDragUp`/`onCatSheetDragCancel` handlers (lines 1229-1272), plus the
render-model builder's `catSheetBackdropStyle`/`catSheetStyle`/
`editInputFieldStyle`/`editDoneTextStyle` literals (lines 2162-2169). No
`.prompt.md` exists for this sheet specifically (it isn't in `components/`);
traceability is the inline markup/handlers directly, matching the exception
`CategoryHeader.md`/other un-prompt.md'd pieces already used.

Existing counterpart read for context (per FR-010, this piece migrates its
*rendering* only): `lib/widgets/rename_category_sheet.dart`
(`showRenameCategorySheet`/`RenameCategorySheet`) — the current ad hoc
implementation already wired to `CategoryRepository.rename` via
`lib/pages/category_management_page.dart`'s `_rename`. Also read
`lib/design/overlays/bottom_sheet_shell.dart` (`FmBottomSheet`, the shared
shell this composes on) and `lib/design/lists/list_actions_sheet.dart`
(`FmListActionsSheet`'s rename-field portion, for the field's styling
precedent — border/background/radius/font).

---

## 1. Anatomy & layout

The prototype's edit-category sheet is a **single-field** variant of the
shared bottom-sheet shell — anatomically it is *only*: drag handle, a
trailing "Done" link row, and one bordered text input. There is no separate
header/title, no secondary actions, no icon.

- Backdrop: `position:absolute;inset:0`, `rgba(0,0,0,0.55)` when open,
  transparent at rest, `.25s ease` background transition, tap-to-dismiss
  (`onCatSheetBackdropClick` → `closeCatSheet`). Matches `FmBottomSheet`'s
  host route's own scrim (Flutter's `showModalBottomSheet` already supplies
  a backdrop + tap-to-dismiss for free) — not re-implemented in the sheet
  widget itself, same precedent every other sheet in this library uses.
- Sheet container: full width, `surfaceCard` (`#1e2329`) background,
  `1px solid border` top rule, `16px` top-left/top-right radius,
  `0 -18px 40px rgba(0,0,0,.5)` shadow, `translateY` driven by drag offset
  with `.28s cubic-bezier(.22,.9,.32,1)` transition when not actively
  dragging — **identical shape/values to `FmBottomSheet`'s own shell**
  (`FmRadius.sheet`, `FmShadow.sheet`, `FmMotion.sheetOpen`/
  `sheetOpenCurve`), confirmed by cross-referencing `bottom_sheet_shell.dart`'s
  own header trace (it already cites "list actions, share, duplicate,
  edit" as the four sheets whose shared shell this literal was extracted
  from) — so this piece **reuses `FmBottomSheet` directly**, no new shell
  code needed.
- Drag handle: `36×4px`, `2px` radius, `#3a4048` (`checkboxIdleBorder`),
  `10px 0 4px` padding, centered — identical to the shell's own handle.
- Done row: `4px 20px 14px` padding, right-aligned, `editDoneTextStyle`
  (`15px`/`700`/`green #1FD07A`, pointer cursor) — identical to
  `FmBottomSheet`'s built-in `onDone` slot (same padding, same style
  literal it already hard-codes). **This sheet uses `FmBottomSheet`'s
  built-in `onDone`/`doneLabel` slot rather than rolling its own Done row**
  — a smaller, more literal composition than `FmListActionsSheet` needed
  (that sheet had two mutually-exclusive panels with different headers, so
  it left the shell's `onDone` null and drew its own; this sheet has just
  one panel and the shell's fixed Done slot is an exact structural match).
- Name field: `0 20px 28px` padding wrapping a `12px`-gap column (the gap
  is moot with only one field, but recorded for completeness), `100%`
  width, `46px` height, `0 14px` horizontal padding, background `#0b0e11`
  (`canvas`), `1px solid #2b3139` (`border`), `6px` radius, `15px` regular
  text, placeholder `"Category name"`, pre-filled with `editingCatItem.name`
  (the category being edited). No floating label (unlike the add-category
  bar's own field, which also has none — see `CategoriesPage.md` §1;
  consistent within this app, unlike the shopping-list add bar which does
  float a label).

## 2. Visual states

- **Default (opened via double-tap on an unlocked category row)**: field
  pre-filled with the current name, cursor/focus not forced (prototype
  doesn't call `.focus()`/autofocus anywhere in `openEditCatSheet` — track
  this: **no autofocus** is a deliberate read of the source, not an
  omission).
- **Empty field**: no distinct visual state (no error text, no disabled
  Done, no red border) — `onCatSheetDone` just silently no-ops the rename
  (see §5) while still closing the sheet. Confirmed: no `sc-if` branch, no
  conditional class, no color change tied to an empty-string check anywhere
  in the render-model builder for this sheet.
- **No validation/error UI of any kind exists in the prototype for this
  sheet** — no duplicate-name check, no length limit, no character
  restriction. "None observed in prototype" for the FR-005b error-state
  row.
- Dragging (handle held): sheet translates by `dy` (clamped `≥0`, i.e.
  drag-down only — `onCatSheetDragMove` forces `dy < 0 → 0`), no
  transition while `catSheetDragging` is true (tracks the finger 1:1).

## 3. Gestures

- **Backdrop tap**: `onCatSheetBackdropClick` → `closeCatSheet()` (see §5
  for the close/discard semantics). Flutter port: the default
  `showModalBottomSheet` barrier already dismisses on tap outside the
  sheet — no extra code needed in the widget itself, matching every sibling
  sheet's precedent (`ListActionsSheet.md` doesn't re-implement this
  either).
- **Handle drag (pointer down on the handle only, not the whole sheet)**:
  `onCatSheetDragDown` captures the pointer and the start Y;
  `onCatSheetDragMove` computes `dy = clientY - startY`, clamped to `≥0`
  (drag up does nothing — one-directional, matching `FmBottomSheet`'s own
  `_dragDy = (_dragDy + delta.dy).clamp(0.0, double.infinity)`);
  `onCatSheetDragUp` — release with `dy > 80` closes
  (`closeCatSheet()`), else snaps back to `0`. **Numerically identical**
  to `FmBottomSheet.dragDismissThreshold`'s default
  (`FmMotion.sheetDragDismissThreshold == 80`) — confirmed matching, not a
  gap. Flutter port: `FmBottomSheet`'s own handle-only
  `GestureDetector.onVerticalDrag*` implements exactly this, so composing
  on `FmBottomSheet` gets this gesture for free with zero new code.
- **Done tap**: `onCatSheetDone` → trims the field text, commits only if
  both `id` and the trimmed text are truthy (non-empty), then always calls
  `closeCatSheet()` regardless of whether it committed (see §5). Flutter
  port: `FmBottomSheet`'s built-in `onDone` slot is used; the sheet's own
  `_commit` handler runs this same trim/conditional-commit/always-close
  logic (see §5), calling `Navigator.of(context).maybePop(result)`.
- **Field text input**: `onCatSheetNameInput` just mirrors the raw
  (untrimmed) value into `editCatText` state on every keystroke — no
  heuristic, no paste-detection, no length-based branching of any kind.
  Confirmed by reading the full handler (`(e) => { const v =
  e.target.value; this.setState({ editCatText: v }); }` — a a plain
  pass-through). This sheet is exactly the "plain single text field" case
  the task brief anticipated for bug-class (b) (the paste-vs-typing
  `onChanged`-length heuristic that destroyed input elsewhere in this
  build-out) — **does not apply here**: `FmEditCategorySheet` uses a bare
  `TextEditingController` with no `onChanged` interception at all, so
  there is nothing to misclassify.

## 4. Drag & drop semantics

None — this is a text-entry sheet, not a reorderable/draggable list
component. "None observed in prototype" for this FR-005b row.

## 5. Data behavior

- **Commit rule** (`onCatSheetDone`): `const t = editCatText.trim(); if (id
  && t) { categories = categories.map(c => c.id === id ? {...c, label: t}
  : c) }` — i.e. rename commits **only when the trimmed name is
  non-empty**; an empty/whitespace-only field is silently discarded (no
  error shown, no rename applied) and the sheet still closes normally.
  There is **no duplicate-name check** anywhere in `onCatSheetDone` or
  `addCat`/elsewhere in the category handlers — renaming to a name that
  collides with another existing category is allowed by the prototype.
- **Close-without-committing paths**: backdrop tap and drag-past-80px both
  call `closeCatSheet()` directly (not `onCatSheetDone`), which never
  touches `categories` state at all — so dismissing any way other than
  "Done" always discards the field's current text, even if the user typed
  something. Only "Done" can possibly commit a rename.
- **Existing Flutter validation preserved (FR-010, out of this piece's
  scope to change)**: `lib/pages/category_management_page.dart`'s `_rename`
  already implements the same net effect one layer up —
  `showRenameCategorySheet` returns `String?`; `null` or a value equal to
  the unchanged `category.name` both no-op (no repository call, no
  `setState`); only a real, different, non-null name reaches
  `CategoryRepository.rename`. `RenameCategorySheet._done()` already
  encodes the prototype's own "empty trims to a no-op" rule
  (`trimmed.isEmpty ? widget.currentName : trimmed` — i.e. an empty field
  resolves to the *unchanged* name, which the page then treats as a no-op
  via its `newName == category.name` check). `CategoryRepository.rename`
  itself (`lib/services/category_repository.dart`) performs no additional
  validation (no empty check, no duplicate check) — matching the
  prototype's own lack of one. **`FmEditCategorySheet` preserves this
  exact contract**: its Done handler pops the sheet with
  `trimmed.isEmpty ? currentName : trimmed`, and drag-dismiss/backdrop-tap
  pop with `null` (the framework's own default barrier-dismiss value) —
  no new validation is introduced.

## 6. Motion

| interaction | duration | easing | notes |
|---|---|---|---|
| backdrop fade | 250ms | `ease` | supplied by `showModalBottomSheet`'s own route transition, not re-implemented (see `bottom_sheet_shell.dart`'s header, same approximation flagged there for every sheet) |
| sheet open/close slide | 280ms (prototype) | `cubic-bezier(.22,.9,.32,1)` | `FmBottomSheet` uses the framework's default modal-bottom-sheet transition for open/close (an approximation, ~250ms `easeOut`-family — see that file's header) and its **exact** prototype curve only for the drag-to-dismiss snap-back (`FmMotion.sheetOpenCurve`) — both already true of every sheet composing on `FmBottomSheet`, re-confirmed here, not a new gap |
| drag-to-dismiss live drag | none (tracks finger) | — | `FmBottomSheet`'s `_onDragUpdate`, 1:1 with the prototype's `onCatSheetDragMove` |
| drag-to-dismiss snap-back | matches `FmMotion.sheetOpen` (280ms) | `FmMotion.sheetOpenCurve` | `FmBottomSheet`'s `_snapBack()`, reused verbatim |

## 7. Feedback loops

None specific to this sheet — no toast, no haptic anywhere in
`openEditCatSheet`/`closeCatSheet`/`onCatSheetDone`. (The page-level add/
delete toasts documented in `CategoriesPage.md` §7 are unrelated to this
sheet.) "None observed in prototype" for this FR-005b row.

## 8. Composition

- `FmEditCategorySheet` composes directly on `FmBottomSheet`, using its
  built-in `onDone`/`doneLabel` slot (unlike `FmListActionsSheet`, which
  left that slot null because it needed two different panel headers — this
  sheet has only one panel and the shell's fixed Done row is an exact
  structural match, so no custom header is drawn).
- Contains no other design-system component (no icon, no badge, no
  painter) — just a themed `TextField` in a bordered `Container`, styled
  identically in shape to `FmListActionsSheet`'s own name field (`46px`
  height, `14px` horizontal padding, `border`-color 1px border, `6px`
  radius, `15px` text) — reused styling values, not a new pattern.
- Triggered from (page-level, out of this piece's scope per FR-010):
  `lib/pages/category_management_page.dart`'s `_rename`, itself invoked
  from `FmCategoryRow.onDoubleTap` on an unlocked row (see
  `CategoriesPage.md` §3/§8's "DOUBLE-TAP TO EDIT" trigger).

---

## Summary for the owner / flagged gaps

**Confirmed present in the prototype but different in the pre-existing
`RenameCategorySheet`** (fixed by this piece):
1. The ad hoc `RenameCategorySheet` used its own hand-rolled sheet chrome
   (own `Container`/shadow/handle) rather than the shared `FmBottomSheet`
   shell — this piece consolidates it onto the shared shell, matching the
   prototype's own reuse of one sheet chrome across all four sheets
   (list actions / share / duplicate / edit).
2. The ad hoc sheet's drag handle was decorative only (no drag-to-dismiss
   gesture wired to it at all) — `FmBottomSheet` supplies the prototype's
   handle-drag/80px-threshold/snap-back gesture for free once composed on
   it, closing a real fidelity gap.
3. Backdrop-tap-to-dismiss: the old sheet relied on
   `showModalBottomSheet`'s own default barrier behavior already (no
   `barrierDismissible: false`), so this one is unchanged, not a gap.

**Confirmed absent from the prototype** (not gaps, out of scope): any
error/validation UI, duplicate-name checking, autofocus, a title/heading
beyond "Done", haptics, toasts.

**No screenshots available locally** (per this project's README) — every
value above traces to `Food Manager.dc.html`'s CSS-in-JS literals, not a
pixel reference. If the field's exact background/border shade or the
shadow's spread feel visually off on-device, that's the first thing to
re-check against the real prototype (`DesignSync`, orchestrator-only) or a
screenshot fetch.
