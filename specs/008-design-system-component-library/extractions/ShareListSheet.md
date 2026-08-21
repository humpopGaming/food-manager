# Extraction: Share List Sheet

Source: `Food Manager.dc.html` (mirrored at
`specs/008-design-system-component-library/design-source/Food Manager.dc.html`),
the "SHARE SHEET" block (~lines 541-578), its `shareSheetStyle`/
`shareBackdropStyle`/`shareCodeBoxStyle`/`shareCodeTextStyle`/
`shareNameInputStyle`/`sendBtnStyle`/`fieldLabelStyle`/`editDoneTextStyle`
derivations (~lines 2117-2169), the `codeShareOptions` array
(~lines 2050-2056), and handlers `openShareSheet`/`closeShareSheet`/
`onShareBackdropClick`/`shareFromListActions`/`shareFromTopNav`/
`onShareForNameInput`/`onShareForNameKey`/`generateShareCode`/
`onCodeShareOptionClick`/`onShareSheetDragDown|Move|Up|Cancel`
(~lines 1612-1715). Also read: `components/overlays/BottomSheet.
{jsx,prompt.md}` (shared shell, already extracted for `ListActionsSheet`),
`tokens/typography.css`'s `--fm-number-hero` token. No `*Spec.dc.html`
printout for this component is mirrored locally (per the design-source
README) — flagged, not blocking, the `.dc.html` CSS is unambiguous for
every value used below. Read 2026-08-15.

## 1. Anatomy & layout

Triggered from `FmListActionsSheet`'s "Share list" row (owner only) or the
top-nav share action on the shopping-list screen (`shareFromTopNav`) —
either way, opened as a **second** sheet after the first one closes, not
nested inside it.

Sheet chrome: shared shell (`#1e2329` surface, `1px solid #2b3139` top
border, `16px` top corners, `0 -18px 40px rgba(0,0,0,.5)` shadow) — same
shell as `ListActionsSheet`.

1. Header row, space-between, padding `4px 20px 6px`: "Share list" title
   (18px/w700/white) + "Done" text link (`--fm-green`, 15px/w700).
2. Caption, padding `0 20px 20px`: "Generate a code and share it with the
   person you want to give access to this list" (13px/1.5 line-height/
   `#707a8a`).
3. Body, padding `0 20px 30px`:
   a. Field label "GENERATE CODE FOR:" (`fieldLabelStyle`: 12px/w700/0.6px
      tracking/uppercase/`#707a8a`, 6px margin-bottom).
   b. Row, gap 10px: name input (flex 1, 46px height, `0 14px` padding,
      `#0b0e11` background, `1px solid #2b3139` border, `6px` radius, 15px
      Inter, placeholder "Name") + generate button (46x46 circle,
      `--fm-green` background, white/`#181a20`-stroke refresh-arrow icon
      20x20, `stroke-width:2`).
      - Name input is editable pre-generation; once a code exists it
        becomes `readOnly` and its text dims to `#707a8a` (still shows the
        committed name, just non-interactive) — **not** cleared or hidden.
   c. Code box (`shareCodeBoxStyle`): `margin-top:20px`, `18px` padding,
      `#0b0e11` background, `1px solid #2b3139` border, `8px` radius,
      column layout, `center` alignment, `6px` gap,
      `transition: border-color .3s ease` (no observed border-color state
      change actually drives this — flagged, likely dead CSS in the
      prototype, not ported).
      - "SHARE CODE" label, same `fieldLabelStyle` as 3a.
      - The 5-digit code itself (`shareCodeTextStyle`, see §2).
   d. Share-via row — **only rendered once a code exists**
      (`sc-if value="{{ shareCode }}"`): `margin-top:16px`, flex row,
      `flex-start` cross-align, `space-between` main-axis, `8px` gap.
      Three fixed options, each a 52x52 circle (`#0b0e11` background,
      `1px solid #2b3139` border) with a centered 20x20 icon + an 11px/
      w600/`#9aa3af` label below (8px gap), `flex:1` each so they spread
      evenly:
      - "Text" — message-bubble icon (`#eaecef` stroke).
      - "WhatsApp" — WhatsApp glyph icon, `--fm-green` stroke (the only one
        of the three with brand-colored stroke instead of neutral).
      - "Copy text" — copy/duplicate icon (`#eaecef` stroke). Note: the
        prototype's own label says **"Copy text"**, not "Copy code" or
        "Copy link" — see §5 gap.

## 2. Visual states

- **Placeholder code** (`shareCode` empty, before generation): displays
  `"– – – – –"` (5 en-dashes space-separated) in `shareCodeTextStyle` with
  color `#3a4048` (== `FmColorScheme.checkboxIdleBorder`) and `scale(0.94)`
  transform — visually recessed/inert.
- **Revealed code** (`shareCode` set, after generation): displays the real
  5-digit code, color transitions to `#FCD535` (== `FmColorScheme.yellow`)
  and scale animates `0.94 → 1.0`. The reveal is staged: `shareCode` is set
  immediately (so the digits themselves appear right away) while
  `shareCodeReveal` flips `true` only after a **double
  `requestAnimationFrame`** — i.e. the color/scale CSS transitions
  (`.35s ease`) are deliberately given one extra frame before starting, a
  guaranteed-reflow trick so the browser doesn't collapse the 0→1 mutation
  into a single paint. Flutter has no reflow-collapse risk (its animation
  system doesn't need the same trick), so this component just runs an
  `AnimationController.forward(from: 0)` the instant the code is set —
  translation decision, not a functional gap.
- **Name field**: editable/normal-color pre-generation vs.
  readOnly/dimmed (`#707a8a`) post-generation (see §1.3.b).
- **Share-via row**: absent pre-generation, present post-generation (§1.3.d)
  — not just visually hidden, structurally not rendered
  (`sc-if`/conditional widget, not an opacity toggle).
- Dragging (handle pressed, sheet tracks pointer, no transition) vs.
  settling (transition applied) — identical mechanism to `ListActionsSheet`
  §2/§3, inherited from the shared shell.
- No disabled/error/loading/empty state is modeled in the prototype itself
  (no network call exists there — `generateShareCode` is synchronous,
  `Math.floor(10000 + Math.random()*90000)`). The existing Flutter page
  (`lib/pages/share_list_sheet.dart`) already added loading/error states
  around its real async `generateInvite` service call — those are
  **preserved** in the new component (see §5/§8), they're just not traceable
  to prototype markup.

## 3. Gestures

- Tap generate button → `generateShareCode`.
- Tap a share-via option → `onCodeShareOptionClick(label)`.
- Tap "Done" or tap backdrop → close sheet (`closeShareSheet`/
  `onShareBackdropClick`).
- Drag (handle only): identical `dy = clientY - startY`, clamped `>= 0`,
  80px release threshold, `cubic-bezier(.22,.9,.32,1)` snap-back — same
  mechanism as `ListActionsSheet` §3, inherited from `FmBottomSheet`.
- No swipe/long-press on this component.

## 4. Drag & drop semantics

None — only the drag-to-dismiss gesture in §3.

## 5. Data behavior

- Generating a code requires a non-empty name (`shareForName`) in the
  prototype in spirit (the field is captioned "Generate code for:") but the
  prototype's own `generateShareCode` handler has **no actual guard** —
  it fires regardless of whether the name field is empty. The existing
  Flutter page (`lib/pages/share_list_sheet.dart`) **does** guard
  (`if (label.isEmpty || _loading) return;`) and disables the generate
  button until non-empty — this is a deliberate, existing improvement over
  the prototype (matches the "presentation-layer swap, not a regression"
  precedent set by `ListActionsSheet`'s empty-name handling), preserved
  unchanged in the new component.
- The prototype's code is a client-side random 5-digit number with no
  expiry, no server round-trip, and no single-use enforcement — purely a
  UI mock. The **real** behavior (server-issued, single-use, time-limited
  invite code) is `InviteService.generateInvite(listId, inviteeLabel)`
  (`lib/services/invite_service.dart`): returns `InviteResult
  {inviteCode, expiresAt}`, backed by `POST /households/invites`.
  `lib/pages/share_list_sheet.dart`'s existing body caption already states
  the expiry inline ("Expires in 1 hour" — actually driven by the server's
  real `expiresAt`, not a hardcoded string in spirit, though today it's a
  literal string; see §8 for whether that's kept literal or made dynamic).
  Confirmed single-use per this repo's spec.md/contracts (invite redeemed
  once via `POST /invites/{code}/redeem`, then it's consumed) — the
  component itself doesn't need to model "used" as a visual state since the
  sheet is closed (`Navigator.pop`) long before a code could be redeemed
  elsewhere.
- "Copy text" (§1.3.d) — the prototype's `onCodeShareOptionClick` for all
  three options (`Text`/`WhatsApp`/`Copy text`) is **the same generic
  no-op toast** (`showToast({kind:'info', text:'Code shared via ' +
  label})`) — the prototype does not actually implement OS share-sheet
  invocation or clipboard writes; it's a mock. The existing Flutter page
  **does** implement real behavior per option: "Text"/"WhatsApp" both
  invoke the native OS share sheet (`share_plus`'s `SharePlus.instance.
  share`, identical call for both — the prototype's per-app distinction is
  itself a mock, real Android share sheets don't target a single app from
  code) and "Copy text" (labeled "Copy code" in the existing page) writes
  the code to the clipboard, with a 2-second "Copied" confirmation
  swapped into the icon+label in place. This is preserved unchanged — see
  §8. Flagging the existing page's "Copy code" label vs. the prototype's
  "Copy text" label as a wording gap: **this component now uses the
  prototype's exact "Copy text" label**, a one-word visual correction from
  the existing page (functionally the same clipboard-copy action).

## 6. Motion

- Open/close sheet transform + backdrop fade: identical to `ListActionsSheet`
  §6, inherited from `FmBottomSheet`.
- Code reveal: color `.35s ease` + transform `.35s ease`, both driven by a
  single boolean flip (see §2) — translated as one `AnimationController`
  (350ms) driving a `Color.lerp`+scale `AnimatedBuilder`, matching the
  existing Flutter page's already-correct implementation.
- No haptics observed for this component.

## 7. Feedback loops

- Share-via tap → `showToast({kind:'info', text:'Code shared via <label>'})`
  in the prototype (mock, see §5). The existing Flutter page instead
  triggers the real native share sheet for Text/WhatsApp and shows its own
  "Copied" inline micro-state for Copy — no toast — for the copy action,
  plus a `showToast`-equivalent (`SnackBar`) confirmation
  ("Code shared via <label>") for the two share-sheet options. Preserved
  unchanged (§8).
- No other feedback loop (no undo, no error toast in the prototype — the
  existing page's own loading/failure states are a real-world addition
  layered on top, not traceable to the mock, and are preserved).

## 8. Composition

- Built on the shared `FmBottomSheet` shell, but — same reasoning as
  `FmListActionsSheet` — `onDone` is left `null` and the sheet renders its
  own header row (title + Done), because the shell's fixed Done slot has
  no title slot and this sheet needs both title and Done on one row.
- **Preserves 100% of `lib/pages/share_list_sheet.dart`'s existing service
  wiring** (FR-010): `generateInvite` callback signature
  (`Future<InviteResult> Function(String inviteeLabel)`), loading/failure
  states around that call, the "Try again" retry action on failure, the
  real `InviteResult.inviteCode` display (not a client-random mock), the
  real `SharePlus.instance.share` calls for Text/WhatsApp, the real
  clipboard-copy + 2s "Copied" confirmation for Copy, and the caption's
  expiry line. Only the **rendering** changes: composed on `FmBottomSheet`,
  using `FmTypography`/`FmColorScheme` sourced tokens instead of the old
  page's private `ShareSheetColors`/`ShareSheetType` classes, real ported
  icons (`CustomPainter`s) instead of Material `Icons.*`, and the exact
  prototype copy ("Copy text" instead of "Copy code", "Generate code for:"
  field label present — the old page had it but as plain text, not
  uppercase-tracked `fieldLabelStyle` treatment).
- The old page's comment noting Inter/JetBrains Mono Bold weren't bundled
  is **resolved**: `FmTypography.bodyFontFamily` ('Inter') is bundled at
  weights 400/500/600/700 and `FmTypography.numberFontFamily`
  ('JetBrainsMono') ships Regular (400) only — the code display needs
  **bold** (w700) mono, which is *not* bundled (see
  `lib/design/tokens/typography.dart`'s file header: "the qty text's 500
  weight has no matching mono face — deferred to the full library pass").
  This component therefore renders the code with `FontWeight.w700`
  requested against the single bundled Regular face — Flutter/Skia
  synthesizes (faux-bolds) it, same approximation the old page already
  made for its own `codeDisplay` style, **not actually resolved** by
  Inter's bundling (Inter bundling only fixes the *body* text weight
  problem, not the mono *bold* problem) — see Gaps below, flagged
  explicitly rather than silently continuing the old approximation.
- The 6px letter-spacing hero-numeral treatment matches
  `tokens/typography.css`'s `--fm-number-hero` token
  (`700 32px/1.1 var(--fm-font-number)`, documented "share-code display,
  6px letter-spacing") — ported onto `FmTypography` as
  `FmTypography.shareCodeDisplay` (not previously present in
  `FmTypography`, added by this task) rather than kept as a private style
  class local to this component, so any future hero-numeral use (if one
  arises) has a shared source.

## Gaps / NEEDS CLARIFICATION

1. **JetBrains Mono Bold is still not bundled** (only Regular/400 ships,
   per `lib/design/tokens/typography.dart`'s own file header). This
   component's 5-digit share code, like the old page's before it, requests
   `FontWeight.w700` against that single Regular face and gets a
   Skia-synthesized (faux) bold, not a real bold face — the same
   approximation the task brief's "Inter is bundled and verified
   rendering" note does **not** actually resolve, since that note is about
   Inter (body text), not JetBrainsMono (the code display's font). Flagged
   explicitly per the task brief's request to confirm whether the old
   "approximates a native pixel spec" comment's blockers are resolved:
   **partially** — Inter's bundling is real and resolves the *body* text
   approximation, but the mono-bold blocker for the *code display specifically*
   is unchanged.
2. **No screenshot available locally** to verify exact circle/icon pixel
   alignment for the three share-via options, or the precise reveal-scale
   curve, on a real Android density — per the design-source README, the
   `.dc.html` CSS values above are unambiguous enough not to block
   implementation, but this is flagged as requested.
3. **`shareCodeBoxStyle`'s `border-color .3s` transition has no observed
   trigger** in the prototype (no state changes the box's border color
   anywhere in the traced handlers) — treated as dead/vestigial CSS, not
   ported as a meaningful behavior.
4. **Expiry copy**: the existing page hardcodes "Expires in 1 hour" as a
   literal caption string rather than formatting `InviteResult.expiresAt`
   dynamically. This extraction does not change that (out of scope per
   FR-010 — service/data-shape changes aren't part of a presentation-layer
   swap) but flags it since a real server-configured expiry window
   different from 1 hour would make the caption wrong. Left unchanged,
   consistent with "preserve existing service wiring."
